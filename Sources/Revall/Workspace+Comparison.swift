import Foundation
import RevallCore
import RevallDesign
import RevallDocuments

/// 前回のレポートと、修正版を比べる
extension Workspace {
    /// 前回のフォルダを決めて、比べ始める
    func compare(with url: URL) {
        guard let folder else { return }
        let previous = ReportFolder(url)
        guard previous.url != folder.url else {
            problem = "同じフォルダとは比較できません。前回のレポートのフォルダを選択してください。"
            return
        }
        do {
            guard try !previous.notebook().findings.isEmpty else {
                problem = "選択したフォルダのレポートには、コメントがありません。"
                return
            }
        } catch {
            problem = "前回のレポートのフォルダを開けませんでした。\(error.localizedDescription)"
            return
        }
        var changed = notebook
        changed.link(previous: folder.relativePath(to: url))
        if save(changed) { openPrevious() }
    }

    func stopComparing() {
        var changed = notebook
        changed.link(previous: nil)
        if save(changed) { forgetComparison() }
    }

    func forgetComparison() {
        comparing?.cancel()
        comparing = nil
        previous?.close()
        previous = nil
        comparison = nil
        reviewingID = nil
    }

    /// 結びつけた前回のフォルダを読み、比べる
    func openPrevious() {
        forgetComparison()
        guard let folder, let path = notebook.previous else { return }
        let url = folder.folder(at: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            problem = "前回のレポートのフォルダが見つかりません。もう一度「前回のレポートと比較」を選択してください。"
            return
        }
        // さらに前の回は読まない
        let previous = Workspace(readStudent: readStudent, cache: cache, followsPrevious: false)
        self.previous = previous
        previous.open(url)
        comparing = Task {
            await previous.finishLoading()
            await finishLoading()
            guard !Task.isCancelled else { return }
            if let problem = previous.problem {
                self.problem = problem
                return forgetComparison()
            }
            let (old, notebook, new) = (previous.sources, previous.notebook, sources)
            let work = Task.detached { try Comparison(previous: old, notebook: notebook, current: new) }
            let made = await withTaskCancellationHandler {
                try? await work.value
            } onCancel: {
                work.cancel()
            }
            if !Task.isCancelled { comparison = made }
        }
    }

    private var sources: [ReviewSource] {
        reports.map {
            ReviewSource(
                id: $0.id, fileName: $0.fileName, student: $0.student, digest: $0.text.digest,
                pages: $0.text.pages)
        }
    }

    // MARK: - 確かめる

    var reviewing: ReviewItem? { comparison?.items.first { $0.id == reviewingID } }

    func state(of item: ReviewItem) -> FindingState {
        switch notebook.state(of: item) {
        case .fixed: .fixed
        case .remaining: .remaining
        case .needsCheck: .needsCheck
        }
    }

    /// - Parameter state: `nil` なら、アプリの見分けた結果に戻す
    func decide(_ state: ReviewState?, for items: [ReviewItem]) {
        var changed = notebook
        changed.decide(state, for: items)
        if changed != notebook { _ = save(changed) }
    }

    /// 未修正で、今回のレポートにまだ付けていないもの
    var carriable: [ReviewItem] {
        (comparison?.items ?? []).filter { notebook.state(of: $0) == .remaining && !notebook.hasCarried($0) }
    }

    /// 未修正のコメントを、同じ番号のまま今回のレポートにも付ける
    func carryRemaining() {
        var changed = notebook
        changed.carry(carriable)
        if changed != notebook { _ = save(changed) }
    }

    /// 学生ごとの様子。未修正、要確認、修正済みの順に、気をつけるものを出す
    var reviewStates: [Report.ID: FindingState] {
        let order: [FindingState] = [.remaining, .needsCheck, .fixed]
        return Dictionary(grouping: comparison?.items ?? [], by: \.report).compactMapValues { items in
            let states = Set(items.map(state(of:)))
            return order.first(where: states.contains)
        }
    }
}
