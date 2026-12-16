import Foundation

struct LineEdit {
  let range: NSRange
  let text: String
}

struct LineEditing {
  enum Command { case checkbox, tab, unindent, newline, delete, moveUp, moveDown }

  struct Change {
    let edits: [LineEdit]
    let selections: [NSRange]
  }

  let text: NSString
  let document: FoldDocument

  func plan(_ command: Command, selections: [NSRange]) -> Change {
    var lines = IndexSet()
    let inclusive = command == .checkbox || command == .delete
    for selection in selections {
      let span = affectedLines(selection, inclusive: inclusive)
      lines.insert(integersIn: span.lowerBound..<(span.upperBound + 1))
    }

    switch command {
    case .moveUp, .moveDown:
      return move(lines, selections: selections, delta: command == .moveUp ? -1 : 1)
    case .newline:
      let ordered = selections.indices.sorted { selections[$0].location < selections[$1].location }
      var cursors = selections
      var delta = 0
      let edits = ordered.enumerated().map { index, original in
        let next = index + 1 < ordered.count ? selections[ordered[index + 1]].location : text.length
        let edit = newlineEdit(selections[original], upTo: next)
        let inserted = edit.text.utf16.count
        cursors[original] = NSRange(location: edit.range.location + delta + inserted, length: 0)
        delta += inserted - edit.range.length
        return edit
      }
      return Change(edits: edits, selections: cursors)
    case .checkbox, .tab, .unindent, .delete:
      let edits: [LineEdit]
      if command == .delete {
        edits = lines.rangeView.compactMap(deleteEdit)
      } else if command == .tab && selections.allSatisfy({ $0.length == 0 }) {
        edits = selections.map { LineEdit(range: $0, text: "\t") }.sorted { $0.range.location < $1.range.location }
      } else {
        edits = lines.compactMap { editLine($0, command: command) }
      }
      return Change(edits: edits, selections: selections.map { selection in
        let deleting = command == .delete
        let start = mapOffset(selection.location, across: edits,
          beforeInsertion: selection.length > 0 && document.position(at: selection.location).column == 0,
          deleting: deleting)
        let end = mapOffset(NSMaxRange(selection), across: edits, deleting: deleting)
        return NSRange(location: start, length: end - start)
      })
    }
  }

  private func affectedLines(_ selection: NSRange, inclusive: Bool) -> ClosedRange<Int> {
    let first = document.line(at: selection.location)
    let end = document.position(at: NSMaxRange(selection))
    let last = !inclusive && selection.length > 0 && end.column == 0 ? end.line - 1 : end.line
    return first...max(first, last)
  }

  private func leadingWhitespace(in range: NSRange) -> (end: Int, columns: Int) {
    var offset = range.location
    var column = 0
    while offset < NSMaxRange(range),
      let next = FoldDocument.indentationColumn(after: text.character(at: offset), column: column)
    {
      column = next
      offset += 1
    }
    return (offset, column)
  }

  private func editLine(_ line: Int, command: Command) -> LineEdit? {
    let range = document.range(of: line)
    let prefix = leadingWhitespace(in: range)
    if command == .checkbox {
      let body = text.substring(with: NSRange(location: prefix.end, length: NSMaxRange(range) - prefix.end))
      if body.hasPrefix("[✓] ") || body.hasPrefix("[ ] ") {
        let check = body.hasPrefix("[✓] ") ? " " : "✓"
        return LineEdit(range: NSRange(location: prefix.end + 1, length: 1), text: check)
      }
      return LineEdit(range: NSRange(location: prefix.end, length: 0), text: "[ ] ")
    }

    let columns = max(0, prefix.columns + (command == .tab ? 4 : -4))
    let indentation = String(repeating: "\t", count: columns / 4) + String(repeating: " ", count: columns % 4)
    let original = NSRange(location: range.location, length: prefix.end - range.location)
    if text.substring(with: original) == indentation { return nil }
    return LineEdit(range: original, text: indentation)
  }

  private func newlineEdit(_ selection: NSRange, upTo limit: Int) -> LineEdit {
    let first = document.line(at: selection.location)
    let line = document.range(of: first)
    let left = NSRange(location: line.location, length: selection.location - line.location)
    let prefix = leadingWhitespace(in: left)
    let indentation = text.substring(with: NSRange(location: left.location, length: prefix.end - left.location))
    let after = NSMaxRange(selection)
    let last = document.range(of: document.line(at: after))
    let tail = leadingWhitespace(in: NSRange(location: after, length: max(0, min(NSMaxRange(last), limit) - after)))
    var separator = document.lineBreak(after: first)
    if separator.length == 0 && first > 0 { separator = document.lineBreak(after: first - 1) }
    var newline = separator.length == 0 ? "\n" : text.substring(with: separator)
    let followsCR = selection.location > 0 && text.character(at: selection.location - 1) == 0x0D
    let precedesLF = tail.end < text.length && text.character(at: tail.end) == 0x0A
    if (newline == "\n" && followsCR) || (newline == "\r" && indentation.isEmpty && precedesLF) {
      newline = "\r\n"
    }
    return LineEdit(range: NSRange(location: selection.location, length: tail.end - selection.location),
      text: newline + indentation)
  }

  private func deleteEdit(_ lines: Range<Int>) -> LineEdit? {
    let start = document.range(of: lines.lowerBound).location
    let end = NSMaxRange(document.lineBreak(after: lines.upperBound - 1))
    guard start != end else { return nil }
    // Keep the retained CR and LF delimiters separate when a deletion joins them.
    let joinsCRAndLF = start > 0 && end < text.length
      && text.character(at: start - 1) == 0x0D && text.character(at: end) == 0x0A
    return LineEdit(range: NSRange(location: start, length: end - start), text: joinsCRAndLF ? "\r" : "")
  }

  private func move(_ lines: IndexSet, selections: [NSRange], delta: Int) -> Change {
    var edits: [LineEdit] = []
    var moved = IndexSet()
    for run in lines.rangeView {
      if (delta < 0 && run.lowerBound == 0) || (delta > 0 && run.upperBound == document.lineCount) { continue }
      let first = run.lowerBound + min(0, delta)
      let last = run.upperBound - 1 + max(0, delta)
      let order = delta < 0 ? Array(run) + [first] : [last] + Array(run)
      var replacement = ""
      var previousWasCR = first > 0 && text.substring(with: document.lineBreak(after: first - 1)) == "\r"
      var end = NSMaxRange(document.range(of: last))
      for (index, source) in order.enumerated() {
        let body = text.substring(with: document.range(of: source))
        replacement += body
        let originalBreak = document.lineBreak(after: first + index)
        let separator = text.substring(with: originalBreak)
        // A blank line between a lone CR and LF must remain a separate line.
        let joinsCRAndLF = body.isEmpty && previousWasCR && separator == "\n"
        if index < order.count - 1 {
          replacement += joinsCRAndLF ? "\r\n" : separator
        } else if joinsCRAndLF {
          replacement += "\r\n"
          end = NSMaxRange(originalBreak)
        }
        previousWasCR = separator == "\r"
      }
      let start = document.range(of: first).location
      edits.append(LineEdit(range: NSRange(location: start, length: end - start), text: replacement))
      moved.insert(integersIn: run)
    }
    guard !edits.isEmpty else { return Change(edits: [], selections: selections) }
    let updated = NSMutableString(string: text as String)
    for edit in edits.reversed() { updated.replaceCharacters(in: edit.range, with: edit.text) }
    let result = FoldDocument(updated as String)
    func movedOffset(_ offset: Int, by shift: Int) -> Int {
      let position = document.position(at: offset)
      let line = position.line + shift
      if line >= result.lineCount { return updated.length }
      return result.offset(for: FoldPosition(line: max(0, line), column: position.column))
    }
    return Change(edits: edits, selections: selections.map { selection in
      let shift = moved.contains(document.line(at: selection.location)) ? delta : 0
      let start = movedOffset(selection.location, by: shift)
      let end = movedOffset(NSMaxRange(selection), by: shift)
      return NSRange(location: start, length: end - start)
    })
  }

  private func mapOffset(_ offset: Int, across edits: [LineEdit], beforeInsertion: Bool = false,
    deleting: Bool = false
  ) -> Int {
    var delta = 0
    for edit in edits {
      if offset < edit.range.location || (beforeInsertion && offset == edit.range.location) { break }
      if offset <= NSMaxRange(edit.range) {
        return edit.range.location + delta + (deleting ? 0 : edit.text.utf16.count)
      }
      delta += edit.text.utf16.count - edit.range.length
    }
    return offset + delta
  }
}
