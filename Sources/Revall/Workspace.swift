import Foundation
import Observation
import RevallCore
import RevallDesign
import RevallDocuments

/// 開いているフォルダと、検索、指摘
@MainActor @Observable
final class Workspace {
    /// 左で選ぶ対象
    enum Scope: Hashable {
        case all
        /// すぐ下のフォルダ
        case group(String)
        case finding(Finding.ID)
    }

    typealias ReadStudent = @Sendable (_ firstPage: String, _ fileName: String) async throws -> Student?

    private(set) var folder: ReportFolder?
    private(set) var reports: [Report] = []
    private(set) var unread: [UnreadFile] = []
    private(set) var notebook = Notebook()
    /// 読み込み中の、終わった数とすべての数
    private(set) var reading: (done: Int, total: Int)?
    /// 学生名を読み取り中の、残りの数
    private(set) var namesLeft = 0
    private(set) var result = SearchResult()
    /// 書き出し中の、終わった数とすべての数
    private(set) var exporting: (done: Int, total: Int)?
    private(set) var exported: ExportOutcome?
    /// 人に知らせる失敗
    var problem: String?

    var query = "" { didSet { if query != oldValue { search() } } }
    var scope: Scope? = .all { didSet { if scope != oldValue { search() } } }
    var checked: Set<Place> = []
    /// 紙面に表示する箇所
    var selected: Place?

    private let readStudent: ReadStudent?
    private let cache: StudentCache
    private var loading: Task<Void, Never>?
    private var searching: Task<Void, Never>?
    private var writing: Task<Void, Never>?

    /// 内蔵の言語モデルが使えるか
    var canReadNames: Bool { readStudent != nil }

    init(readStudent: ReadStudent?, cache: StudentCache = .standard) {
        self.readStudent = readStudent
        self.cache = cache
    }

    // MARK: - フォルダを開く

    func open(_ url: URL) {
        // 書き出しが終わると、いまのフォルダに番号を保存する
        guard exporting == nil else { return }
        loading?.cancel()
        searching?.cancel()
        let folder = ReportFolder(url)
        let files: [ReportFile]
        do {
            files = try folder.files()
            notebook = try folder.notebook()
        } catch NotebookError.unreadable {
            problem = """
                指摘のファイル（\(ReportFolder.notebookName)）を読めないため、フォルダを開きませんでした。
                新しい版のrevallで作ったものなら、revallを更新してください。
                """
            return
        } catch {
            problem = "フォルダを開けませんでした。\(error.localizedDescription)"
            return
        }
        self.folder = folder
        reports = []
        unread = []
        result = SearchResult()
        checked = []
        selected = nil
        query = ""
        scope = .all
        namesLeft = 0
        reading = (0, files.count)
        loading = Task { await load(files) }
    }

    /// 読み込みと検索が終わるまで待つ (テスト用)
    func settle() async {
        await loading?.value
        await searching?.value
        await writing?.value
    }

    private func load(_ files: [ReportFile]) async {
        var loaded: [Report] = []
        await withTaskGroup(of: (ReportFile, Result<ReportText, any Error>).self) { group in
            var waiting = files.makeIterator()
            func addNext() {
                guard let file = waiting.next() else { return }
                group.addTask { (file, Result { try ReportReader.read(file.url) }) }
            }
            // 一度に開くと、数百人分の PDF がすべてメモリに載る
            for _ in 0..<4 { addNext() }
            for await (file, outcome) in group {
                guard !Task.isCancelled else { return group.cancelAll() }
                switch outcome {
                case .success(let text) where text.hasNoText:
                    unread.append(UnreadFile(path: file.path, reason: "文字が入っていません（スキャンや手書き）"))
                    loaded.append(Report(file: file, text: text))
                case .success(let text): loaded.append(Report(file: file, text: text))
                case .failure(let error):
                    unread.append(UnreadFile(path: file.path, reason: Self.reason(for: error)))
                }
                reading = ((reading?.done ?? 0) + 1, files.count)
                addNext()
            }
        }
        guard !Task.isCancelled else { return }
        let order = Dictionary(uniqueKeysWithValues: files.enumerated().map { ($1.path, $0) })
        var students = cache.load()
        for index in loaded.indices { loaded[index].student = students[loaded[index].text.digest] ?? nil }
        reports = loaded.sorted { order[$0.id, default: 0] < order[$1.id, default: 0] }
        unread.sort { order[$0.id, default: 0] < order[$1.id, default: 0] }
        reading = nil
        search()
        await readNames(into: &students)
    }

    private static func reason(for error: any Error) -> String {
        switch error as? ReportReadError {
        case .locked: "パスワードが必要です"
        case .unreadable: "PDFとして読めません"
        case .changed: "読み込んだ後にPDFが変わりました。フォルダを読み直してください"
        case nil: error.localizedDescription
        }
    }

    private func readNames(into students: inout [String: Student?]) async {
        guard let readStudent else { return }
        let targets = reports.filter { students[$0.text.digest] == nil && !$0.text.hasNoText }
        namesLeft = targets.count
        for report in targets {
            let first = report.text.pages.first { !$0.isEmpty }?.string ?? ""
            // 1 人分を読めなくても、ほかの人は続ける。ファイル名で表示し、次に開いたときに読み直す
            do {
                let student = try await readStudent(first, report.fileName)
                guard !Task.isCancelled else { return }
                students.updateValue(student, forKey: report.text.digest)
                if let index = reports.firstIndex(where: { $0.id == report.id }) {
                    reports[index].student = student
                }
            } catch {
                guard !Task.isCancelled else { return }
            }
            namesLeft -= 1
            // 途中で閉じても、読んだ分は残す
            if namesLeft.isMultiple(of: 20) { try? cache.save(students) }
        }
    }

    // MARK: - 検索

    var groups: [String] {
        var seen: Set<String> = []
        return reports.compactMap(\.file.group).filter { seen.insert($0).inserted }
    }

    /// 左で選んだ対象にあるレポート
    var visibleReports: [Report] {
        switch scope {
        case .group(let name): reports.filter { $0.file.group == name }
        case .finding(let id):
            reports.filter { report in
                finding(id)?.targets.contains { $0.place.report == report.id } == true
            }
        case .all, nil: reports
        }
    }

    /// レポートごとにまとめた一致
    var matches: [ReportMatches] {
        let byReport = Dictionary(grouping: result.matches, by: \.place.report)
        return reports.compactMap { report in
            byReport[report.id].map { ReportMatches(report: report, matches: $0) }
        }
    }

    var isSearching: Bool { !SearchableText(query).isEmpty }
    var shownFinding: Finding? {
        if case .finding(let id) = scope { finding(id) } else { nil }
    }

    private func finding(_ id: Finding.ID) -> Finding? { notebook.findings.first { $0.id == id } }

    private func search() {
        searching?.cancel()
        if let finding = shownFinding {
            show(places(of: finding), checking: false)
            return
        }
        let query = query
        let targets = visibleReports.map { SearchTarget(report: $0.id, pages: $0.text.pages) }
        searching = Task {
            // 打っている途中の言葉では探さない
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let work = Task.detached { try ReportSearch.search(query, in: targets) }
            let found = await withTaskCancellationHandler {
                try? await work.value
            } onCancel: {
                work.cancel()
            }
            guard let found, !Task.isCancelled else { return }
            show(found, checking: true)
        }
    }

    private func show(_ found: SearchResult, checking: Bool) {
        result = found
        // 付けた箇所と、引用かもしれない箇所は、最初から外しておく
        let marked = Set(notebook.findings.flatMap { $0.targets.map(\.place) })
        let targets = checking ? found.matches.filter { !$0.isQuoted && !marked.contains($0.place) } : []
        checked = Set(targets.map(\.id))
        if found.matches.isEmpty {
            if let selected, visibleReports.contains(where: { $0.id == selected.report }) { return }
            selected = visibleReports.first.map { .top(of: $0.id) }
        } else if !found.matches.contains(where: { $0.id == selected }) {
            selected = found.matches.first?.id
        }
    }

    /// 付けた箇所。PDF が差し替わったものは、位置が合わないので含めない
    private func places(of finding: Finding) -> SearchResult {
        var result = SearchResult()
        for target in finding.targets {
            guard let report = report(target.place.report), report.text.digest == target.digest,
                report.text.pages.indices.contains(target.place.page)
            else { continue }
            result.matches.append(Match(place: target.place, in: report.text.pages[target.place.page].string))
        }
        return result
    }

    func report(_ id: String) -> Report? { reports.first { $0.id == id } }

    // MARK: - 指摘

    var selection: SelectionCount {
        SelectionCount(people: Set(checked.map(\.report)).count, places: checked.count)
    }

    /// 紙面に書く赤ペン
    func marks(on report: Report) -> [NumberedTarget] {
        notebook.numbered(for: report.id).filter { $0.target.digest == report.text.digest }
    }

    /// すでに指摘を付けた箇所の番号
    func number(at place: Place) -> Int? {
        notebook.numbered(for: place.report).first { $0.target.place == place }?.number
    }

    /// PDF が差し替わったか無くなって、位置を確かめられない箇所の数
    var lostTargets: Int {
        guard reading == nil else { return 0 }
        let digests = Dictionary(uniqueKeysWithValues: reports.map { ($0.id, $0.text.digest) })
        return notebook.findings.flatMap(\.targets).count { digests[$0.place.report] != $0.digest }
    }

    /// チェックした箇所すべてに指摘を付けて、保存する
    func apply(_ text: String) {
        let targets = result.matches.filter { checked.contains($0.id) }.compactMap { match in
            report(match.place.report).map {
                FindingTarget(place: match.place, digest: $0.text.digest, hit: match.hit)
            }
        }
        guard !targets.isEmpty else { return }
        var changed = notebook
        changed.findings.append(
            Finding(
                text: text.trimmingCharacters(in: .whitespacesAndNewlines), query: query, targets: targets))
        if save(changed) { checked = [] }
    }

    func remove(_ id: Finding.ID) {
        var changed = notebook
        changed.findings.removeAll { $0.id == id }
        if save(changed), scope == .finding(id) { scope = .all }
    }

    // MARK: - 書き出し

    /// 書き出すレポート。フォルダを選んでいれば、その中だけ
    func exportTargets(includingUnmarked: Bool) -> [Report] {
        let candidates = if case .group = scope { visibleReports } else { reports }
        return includingUnmarked ? candidates : candidates.filter { !marks(on: $0).isEmpty }
    }

    /// 赤ペンを入れた PDF を、選んだ場所の新しいフォルダへ書き出す
    func export(_ targets: [Report], to parent: URL) {
        guard let folder, exporting == nil, !targets.isEmpty else { return }
        exported = nil
        let destination: URL
        do {
            destination = try folder.makeReturnFolder(in: parent)
        } catch ReturnFolderError.insideReports {
            problem = "レポートのフォルダの中には書き出せません。返却用のPDFが、次に開いたときに提出物と混ざるためです。"
            return
        } catch {
            problem = "書き出し先のフォルダを作れませんでした。\(error.localizedDescription)"
            return
        }
        let jobs = targets.map { report in
            ReturnJob(
                report: report.id, source: report.file.url, digest: report.text.digest,
                destination: destination.appending(path: report.id),
                heading: [report.student?.number, report.student?.name].compactMap(\.self)
                    .filter { !$0.isEmpty }.joined(separator: "　"),
                items: notebook.items(for: report.id).compactMap { item in
                    let targets = item.targets.filter { $0.digest == report.text.digest }
                    guard !targets.isEmpty else { return nil }
                    return ReturnItem(number: item.number, text: item.text, targets: targets)
                })
        }
        exporting = (0, jobs.count)
        writing = Task { await write(jobs, to: destination) }
    }

    func cancelExport() { writing?.cancel() }
    func forgetExport() { exported = nil }

    private func write(_ jobs: [ReturnJob], to destination: URL) async {
        var written: [String] = []
        var failures: [UnreadFile] = []
        await withTaskGroup(of: (ReturnJob, Result<Void, any Error>).self) { group in
            var waiting = jobs.makeIterator()
            func addNext() {
                guard !Task.isCancelled, let job = waiting.next() else { return }
                group.addTask { (job, Result { try ReturnWriter.write(job) }) }
            }
            for _ in 0..<4 { addNext() }
            for await (job, outcome) in group {
                switch outcome {
                case .success: written.append(job.report)
                case .failure(let error):
                    failures.append(UnreadFile(path: job.report, reason: Self.reason(for: error)))
                }
                exporting = (written.count + failures.count, jobs.count)
                addNext()
            }
        }
        // 返した番号は、次のやりとりでも変えない
        var changed = notebook
        changed.issue(written)
        _ = save(changed)
        exported = ExportOutcome(
            folder: destination, written: written.count, failures: failures,
            isCancelled: written.count + failures.count < jobs.count)
        exporting = nil
    }

    /// 保存できたときだけ、画面の指摘を変える
    private func save(_ changed: Notebook) -> Bool {
        do {
            try folder?.save(changed)
            notebook = changed
            return true
        } catch {
            problem = "指摘を保存できませんでした。\(error.localizedDescription)"
            return false
        }
    }
}
