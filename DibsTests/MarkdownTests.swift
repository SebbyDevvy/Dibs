import Foundation
import Testing
@testable import Dibs

struct MarkdownTests {
    private func blocks(_ source: String) -> [MarkdownDocument.Block] { MarkdownDocument(source, repository: "demo/trailhead").blocks }
    private func text(_ block: MarkdownDocument.Block?) -> String? {
        switch block {
        case .paragraph(let text), .heading(_, let text): String(text.characters)
        default: nil
        }
    }

    @Test func headingsParagraphsAndRules() {
        let found = blocks("## Title\n\nOne\nTwo\n\n---\n\nThree")
        guard case .heading(2, _) = found.first else { Issue.record("no heading"); return }
        #expect(found.count == 4)
        // GitHub keeps line breaks in issues.
        #expect(text(found[1]) == "One\nTwo")
        #expect(found[2] == .rule)
    }

    @Test func nestedChecklists() throws {
        let document = MarkdownDocument("- [x] Done\n- [ ] Not\n  - [ ] Inside\n- Plain")
        guard case .list(let items) = document.blocks.first else { Issue.record("no list"); return }
        #expect(items.map(\.isChecked) == [true, false, nil])
        #expect(text(items[0].blocks.first) == "Done")
        guard case .list(let inner) = items[1].blocks.last else { Issue.record("no inner list"); return }
        #expect(inner.first?.taskIndex == 2)
        #expect(document.taskCount == 3)
    }

    @Test func tablesKeepEmptyCells() {
        guard case .table(let header, let rows, let alignments) = blocks("| A | B |\n| --- | ---: |\n| 1 |  |\n| | 2 |").first else { Issue.record("no table"); return }
        #expect(header.map { String($0.characters) } == ["A", "B"])
        #expect(rows.map { $0.map { String($0.characters) } } == [["1", ""], ["", "2"]])
        #expect(alignments == [.leading, .trailing])
    }

    @Test func alertsQuotesAndCode() {
        guard case .quote(let inside, .warning) = blocks("> [!WARNING]\n> Careful").first else { Issue.record("no alert"); return }
        #expect(text(inside.first) == "Careful")
        guard case .quote(_, nil) = blocks("> Said").first else { Issue.record("no quote"); return }
        #expect(blocks("```swift\nlet a = \"<!-- x -->\"\n```") == [.code("let a = \"<!-- x -->\"", language: "swift")])
    }

    @Test func htmlPeoplePaste() {
        let found = blocks("Before\n<img width=\"300\" alt=\"Map\" src=\"https://example.com/a.png\" />\n<!-- hidden\nstill hidden -->After")
        #expect(found.contains(.image(URL(string: "https://example.com/a.png")!, "Map")))
        #expect(found.compactMap(text).joined(separator: " ").contains("After"))
        #expect(!found.compactMap(text).joined().contains("hidden"))
    }

    @Test func references() throws {
        guard case .paragraph(let text) = blocks("See #12, other/repo#7, @sam and https://example.com/x. Not `#9` or a#b.").first else { Issue.record("no text"); return }
        #expect(text.runs.compactMap { $0.link?.absoluteString } == [
            "https://github.com/demo/trailhead/issues/12", "https://github.com/other/repo/issues/7", "https://github.com/sam", "https://example.com/x",
        ])
    }

    @Test func checkingABoxChangesOnlyThatBox() {
        let source = "- [ ] One\n```\n- [ ] Code\n```\n* [x] Two\n1. [ ] Three"
        #expect(MarkdownDocument(source).taskCount == 3)
        #expect(MarkdownSource.toggleTask(1, of: 3, in: source) == "- [ ] One\n```\n- [ ] Code\n```\n* [ ] Two\n1. [ ] Three")
        #expect(MarkdownSource.toggleTask(2, of: 3, in: source)?.hasSuffix("1. [x] Three") == true)
        // Something doesn't line up, so change nothing.
        #expect(MarkdownSource.toggleTask(0, of: 2, in: source) == nil)
    }

    @Test func privateImagesUseTheSignedAddress() {
        let id = "0f8fad5b-d9cb-469f-a165-70867728950e"
        let signed = MarkdownSource.signedImages(in: "<img src=\"https://private-user-images.githubusercontent.com/1/2-\(id).png?jwt=a&amp;b=c\">")
        let resolved = MarkdownSource.resolve(URL(string: "https://github.com/user-attachments/assets/\(id)")!, with: signed)
        #expect(resolved.absoluteString == "https://private-user-images.githubusercontent.com/1/2-\(id).png?jwt=a&b=c")
    }
}

struct MarkdownEditingTests {
    private typealias State = MarkdownEditing.State

    @Test func marksGoOnAndComeOff() {
        let bold = MarkdownEditing.apply(.bold, to: State(text: "a word", selection: 2..<6))
        #expect(bold == State(text: "a **word**", selection: 4..<8))
        #expect(MarkdownEditing.apply(.bold, to: bold) == State(text: "a word", selection: 2..<6))
    }

    @Test func listsCoverEveryChosenLine() {
        let list = MarkdownEditing.apply(.checklist, to: State(text: "one\ntwo", selection: 1..<5))
        #expect(list.text == "- [ ] one\n- [ ] two")
        #expect(MarkdownEditing.apply(.checklist, to: list).text == "one\ntwo")
        #expect(MarkdownEditing.apply(.numbers, to: list).text == "1. one\n2. two")
    }

    @Test func linksAndCode() {
        #expect(MarkdownEditing.apply(.link, to: State(text: "docs", selection: 0..<4)) == State(text: "[docs](url)", selection: 7..<10))
        #expect(MarkdownEditing.apply(.link, to: State(text: "https://a.b", selection: 0..<11)) == State(text: "[](https://a.b)", selection: 1..<1))
        #expect(MarkdownEditing.apply(.code, to: State(text: "a\nb", selection: 0..<3)).text == "```\na\nb\n```")
    }

    @Test(arguments: [("- one", "- one\n- "), ("  * [x] one", "  * [x] one\n  * [ ] "), ("9. one", "9. one\n10. ")])
    func returnContinuesAList(old: String, new: String) {
        let next = MarkdownEditing.continueList(from: old, to: State(text: old + "\n", selection: (old.count + 1)..<(old.count + 1)))
        #expect(next == State(text: new, selection: new.count..<new.count))
    }

    @Test(arguments: [("one two", "one **two**"), ("aaa", "aa"), ("👩‍💻 é", "👩‍💻 **é**"), ("same", "same"), ("", "new"), ("a\n", "a\n- ")])
    func onlyTheDifferenceIsReplaced(old: String, new: String) {
        let change = MarkdownEditing.change(from: old, to: new)
        #expect((old as NSString).replacingCharacters(in: change.range, with: change.new) == new)
    }

    @Test func selectionsSurviveEmoji() throws {
        let state = State(text: "👩‍💻 word", selection: 2..<6)
        #expect(state.nsSelection == NSRange(location: 6, length: 4))
        #expect(State(text: state.text, nsSelection: state.nsSelection) == state)
    }

    @Test func returnOnAnEmptyItemEndsTheList() {
        let next = MarkdownEditing.continueList(from: "- one\n- ", to: State(text: "- one\n- \n", selection: 9..<9))
        #expect(next == State(text: "- one\n", selection: 6..<6))
        #expect(MarkdownEditing.continueList(from: "plain", to: State(text: "plain\n", selection: 6..<6)) == nil)
    }
}
