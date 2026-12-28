import AppKit
import Testing

@testable import RevallDesign

@Suite struct DesignTests {
    @Test func 件数は人と箇所を分けて書く() {
        #expect(SelectionCount(people: 4, places: 5).title == "4人・5か所")
    }

    @Test func 対象か文が空なら付けられない() {
        let some = SelectionCount(people: 1, places: 1)
        #expect(FindingEditor.canApply("直してください", to: some))
        #expect(!FindingEditor.canApply(" \n", to: some))
        #expect(!FindingEditor.canApply("直してください", to: SelectionCount(people: 0, places: 0)))
    }

    @Test func 外部へ送るときは送り先の名前を出す() {
        #expect(ProcessingPlace.external(name: "Codex").title.contains("Codex"))
    }

    @Test func 状態は色が無くても見分けられる() {
        let states = FindingState.allCases
        #expect(Set(states.map(\.symbol)).count == states.count)
        #expect(Set(states.map(\.title)).count == states.count)
    }

    @Test func 記号の名前がSFSymbolsにある() {
        let places: [ProcessingPlace] = [.thisMac, .external(name: "Codex")]
        for name in FindingState.allCases.map(\.symbol) + places.map(\.symbol) {
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name)")
        }
    }

    @Test func 抜粋は元の文を変えない() {
        let text = MatchRow.excerpt(before: "光", hit: "センサー", after: "の応答")
        #expect(String(text.characters) == "光センサーの応答")
    }
}
