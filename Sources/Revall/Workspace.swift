import Foundation
import Observation
import RevallCore
import RevallDesign
import RevallDocuments

/// 開いているフォルダと、山、並べて開いているレポート、検索、指摘
@MainActor @Observable
final class Workspace {
    /// 並べて開いているレポート 1 つ
    struct Opened: Identifiable, Equatable {
        /// 中身を別の人に替えても、同じ場所なら変わらない
        let id: Int
        /// 紙面に表示する箇所
        var place: Place
    }

    /// 並べて読める幅が残る数
    static let openLimit = 4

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

    var query = "" {
        didSet {
            guard query != oldValue else { return }
            if isSearching { shownFindingID = nil }
            search()
        }
    }
    /// 条件での絞り込み
    var filter = ReportFilter() {
        didSet {
            guard filter != oldValue else { return }
            if !filter.isEmpty { shownFindingID = nil }
            search()
        }
    }
    /// 絞り込んだ結果。条件が無いときと、まだ調べ終わっていないときは `nil`
    private(set) var filtered: FilterResult?
    /// 付けた箇所を表示している指摘
    var shownFindingID: Finding.ID? { didSet { if shownFindingID != oldValue { search() } } }
    /// 指摘を付ける対象
    var checked: Set<Place> = []

    /// 左から順
    private(set) var opened: [Opened] = []
    /// 次に選んだレポートを、横に加える
    var isAdding = false
    /// 並べたレポートをそろえる見出し。`nil` なら一致した箇所
    private(set) var aligned: String?
    /// ポインタを重ねているレポート
    var peeked: Report.ID?
    /// 山の変更を取り消すために使う、画面の取り消し
    @ObservationIgnored weak var undoManager: UndoManager?
    /// 前回のレポートのフォルダ。修正版を開いているときだけ持つ
    var previous: Workspace?
    /// 前回と比べた結果。比べている途中は `nil`
    var comparison: Comparison?
    /// 修正を確かめている指摘
    var reviewingID: ReviewItem.ID?
    @ObservationIgnored var comparing: Task<Void, Never>?
    @ObservationIgnored private var headings: [String: [Heading]] = [:]
    @ObservationIgnored private var nextSlot = 0

    let readStudent: ReadStudent?
    let cache: StudentCache
    private var loading: Task<Void, Never>?
    private var searching: Task<Void, Never>?
    private var writing: Task<Void, Never>?

    /// 内蔵の言語モデルが使えるか
    var canReadNames: Bool { readStudent != nil }

    /// 結びつけた前回のフォルダも読むか
    private let followsPrevious: Bool

    init(readStudent: ReadStudent?, cache: StudentCache = .standard, followsPrevious: Bool = true) {
        self.followsPrevious = followsPrevious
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
                コメントのファイル（\(ReportFolder.notebookName)）を読み込めないため、フォルダを開けませんでした。
                新しいバージョンのrevallで作成した場合は、revallをアップデートしてください。
                """
            return
        } catch {
            problem = "フォルダを開けませんでした。\(error.localizedDescription)"
            return
        }
        undoManager?.removeAllActions(withTarget: self)
        self.folder = folder
        reports = []
        unread = []
        result = SearchResult()
        checked = []
        closeAll()
        aligned = nil
        peeked = nil
        headings = [:]
        query = ""
        filter = ReportFilter()
        filtered = nil
        shownFindingID = nil
        namesLeft = 0
        reading = (0, files.count)
        loading = Task { await load(files) }
        if followsPrevious { openPrevious() }
    }

    /// ウィンドウを閉じた後に、読み込みを続けたり、全員分の文字と画像をメモリに残したりしない
    func close() {
        loading?.cancel()
        searching?.cancel()
        forgetComparison()
        undoManager?.removeAllActions(withTarget: self)
        reports = []
        result = SearchResult()
        filtered = nil
    }

    /// 読み込みと検索が終わるまで待つ (テスト用)
    func settle() async {
        await loading?.value
        await comparing?.value
        await searching?.value
        await writing?.value
    }

    private func load(_ files: [ReportFile]) async {
        var loaded: [Report] = []
        await withTaskGroup(of: (ReportFile, Result<Report, any Error>).self) { group in
            var waiting = files.makeIterator()
            func addNext() {
                guard let file = waiting.next() else { return }
                group.addTask {
                    let read = Result { try ReportReader.read(file.url) }
                    return (file, read.map { Report(file: file, text: $0, thumbnail: .draw(file.url)) })
                }
            }
            // 一度に開くと、数百人分の PDF がすべてメモリに載る
            for _ in 0..<4 { addNext() }
            for await (file, outcome) in group {
                guard !Task.isCancelled else { return group.cancelAll() }
                switch outcome {
                case .success(let report):
                    if report.text.hasNoText {
                        unread.append(UnreadFile(path: file.path, reason: "文字を読み取れません（スキャンまたは手書き）"))
                    }
                    loaded.append(report)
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
        for index in loaded.indices {
            // フォルダの名前は名簿と同じなので、本文から読み取ったものより確か
            loaded[index].student =
                loaded[index].file.student ?? students[loaded[index].text.digest] ?? nil
        }
        reports = loaded.sorted { order[$0.id, default: 0] < order[$1.id, default: 0] }
        unread.sort { order[$0.id, default: 0] < order[$1.id, default: 0] }
        reading = nil
        search()
        await readNames(into: &students)
    }

    private static func reason(for error: any Error) -> String {
        switch error as? ReportReadError {
        case .locked: "パスワードで保護されています"
        case .unreadable: "PDFとして開けません"
        case .changed: "読み込み後にPDFが変更されました。フォルダを再読み込みしてください"
        case nil: error.localizedDescription
        }
    }

    /// 読み込みと、学生名の読み取りが終わるまで待つ
    func finishLoading() async { await loading?.value }

    private func readNames(into students: inout [String: Student?]) async {
        guard let readStudent else { return }
        let targets = reports.filter {
            $0.file.student == nil && students[$0.text.digest] == nil && !$0.text.hasNoText
        }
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
            if namesLeft.isMultiple(of: 20) { try? cache.add(students) }
        }
    }

    /// 一部のページだけ、文字を読み取れないレポート。残りのページは検索できる
    var partlyUnread: [Report] {
        reports.filter { !$0.text.hasNoText && !$0.text.unreadablePages.isEmpty }
    }

    // MARK: - 山

    /// フォルダの山、手で作った山、どこにも入っていない山の順。フォルダの山は、空になると出さない
    var piles: [Pile] {
        let arrangement = notebook.piles
        let members = Dictionary(grouping: reports) { arrangement.pile(of: $0.id, folder: $0.file.group) }
        var names = folders
        names += arrangement.added.filter { !names.contains($0) }
        // フォルダの名前が変わると、動かした先の山だけが残ることがある
        names += members.keys.filter { !names.contains($0) && $0 != Arrangement.unsorted }.sorted()
        names.append(Arrangement.unsorted)
        return names.map {
            Pile(id: $0, reports: members[$0] ?? [], isAdded: arrangement.added.contains($0))
        }
        .filter { $0.isAdded || !$0.reports.isEmpty }
    }

    /// まだ何にも分けていない。俯瞰は、全員をそのまま並べる
    var isUnsorted: Bool { piles.map(\.id) == [Arrangement.unsorted] }

    /// レポートを出した人の数。1 人が複数の PDF を出していても、1 人と数える
    func people(_ ids: Set<Report.ID>) -> Int {
        Set(reports.filter { ids.contains($0.id) }.map(\.file.owner)).count
    }

    /// 1 人で複数の PDF を出した人
    var ownersOfMany: Set<String> {
        let sizes = reports.reduce(into: [String: Int]()) { $0[$1.file.owner, default: 0] += 1 }
        return Set(sizes.filter { $0.value > 1 }.keys)
    }

    private var folders: [String] {
        var names: [String] = []
        for folder in reports.compactMap(\.file.group) where !names.contains(folder) { names.append(folder) }
        return names
    }

    /// 新しい山を作るときに使えない名前
    private var pileNames: [String] { folders + piles.map(\.id) }

    /// レポートを山へ動かす
    /// - Parameter pile: `nil` なら新しい山を作る
    /// - Returns: 動かした先の山
    @discardableResult
    func move(_ ids: [Report.ID], to pile: Pile.ID?, naming name: String = "") -> Pile.ID? {
        let targets = ids.compactMap(report)
        guard !targets.isEmpty else { return nil }
        var arrangement = notebook.piles
        let pile = pile ?? arrangement.add(name, avoiding: pileNames)
        for report in targets { arrangement.move(report.id, folder: report.file.group, to: pile) }
        return arrange(arrangement) ? pile : nil
    }

    /// 元の山が空になって俯瞰に無いとき、戻せるようにその山を返す
    func hiddenHome(of report: Report) -> Pile.ID? {
        let home = report.file.group ?? Arrangement.unsorted
        return piles.contains { $0.id == home } ? nil : home
    }

    /// 内容の近さで山に分ける案を作る
    /// - Parameter pile: 分ける山。`nil` なら全員
    /// - Returns: 分けられなければ `nil`
    func grouping(in pile: Pile.ID? = nil) async -> Grouping? {
        let targets = members(of: pile).map { SearchTarget(report: $0.id, pages: $0.text.pages) }
        let work = Task.detached { try Grouping.make(targets) }
        return await withTaskCancellationHandler {
            try? await work.value
        } onCancel: {
            work.cancel()
        }
    }

    /// 案のとおりに山を作る。どの山とも似ていないレポートは、全員を分けたなら「まだ分けていない」に、
    /// 1 つの山を分けたならその山に残す
    func adopt(_ option: Grouping.Option, in pile: Pile.ID? = nil) {
        var arrangement = notebook.piles
        func inUse() -> Set<String> {
            Set(reports.map { arrangement.pile(of: $0.id, folder: $0.file.group) })
        }
        for report in members(of: pile) {
            arrangement.move(report.id, folder: report.file.group, to: pile ?? Arrangement.unsorted)
        }
        // 分け直して空になった前の山は、残さない
        let remaining = inUse()
        for name in arrangement.added where !remaining.contains(name) { arrangement.remove(name) }
        for proposed in option.piles {
            let name = arrangement.add(proposed.name, avoiding: folders + Array(remaining))
            for report in proposed.reports.compactMap({ self.report($0) }) {
                arrangement.move(report.id, folder: report.file.group, to: name)
            }
        }
        if let pile, arrangement.added.contains(pile), !inUse().contains(pile) { arrangement.remove(pile) }
        arrange(arrangement)
    }

    private func members(of pile: Pile.ID?) -> [Report] {
        guard let pile else { return reports }
        return piles.first { $0.id == pile }?.reports ?? []
    }

    /// 山の分け方を変えて保存する。「取り消す」で元に戻せる
    @discardableResult
    private func arrange(_ piles: Arrangement) -> Bool {
        let before = notebook.piles
        guard piles != before else { return true }
        var changed = notebook
        changed.piles = piles
        guard save(changed) else { return false }
        undoManager?.registerUndo(withTarget: self) { $0.arrange(before) }
        undoManager?.setActionName("グループの変更")
        return true
    }

    /// 指摘を付ける対象の人を、探した言葉を名前にした山へまとめる。対象が無ければ、条件に合う人をまとめる
    @discardableResult
    func gather() -> Pile.ID? {
        let people = checked.isEmpty && !isSearching ? (filtered?.passing ?? []) : Set(checked.map(\.report))
        let name = (isSearching ? query : filter.title).trimmingCharacters(in: .whitespacesAndNewlines)
        return move(reports.map(\.id).filter(people.contains), to: nil, naming: name)
    }

    func rename(_ pile: Pile.ID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name != pile else { return }
        var arrangement = notebook.piles
        guard arrangement.rename(pile, to: name, avoiding: pileNames) else {
            problem = name.isEmpty ? "グループ名を入力してください。" : "「\(name)」というグループはすでにあります。"
            return
        }
        arrange(arrangement)
    }

    func removePile(_ pile: Pile.ID) {
        var arrangement = notebook.piles
        arrangement.remove(pile)
        arrange(arrangement)
    }

    // MARK: - 並べて読む

    /// 紙面を開く。すでに開いているレポートなら、その箇所へ移る
    /// - Parameter adding: いま開いているものを残して、横に並べる
    func open(_ place: Place, adding: Bool = false) {
        guard report(place.report) != nil else { return }
        if let index = opened.firstIndex(where: { $0.place.report == place.report }) {
            opened[index].place = place
            return
        }
        let adding = adding || isAdding
        isAdding = false
        if adding, opened.count == Self.openLimit {
            opened[Self.openLimit - 1].place = place
        } else if adding || opened.isEmpty {
            opened.append(Opened(id: nextSlot, place: place))
            nextSlot += 1
        } else {
            opened = [Opened(id: opened[0].id, place: place)]
        }
    }

    /// 俯瞰で選んだレポートを開く。並べているものを `adding` で選ぶと、閉じる
    func openReport(_ id: Report.ID, adding: Bool = false) {
        if adding, let slot = opened.first(where: { $0.place.report == id }) {
            close(slot.id)
        } else {
            open(start(of: id), adding: adding)
        }
    }

    func close(_ slot: Opened.ID) {
        opened.removeAll { $0.id == slot }
        if opened.isEmpty { isAdding = false }
    }

    func closeAll() {
        opened = []
        isAdding = false
    }

    /// 同じ場所に、次の人か前の人を開く。検索していれば、一致した人だけをたどる
    func step(_ slot: Opened.ID, by direction: Int) {
        guard let index = opened.firstIndex(where: { $0.id == slot }) else { return }
        let current = opened[index].place.report
        let found = shownReports ?? []
        let order = piles.flatMap(\.reports).map(\.id)
            .filter { found.isEmpty || found.contains($0) || $0 == current }
        let others = Set(opened.map(\.place.report)).subtracting([current])
        guard var position = order.firstIndex(of: current) else { return }
        for _ in order {
            position = (position + direction + order.count) % order.count
            if !others.contains(order[position]) { break }
        }
        if order[position] != current { opened[index].place = start(of: order[position]) }
    }

    /// 並べたレポートを、同じ見出しか、一致した箇所でそろえる
    func align(to heading: String?) {
        aligned = heading
        for index in opened.indices { opened[index].place = start(of: opened[index].place.report) }
    }

    /// そろえられる見出し。並べているときは、2 人以上にあるものだけ
    var alignable: [String] {
        let titles = opened.map { headings(of: $0.place.report).map(\.title) }
        var seen: Set<String> = []
        return titles.flatMap(\.self).filter { title in
            seen.insert(title).inserted && titles.count { $0.contains(title) } >= min(2, titles.count)
        }
    }

    /// そろえる見出しが、このレポートに無い
    func lacksAligned(_ id: Report.ID) -> Bool {
        guard let aligned else { return false }
        return !headings(of: id).contains { $0.title == aligned }
    }

    private func headings(of id: Report.ID) -> [Heading] {
        guard let report = report(id) else { return [] }
        if let known = headings[id] { return known }
        let found = Heading.find(in: SearchTarget(report: id, pages: report.text.pages))
        headings[id] = found
        return found
    }

    /// 開いたときに見せる箇所
    private func start(of id: Report.ID) -> Place {
        if let aligned, let heading = headings(of: id).first(where: { $0.title == aligned }) {
            return heading.place
        }
        return result.matches.first { $0.place.report == id }?.place ?? .top(of: id)
    }

    // MARK: - 検索

    /// レポートごとにまとめた一致。条件で絞り込んでいるときは、箇所の無いレポートも含む
    var matches: [ReportMatches] {
        let byReport = Dictionary(grouping: result.matches, by: \.place.report)
        let shown = shownReports ?? []
        return reports.filter { shown.contains($0.id) }
            .map { ReportMatches(report: $0, matches: byReport[$0.id] ?? []) }
    }

    var isSearching: Bool { !SearchableText(query).isEmpty }
    var isFiltering: Bool { !filter.isEmpty }
    var isShowingMatches: Bool { isSearching || isFiltering || shownFinding != nil }
    var shownFinding: Finding? { notebook.findings.first { $0.id == shownFindingID } }

    /// レポートに一致した箇所をすべて、指摘を付ける対象に入れるか外す
    func setChecked(_ isOn: Bool, for id: Report.ID) {
        let places = result.matches.map(\.place).filter { $0.report == id }
        if isOn { checked.formUnion(places) } else { checked.subtract(places) }
    }

    private func search() {
        searching?.cancel()
        if let finding = shownFinding {
            show(places(of: finding), checking: false)
            return
        }
        let query = query
        let filter = filter
        let targets = reports.map { SearchTarget(report: $0.id, pages: $0.text.pages) }
        let outlines = Dictionary(uniqueKeysWithValues: reports.map { ($0.id, $0.outline) })
        searching = Task {
            // 打っている途中の言葉では探さない
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let work = Task.detached { () throws -> (filtered: FilterResult?, found: SearchResult) in
                guard !filter.isEmpty else { return (nil, try ReportSearch.search(query, in: targets)) }
                let filtered = try filter.apply(to: targets, outlines: outlines)
                // 検索の言葉もあれば、条件に合う人の中から探す
                guard !SearchableText(query).isEmpty else { return (filtered, filtered.found) }
                let passing = targets.filter { filtered.passing.contains($0.report) }
                return (filtered, try ReportSearch.search(query, in: passing))
            }
            let found = await withTaskCancellationHandler {
                try? await work.value
            } onCancel: {
                work.cancel()
            }
            guard let found, !Task.isCancelled else { return }
            filtered = found.filtered
            show(found.found, checking: true)
        }
    }

    private func show(_ found: SearchResult, checking: Bool) {
        result = found
        // 付けた箇所と、引用かもしれない箇所は、最初から外しておく
        let marked = Set(notebook.findings.flatMap { $0.targets.map(\.place) })
        let targets = checking ? found.matches.filter { !$0.isQuoted && !marked.contains($0.place) } : []
        checked = Set(targets.map(\.id))
        // 開いているレポートは、一致した箇所へ移す。一致が無ければ、見ていた所を変えない
        guard aligned == nil else { return }
        for index in opened.indices {
            let here = found.matches.filter { $0.place.report == opened[index].place.report }
            if let first = here.first, !here.contains(where: { $0.place == opened[index].place }) {
                opened[index].place = first.place
            }
        }
    }

    /// 一致したか、条件に合う人。何も探していなければ `nil`
    var shownReports: Set<Report.ID>? {
        if shownFinding == nil, !isSearching, isFiltering { return filtered?.passing }
        return isShowingMatches ? Set(result.matches.map(\.place.report)) : nil
    }

    /// 節の名前として選べる見出し。多くのレポートにある順
    var headingTitles: [String] {
        var counts: [String: Int] = [:]
        for title in reports.flatMap(\.outline.titles) { counts[title, default: 0] += 1 }
        return counts.filter { $0.value > 1 || reports.count < 4 }
            .sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(20).map(\.key)
    }

    /// 字数を言われなかった条件に、いま開いているレポートから決めた目安を入れる
    func completed(_ filter: ReportFilter) -> ReportFilter {
        var filter = filter
        for index in filter.conditions.indices where filter.conditions[index].isGuess {
            let condition = filter.conditions[index]
            filter.conditions[index].letters =
                ReportFilter.suggestedLetters(
                    for: condition.kind, section: condition.section, in: reports.map(\.outline)) ?? 0
        }
        return filter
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

    /// 一致した箇所から、指摘を付ける対象を選べる
    var canChoose: Bool { (isSearching || isFiltering) && shownFinding == nil && !result.matches.isEmpty }

    var selection: SelectionCount {
        SelectionCount(people: people(Set(checked.map(\.report))), places: checked.count)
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
                text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                query: isSearching ? query : filter.title, targets: targets))
        if save(changed) { checked = [] }
    }

    func remove(_ id: Finding.ID) {
        var changed = notebook
        changed.findings.removeAll { $0.id == id }
        if save(changed), shownFindingID == id { shownFindingID = nil }
    }

    // MARK: - 書き出し

    /// 書き出すレポート
    /// - Parameter pile: `nil` なら、すべての山
    func exportTargets(in pile: Pile.ID? = nil, includingUnmarked: Bool) -> [Report] {
        let candidates = piles.filter { pile == nil || $0.id == pile }.flatMap(\.reports)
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
            problem = "レポートのフォルダ内には書き出せません。別の場所を選択してください。"
            return
        } catch {
            problem = "書き出し先のフォルダを作成できませんでした。\(error.localizedDescription)"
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
    func save(_ changed: Notebook) -> Bool {
        do {
            try folder?.save(changed)
            notebook = changed
            return true
        } catch {
            problem = "変更を保存できませんでした。\(error.localizedDescription)"
            return false
        }
    }
}
