import XCTest

final class FoldingTests: XCTestCase {
  private struct Fixtures: Decodable {
    struct Cases<Item: Decodable>: Decodable { let cases: [Item] }
    struct Block: Decodable { let start: Int; let end: Int }
    struct Ranges: Decodable { let name: String; let lines: [String]; let folds: [Block] }
    struct Toggle: Decodable { let cursorLine: Int; let folded: [Int]; let target: Int? }
    struct Toggles: Decodable { let lines: [String]; let cases: [Toggle] }
    struct Checkbox: Decodable { let name: String; let lines: [String]; let selection: [Int]; let result: [String] }
    struct Jump: Decodable {
      struct Cursor: Decodable { let line: Int; let ch: Int }
      struct Example: Decodable {
        let input: String
        let line: Int?
        let column: Int?

        enum CodingKeys: String, CodingKey { case input, line, ch }

        init(from decoder: Decoder) throws {
          let data = try decoder.container(keyedBy: CodingKeys.self)
          input = try data.decode(String.self, forKey: .input)
          line = try data.decodeIfPresent(Int.self, forKey: .line)
          column = try? data.decode(Int.self, forKey: .ch)
        }
      }

      let lineCount: Int
      let cursor: Cursor
      let cases: [Example]
    }
    let foldRanges: Cases<Ranges>
    let foldToggleTarget: Toggles
    let jumpToLine: Jump
    let checkboxToggle: Cases<Checkbox>
  }

  private func loadFixtures() throws -> Fixtures {
    let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "cases", withExtension: "json"))
    return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
  }

  func testSharedFoldRangesAndShortcutTargets() throws {
    let fixtures = try loadFixtures()
    for example in fixtures.foldRanges.cases {
      let doc = FoldDocument(example.lines.joined(separator: "\n"))
      XCTAssertEqual(doc.blocks.keys.sorted(), example.folds.map(\.start), example.name)
      for block in example.folds {
        XCTAssertEqual(doc.blocks[block.start]?.lastLine, block.end, example.name)
      }
    }

    let doc = FoldDocument(fixtures.foldToggleTarget.lines.joined(separator: "\n"))
    for example in fixtures.foldToggleTarget.cases {
      XCTAssertEqual(doc.toggleTarget(line: example.cursorLine, folded: Set(example.folded)), example.target)
    }
    XCTAssertNil(FoldDocument("parent\n\tchild\nnext").toggleTarget(line: 2, folded: []))
  }

  func testSharedJumpTargets() throws {
    let fixture = try loadFixtures().jumpToLine
    let current = FoldPosition(line: fixture.cursor.line, column: fixture.cursor.ch)
    for example in fixture.cases {
      let expected = example.line.map { FoldPosition(line: $0, column: example.column ?? current.column) }
      XCTAssertEqual(JumpToLine.parse(example.input, current: current, lineCount: fixture.lineCount),
        expected, example.input)
    }
    XCTAssertNil(JumpToLine.parse("7 junk", current: current, lineCount: 10))
    XCTAssertEqual(JumpToLine.parse("99999999999999999999:0", current: current, lineCount: 10)?.line, 9)
  }

  func testSharedCheckboxCases() throws {
    for example in try loadFixtures().checkboxToggle.cases {
      let note = example.lines.joined(separator: "\n")
      let document = FoldDocument(note)
      let first = document.range(of: example.selection[0]).location
      let last = document.range(of: example.selection[1]).location
      let result = NSMutableString(string: note)
      let change = LineEditing(text: result, document: document)
        .plan(.checkbox, selections: [NSRange(location: first, length: last - first)])
      for edit in change.edits.reversed() { result.replaceCharacters(in: edit.range, with: edit.text) }
      XCTAssertEqual(result as String, example.result.joined(separator: "\n"), example.name)
    }
  }

  func testFoldPositionUsesUTF16AndIgnoresInvalidHeadings() throws {
    let doc = FoldDocument("📌 root\r\n\tchild\r\n\t\tgrandchild\r\nnext")
    let folded = [FoldPosition(line: 0, column: 6), FoldPosition(line: 1, column: 6),
      FoldPosition(line: 3, column: 4), FoldPosition(line: 40, column: 1)]
    XCTAssertEqual(doc.restored(folded).map(\.position),
      [FoldPosition(line: 0, column: 7), FoldPosition(line: 1, column: 6)])
    XCTAssertEqual(FoldDocument("a\u{2029}b\n\tchild").blocks[0]?.position,
      FoldPosition(line: 0, column: 3))
  }
}
