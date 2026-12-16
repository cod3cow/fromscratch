import AppKit

final class FoldingTextView: NSTextView, NSLayoutManagerDelegate, NSTextStorageDelegate {
  var foldsDidChange: (() -> Void)?

  private var document: FoldDocument?
  private var folded: [FoldBlock] = []
  private var visibleFolds: [FoldBlock] = []
  private var foldsNeedReconciliation = false
  private var buttons: [Int: [NSButton]] = [:]
  private var hoveredLine: Int?
  private var mouseTracking: NSTrackingArea?
  private var performingFindAction = false

  func restoreFolds(_ positions: [FoldPosition]) {
    layoutManager?.delegate = self
    textStorage?.delegate = self
    guard !positions.isEmpty else { return }
    changeFolds(to: foldDocument.restored(positions), notify: false)
  }

  var foldPositions: [FoldPosition] {
    reconcileFolds()
    return folded.reversed().map(\.position)
  }

  var cursorPosition: FoldPosition {
    foldDocument.position(at: selectedRange().location)
  }

  func jump(to input: String) {
    let document = foldDocument
    guard let destination = JumpToLine.parse(input, current: cursorPosition, lineCount: document.lineCount)
    else { return }
    let text = string as NSString
    var offset = document.offset(for: destination)
    if offset < text.length && (0xDC00...0xDFFF).contains(text.character(at: offset)) {
      offset -= 1
    }
    changeFolds(to: folded.filter { offset <= $0.range.location || offset > NSMaxRange($0.range) })
    let range = NSRange(location: offset, length: 0)
    setSelectedRange(range)
    scrollRangeToVisible(range)
  }

  @objc func toggleFold(_ sender: Any?) {
    reconcileFolds()
    let line = foldDocument.line(at: selectedRange().location)
    guard let target = foldDocument.toggleTarget(line: line, folded: Set(folded.map { $0.position.line })) else { return }
    toggleFold(at: target)
  }

  @objc func foldAll(_ sender: Any?) {
    changeFolds(to: FoldDocument.outermost(foldDocument.blocks.values.sorted { $0.position.line < $1.position.line }))
    moveCaretOutsideFold()
  }

  @objc func unfoldAll(_ sender: Any?) {
    changeFolds(to: [])
  }

  @objc func toggleCheckbox(_ sender: Any?) { editLines(.checkbox) }
  @objc func deleteCurrentLines(_ sender: Any?) { editLines(.delete) }
  @objc func moveLinesUp(_ sender: Any?) { editLines(.moveUp) }
  @objc func moveLinesDown(_ sender: Any?) { editLines(.moveDown) }

  override func insertTab(_ sender: Any?) { editLines(.tab) }
  override func insertBacktab(_ sender: Any?) { editLines(.unindent) }
  override func insertNewline(_ sender: Any?) { editLines(.newline) }

  private func editLines(_ command: LineEditing.Command) {
    guard isEditable else { return }
    let editing = LineEditing(text: string as NSString, document: foldDocument)
    let plan = editing.plan(command, selections: selectedRanges.map(\.rangeValue))
    guard !plan.edits.isEmpty else { return }
    breakUndoCoalescing()
    guard shouldChangeText(inRanges: plan.edits.map { NSValue(range: $0.range) },
      replacementStrings: plan.edits.map(\.text)) else { return }
    for edit in plan.edits.reversed() {
      textStorage?.replaceCharacters(in: edit.range, with: edit.text)
    }
    setSelectedRanges(plan.selections.map { NSValue(range: $0) }, affinity: .downstream, stillSelecting: false)
    didChangeText()
    breakUndoCoalescing()
    scrollRangeToVisible(NSRange(location: selectedRange().location, length: 0))
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if let window, window.firstResponder !== self { return super.performKeyEquivalent(with: event) }
    let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
    let keys: Set<String> = ["[", "]"]
    let key = event.charactersIgnoringModifiers ?? ""
    if modifiers == .command {
      switch key.utf16.first {
      case UInt16(NSUpArrowFunctionKey): moveLinesUp(nil); return true
      case UInt16(NSDownArrowFunctionKey): moveLinesDown(nil); return true
      case UInt16(NSHomeFunctionKey): moveToBeginningOfDocument(nil); return true
      case UInt16(NSEndFunctionKey): moveToEndOfDocument(nil); return true
      default: break
      }
      if key.lowercased() == "d" { deleteCurrentLines(nil); return true }
      if key.lowercased() == "l" || key == "/" { toggleCheckbox(nil); return true }
    }
    if modifiers.contains(.command), !modifiers.contains(.control), event.characters == "/" {
      toggleCheckbox(nil)
      return true
    }
    let bracket = keys.contains(event.characters ?? "") || keys.contains(key)
    if (modifiers == .command && event.charactersIgnoringModifiers?.lowercased() == "k")
      || (modifiers.contains(.command) && !modifiers.contains(.control) && bracket) {
      toggleFold(nil)
      return true
    }
    return super.performKeyEquivalent(with: event)
  }

  override func performTextFinderAction(_ sender: Any?) {
    performingFindAction = true
    defer { performingFindAction = false }
    super.performTextFinderAction(sender)
  }

  override func scrollRangeToVisible(_ range: NSRange) {
    // Find scrolls the selected match here. Keep folds when scrolling a selection around a block.
    if range.length > 0 {
      let finding = performingFindAction
        || (enclosingScrollView?.isFindBarVisible == true && window?.firstResponder !== self)
      let remaining = folded.filter {
        let hidden = $0.range
        if finding { return NSIntersectionRange(range, hidden).length == 0 }
        return !NSLocationInRange(range.location, hidden) && !NSLocationInRange(NSMaxRange(range) - 1, hidden)
      }
      if remaining != folded { changeFolds(to: remaining) }
    }
    super.scrollRangeToVisible(range)
  }

  func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
    range editedRange: NSRange, changeInLength delta: Int
  ) {
    guard editedMask.contains(.editedCharacters) else { return }
    document = nil
    hoveredLine = nil
    let previous = folded
    guard !previous.isEmpty else {
      needsLayout = true
      return
    }

    let oldEnd = NSMaxRange(editedRange) - delta
    var touched: [FoldBlock] = []
    folded = previous.compactMap { block in
      if oldEnd < block.range.location {
        return FoldBlock(position: block.position, lastLine: block.lastLine,
          range: NSRange(location: block.range.location + delta, length: block.range.length))
      }
      if editedRange.location > NSMaxRange(block.range) { return block }
      touched.append(block)
      return nil
    }
    visibleFolds = FoldDocument.outermost(folded)
    foldsNeedReconciliation = !folded.isEmpty
    needsLayout = true
    if !touched.isEmpty {
      // NSTextStorage is still processing the edit. Refresh untouched layout after it returns.
      DispatchQueue.main.async { [weak self, touched] in
        guard let self else { return }
        self.invalidateLayout(for: touched)
      }
    }
  }

  func layoutManager(_ manager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
    properties: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes: UnsafePointer<Int>,
    font: NSFont, forGlyphRange glyphRange: NSRange
  ) -> Int {
    guard !visibleFolds.isEmpty, glyphRange.length > 0 else { return 0 }
    let first = characterIndexes[0]
    let last = characterIndexes[glyphRange.length - 1]
    let candidate = firstFold(endingAfter: min(first, last))
    guard candidate < visibleFolds.count, visibleFolds[candidate].range.location <= max(first, last) else { return 0 }
    var updated = Array(UnsafeBufferPointer(start: properties, count: glyphRange.length))
    for index in updated.indices {
      let character = characterIndexes[index]
      let fold = firstFold(endingAfter: character)
      if fold < visibleFolds.count && NSLocationInRange(character, visibleFolds[fold].range) {
        updated[index] = .null
      }
    }
    updated.withUnsafeBufferPointer {
      manager.setGlyphs(glyphs, properties: $0.baseAddress!, characterIndexes: characterIndexes,
        font: font, forGlyphRange: glyphRange)
    }
    return glyphRange.length
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let mouseTracking { removeTrackingArea(mouseTracking) }
    let tracking = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited],
      owner: self, userInfo: nil)
    addTrackingArea(tracking)
    mouseTracking = tracking
  }

  override func mouseMoved(with event: NSEvent) {
    super.mouseMoved(with: event)
    guard let manager = layoutManager, let container = textContainer, !string.isEmpty else { return }
    let point = convert(event.locationInWindow, from: nil)
    let textPoint = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
    let index = manager.glyphIndex(for: textPoint, in: container)
    guard index < manager.numberOfGlyphs else { return }
    let rect = manager.lineFragmentRect(forGlyphAt: index, effectiveRange: nil)
    let line = rect.minY <= textPoint.y && textPoint.y < rect.maxY
      ? foldDocument.line(at: manager.characterIndexForGlyph(at: index)) : nil
    if hoveredLine != line {
      hoveredLine = line
      needsLayout = true
    }
  }

  override func mouseExited(with event: NSEvent) {
    super.mouseExited(with: event)
    hoveredLine = nil
    needsLayout = true
  }

  func invalidateActiveLine() {
    setNeedsDisplay(visibleRect)
  }

  override func drawBackground(in dirtyRect: NSRect) {
    super.drawBackground(in: dirtyRect)
    guard let manager = layoutManager, let container = textContainer,
      let text = textStorage?.mutableString else { return }
    let offset = min(selectedRange().location, text.length)
    var rectangle: NSRect
    if offset == text.length && (text.length == 0 || manager.extraLineFragmentRect.height > 0) {
      rectangle = manager.extraLineFragmentRect
    } else {
      let character = min(offset, text.length - 1)
      let line = text.lineRange(for: NSRange(location: character, length: 0))
      let dirty = dirtyRect.offsetBy(dx: -textContainerOrigin.x, dy: -textContainerOrigin.y)
      let visible = manager.glyphRange(forBoundingRectWithoutAdditionalLayout: dirty, in: container)
      guard visible.length > 0 else { return }
      let characters = manager.characterRange(forGlyphRange: visible, actualGlyphRange: nil)
      let painted = NSIntersectionRange(line, characters)
      guard painted.length > 0 else { return }
      let glyphs = manager.glyphRange(forCharacterRange: painted, actualCharacterRange: nil)
      guard glyphs.length > 0 else { return }
      let first = manager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
      let last = manager.lineFragmentRect(forGlyphAt: NSMaxRange(glyphs) - 1, effectiveRange: nil)
      rectangle = first.union(last)
    }
    rectangle.origin.x = bounds.minX
    rectangle.origin.y += textContainerOrigin.y
    rectangle.size.width = bounds.width
    EditorPalette.text.withAlphaComponent(0.06).setFill()
    rectangle.intersection(dirtyRect).fill()
  }

  override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
    var caret = rect
    caret.size.width = 2
    super.drawInsertionPoint(in: caret, color: color, turnedOn: flag)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshPalette()
  }

  func refreshPalette() {
    for controls in buttons.values {
      for control in controls { styleFoldButton(control) }
    }
    invalidateActiveLine()
  }

  override func layout() {
    super.layout()
    guard let manager = layoutManager else { return }

    let openBlock = hoveredLine.flatMap { line -> FoldBlock? in
      guard let block = foldDocument.blocks[line],
        !visibleFolds.contains(where: { NSLocationInRange(block.range.location, $0.range) })
      else { return nil }
      return block
    }
    let closedLines = Set(visibleFolds.map { $0.position.line })
    let rendered = visibleFolds + (openBlock.map { [$0] } ?? [])
    let lines = Set(rendered.map { $0.position.line })
    for line in Array(buttons.keys) where !lines.contains(line) { removeControls(at: line) }

    for block in rendered {
      let line = block.position.line
      let closed = closedLines.contains(line)
      if buttons[line]?.count != (closed ? 2 : 1) {
        removeControls(at: line)
        addControls(at: line, closed: closed)
      }
      guard let controls = buttons[line], manager.numberOfGlyphs > 0 else { continue }
      let end = manager.glyphIndexForCharacter(at: block.range.location - 1)
      let first = manager.glyphIndexForCharacter(at: max(0, block.range.location - block.position.column))
      let used = manager.lineFragmentUsedRect(forGlyphAt: end, effectiveRange: nil)
      let heading = manager.lineFragmentRect(forGlyphAt: first, effectiveRange: nil)
      controls[0].frame = NSRect(x: 1, y: heading.midY + textContainerOrigin.y - 8, width: 17, height: 16)
      if closed {
        controls[1].frame = NSRect(x: min(bounds.width - 20, used.maxX + textContainerOrigin.x),
          y: used.midY + textContainerOrigin.y - 8, width: 19, height: 16)
      }
    }
  }

  private var foldDocument: FoldDocument {
    if let document { return document }
    let current = FoldDocument(string)
    document = current
    return current
  }

  private func toggleFold(at line: Int) {
    reconcileFolds()
    guard let block = foldDocument.blocks[line] else { return }
    if folded.contains(block) {
      changeFolds(to: folded.filter { $0 != block })
    } else {
      changeFolds(to: (folded + [block]).sorted { $0.position.line < $1.position.line })
      moveCaretOutsideFold()
    }
  }

  private func moveCaretOutsideFold() {
    let selection = selectedRange()
    if selection.length == 0,
      let block = visibleFolds.first(where: { selection.location > $0.range.location && NSLocationInRange(selection.location, $0.range) })
    {
      setSelectedRange(NSRange(location: block.range.location, length: 0))
    }
  }

  private func changeFolds(to blocks: [FoldBlock], notify: Bool = true) {
    guard folded != blocks else { return }
    let previous = visibleFolds
    folded = blocks
    visibleFolds = FoldDocument.outermost(blocks)
    let changedRanges = Set(previous.map(\.range)).symmetricDifference(visibleFolds.map(\.range))
    invalidateLayout(for: (previous + visibleFolds).filter { changedRanges.contains($0.range) })
    needsLayout = true
    if notify { foldsDidChange?() }
  }

  private func reconcileFolds() {
    guard foldsNeedReconciliation else { return }
    foldsNeedReconciliation = false
    let doc = foldDocument
    let current = folded.compactMap { old -> FoldBlock? in
      guard let block = doc.blocks[doc.line(at: old.range.location)],
        block.range.location == old.range.location else { return nil }
      return block
    }
    changeFolds(to: current, notify: false)
  }

  private func firstFold(endingAfter character: Int) -> Int {
    var lower = 0
    var upper = visibleFolds.count
    while lower < upper {
      let middle = lower + (upper - lower) / 2
      if NSMaxRange(visibleFolds[middle].range) <= character {
        lower = middle + 1
      } else {
        upper = middle
      }
    }
    return lower
  }

  private func invalidateLayout(for blocks: [FoldBlock]) {
    guard let manager = layoutManager else { return }
    let length = textStorage?.length ?? 0
    for block in blocks {
      let range = NSIntersectionRange(NSRange(location: 0, length: length), block.range)
      guard range.length > 0 else { continue }
      manager.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
      manager.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
    }
  }

  private func removeControls(at line: Int) {
    buttons.removeValue(forKey: line)?.forEach { $0.removeFromSuperview() }
  }

  private func addControls(at line: Int, closed: Bool) {
    let marker = makeFoldButton(title: closed ? "▸" : "▾", line: line, closed: closed)
    let controls = closed ? [marker, makeFoldButton(title: "…", line: line, closed: true)] : [marker]
    if closed {
      let widget = controls[1]
      widget.wantsLayer = true
      widget.layer?.cornerRadius = 4
    }
    controls.forEach {
      addSubview($0)
      styleFoldButton($0)
    }
    buttons[line] = controls
  }

  private func styleFoldButton(_ button: NSButton) {
    let marker = EditorPalette.increaseContrast ? EditorPalette.strongText : EditorPalette.marker
    button.attributedTitle = NSAttributedString(string: button.title, attributes: [.foregroundColor: marker])
    if button.title == "…" {
      effectiveAppearance.performAsCurrentDrawingAppearance {
        button.layer?.backgroundColor = EditorPalette.text.withAlphaComponent(0.06).cgColor
      }
    }
  }

  private func makeFoldButton(title: String, line: Int, closed: Bool) -> NSButton {
    let button = NSButton(title: title, target: self, action: #selector(pressFoldButton(_:)))
    button.tag = line
    button.isBordered = false
    button.refusesFirstResponder = true
    button.setAccessibilityLabel(closed ? String(localized: "Unfold block") : String(localized: "Fold block"))
    return button
  }

  @objc private func pressFoldButton(_ sender: NSButton) {
    if let block = folded.first(where: { $0.position.line == sender.tag }) {
      let line = foldDocument.line(at: block.range.location)
      toggleFold(at: line)
      return
    }
    toggleFold(at: sender.tag)
  }
}
