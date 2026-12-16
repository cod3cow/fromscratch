import Foundation

struct FoldPosition: Equatable, Hashable {
  let line: Int
  let column: Int
}

struct FoldBlock: Equatable {
  let position: FoldPosition
  let lastLine: Int
  let range: NSRange
}

struct FoldDocument {
  private struct Heading {
    let position: FoldPosition
    let end: Int
    let depth: Int
  }

  private(set) var blocks: [Int: FoldBlock] = [:]
  private var lineStarts: [Int] = []
  private var lineEnds: [Int] = []
  var lineCount: Int { lineStarts.count }

  init(_ note: String) {
    // CodeMirror 1.x counted only CR, LF and CRLF as line breaks.
    let text = Array(note.utf16)
    var stack: [Heading] = []
    var lastNonblank: Heading?
    var start = 0
    while start < text.count {
      var end = start
      while end < text.count && text[end] != 0x0A && text[end] != 0x0D { end += 1 }
      var next = min(end + 1, text.count)
      if end < text.count && text[end] == 0x0D && next < text.count && text[next] == 0x0A {
        next += 1
      }
      let line = lineStarts.count
      lineStarts.append(start)
      lineEnds.append(end)
      if let depth = Self.indentation(in: text, from: start, to: end) {
        while let heading = stack.last, heading.depth >= depth {
          stack.removeLast()
          addBlock(from: heading, through: lastNonblank)
        }
        let current = Heading(position: FoldPosition(line: line, column: end - start), end: end, depth: depth)
        stack.append(current)
        lastNonblank = current
      }
      if next == text.count && next > end {
        lineStarts.append(next)
        lineEnds.append(next)
      }
      start = next
    }
    if lineStarts.isEmpty {
      lineStarts.append(0)
      lineEnds.append(0)
    }
    for heading in stack {
      addBlock(from: heading, through: lastNonblank)
    }
  }

  func position(at offset: Int) -> FoldPosition {
    let line = line(at: offset)
    return FoldPosition(line: line, column: min(offset, lineEnds[line]) - lineStarts[line])
  }

  func offset(for position: FoldPosition) -> Int {
    let start = lineStarts[position.line]
    return start + min(position.column, lineEnds[position.line] - start)
  }

  func range(of line: Int) -> NSRange {
    NSRange(location: lineStarts[line], length: lineEnds[line] - lineStarts[line])
  }

  func lineBreak(after line: Int) -> NSRange {
    let end = lineEnds[line]
    let next = line + 1 < lineCount ? lineStarts[line + 1] : end
    return NSRange(location: end, length: next - end)
  }

  func line(at offset: Int) -> Int {
    var lower = 0
    var upper = lineStarts.count
    while lower < upper {
      let middle = lower + (upper - lower) / 2
      if lineStarts[middle] <= offset {
        lower = middle + 1
      } else {
        upper = middle
      }
    }
    return max(0, lower - 1)
  }

  func toggleTarget(line: Int, folded: Set<Int>) -> Int? {
    if blocks[line] != nil { return line }
    guard line > 0 else { return nil }
    return stride(from: line - 1, through: 0, by: -1).first {
      guard let block = blocks[$0] else { return false }
      return block.lastLine >= line && !folded.contains($0)
    }
  }

  func restored(_ positions: [FoldPosition]) -> [FoldBlock] {
    Set(positions.map(\.line)).sorted().compactMap { blocks[$0] }
  }

  static func outermost(_ sortedBlocks: [FoldBlock]) -> [FoldBlock] {
    var result: [FoldBlock] = []
    for block in sortedBlocks where block.range.location >= (result.last.map { NSMaxRange($0.range) } ?? 0) {
      result.append(block)
    }
    return result
  }

  private mutating func addBlock(from heading: Heading, through last: Heading?) {
    guard let last, last.position.line > heading.position.line else { return }
    blocks[heading.position.line] = FoldBlock(
      position: heading.position, lastLine: last.position.line,
      range: NSRange(location: heading.end, length: last.end - heading.end))
  }

  private static func indentation(in text: [UInt16], from start: Int, to end: Int) -> Int? {
    var column = 0
    for offset in start..<end {
      guard let next = indentationColumn(after: text[offset], column: column) else { return column }
      column = next
    }
    return nil
  }

  static func indentationColumn(after unit: UInt16, column: Int) -> Int? {
    switch unit {
    case 0x09: return column + 4 - column % 4
    case 0x0B, 0x0C, 0x20, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF:
      return column + 1
    default: return nil
    }
  }
}
