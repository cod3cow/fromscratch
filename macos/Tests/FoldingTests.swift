import XCTest

final class FoldingTests: XCTestCase {
  private struct Fixtures: Decodable {
    struct Cases<Item: Decodable>: Decodable { let cases: [Item] }
    struct Block: Decodable { let start: Int; let end: Int }
    struct Ranges: Decodable { let name: String; let lines: [String]; let folds: [Block] }
    struct Toggle: Decodable { let cursorLine: Int; let folded: [Int]; let target: Int? }
    struct Toggles: Decodable { let lines: [String]; let cases: [Toggle] }
    let foldRanges: Cases<Ranges>
    let foldToggleTarget: Toggles
  }

  func testSharedFoldRangesAndShortcutTargets() throws {
    let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "cases", withExtension: "json"))
    let fixtures = try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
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
