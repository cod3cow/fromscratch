import AppKit
import XCTest

final class EditorTests: XCTestCase {
  @MainActor
  func testCommandArrowOnlyMovesLinesWhenTheNoteHasFocus() throws {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 200),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let view = FoldingTextView(frame: NSRect(x: 0, y: 25, width: 320, height: 175))
    view.string = "first\nsecond"
    view.restoreFolds([])
    view.jump(to: "2:0")
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 25))
    window.contentView?.addSubview(view)
    window.contentView?.addSubview(field)
    let arrow = String(UnicodeScalar(NSUpArrowFunctionKey)!)
    let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
      timestamp: 0, windowNumber: window.windowNumber, context: nil,
      characters: arrow, charactersIgnoringModifiers: arrow, isARepeat: false, keyCode: 126))
    XCTAssertTrue(window.makeFirstResponder(field))
    _ = window.performKeyEquivalent(with: event)
    XCTAssertEqual(view.string, "first\nsecond")
    XCTAssertTrue(window.makeFirstResponder(view))
    XCTAssertTrue(window.performKeyEquivalent(with: event))
    XCTAssertEqual(view.string, "second\nfirst")
  }

  @MainActor
  func testEditorShortcutsPreserveSelectionsAndUndoAsOneStep() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    _ = NSApplication.shared
    let original = "📌 Top\r\n\tchild\r\nlast"
    let store = try NoteStore(directory: directory)
    try store.saveFolds([FoldPosition(line: 0, column: 6)])
    let editor = Editor(store: store, initialNote: original)
    let view = try XCTUnwrap(editor.window.initialFirstResponder as? FoldingTextView)
    let undo = try XCTUnwrap(view.undoManager)
    view.setSelectedRange(NSRange(location: 0, length: (original as NSString).length))
    view.toggleCheckbox(nil)
    XCTAssertEqual(view.string, "[ ] 📌 Top\r\n\t[ ] child\r\n[ ] last")
    XCTAssertEqual(view.foldPositions, [])
    undo.undo()
    XCTAssertEqual(view.string, original)

    view.jump(to: "2:2")
    view.moveLinesUp(nil)
    XCTAssertEqual(view.string, "\tchild\r\n📌 Top\r\nlast")
    XCTAssertEqual(view.cursorPosition, FoldPosition(line: 0, column: 2))
    view.moveLinesDown(nil)
    XCTAssertEqual(view.string, original)
    XCTAssertEqual(view.cursorPosition, FoldPosition(line: 1, column: 2))
    view.deleteCurrentLines(nil)
    XCTAssertEqual(view.string, "📌 Top\r\nlast")
    undo.undo()
    XCTAssertEqual(view.string, original)
  }

  @MainActor
  func testEditorEnterAndTabUseLeadingWhitespace() {
    _ = NSApplication.shared
    let view = FoldingTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 200))
    view.string = "heading\r\n  \tchild\r\nlast"
    view.restoreFolds([])
    view.jump(to: "2:8")
    view.insertNewline(nil)
    XCTAssertEqual(view.string, "heading\r\n  \tchild\r\n  \t\r\nlast")
    view.insertBacktab(nil)
    XCTAssertEqual(view.string, "heading\r\n  \tchild\r\n\r\nlast")
    view.insertTab(nil)
    XCTAssertEqual(view.string, "heading\r\n  \tchild\r\n\t\r\nlast")
  }

  @MainActor
  func testLineEditsDoNotFuseMixedLineEndingsAcrossEmptyLines() {
    _ = NSApplication.shared
    let view = FoldingTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 200))
    view.string = "top\rfoo\n"
    view.restoreFolds([])
    view.jump(to: "2:0")
    view.moveLinesDown(nil)
    XCTAssertEqual(view.string, "top\r\r\nfoo")
    XCTAssertEqual(view.cursorPosition, FoldPosition(line: 2, column: 0))
    view.string = "top\rfoo\n\nlast"
    view.jump(to: "2:0")
    view.deleteCurrentLines(nil)
    XCTAssertEqual(view.string, "top\r\r\nlast")
    XCTAssertEqual(view.cursorPosition, FoldPosition(line: 1, column: 0))
  }

  @MainActor
  func testJumpRevealsFoldAndClampsUTF16Column() {
    _ = NSApplication.shared
    let view = FoldingTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 200))
    view.string = "Root\r\n\t📌 child\r\nEnd\r\n"
    view.restoreFolds([FoldPosition(line: 0, column: 4)])
    view.jump(to: "2:2")
    XCTAssertEqual(view.cursorPosition, FoldPosition(line: 1, column: 1))
    XCTAssertTrue(view.foldPositions.isEmpty)
    view.jump(to: "100%")
    XCTAssertEqual(view.cursorPosition, FoldPosition(line: 3, column: 0))
  }

  @MainActor
  func testNestedFoldsLoadCopyAndRevealWithoutChangingContent() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try NoteStore(directory: directory)
    let note = "📌 Root\n\tChild\n\t\tHidden match\nEnd"
    try store.save(note)
    try store.saveFolds([FoldPosition(line: 1, column: 6), FoldPosition(line: 0, column: 7)])

    _ = NSApplication.shared
    let editor = Editor(store: store, initialNote: note)
    let view = try XCTUnwrap(editor.window.initialFirstResponder as? FoldingTextView)
    view.setFrameSize(NSSize(width: 550, height: 450))
    let layout = try XCTUnwrap(view.layoutManager)
    let container = try XCTUnwrap(view.textContainer)
    let text = note as NSString
    func lineY(_ word: String) -> CGFloat {
      layout.ensureLayout(for: container)
      let glyph = layout.glyphIndexForCharacter(at: text.range(of: word).location)
      return layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
    }
    XCTAssertEqual(view.foldPositions.map(\.line), [1, 0])
    let foldedY = lineY("End")

    let clipboard = NSPasteboard.withUniqueName()
    defer { clipboard.releaseGlobally() }
    view.setSelectedRange(NSRange(location: 0, length: text.length))
    let types = view.writablePasteboardTypes
    XCTAssertTrue(view.writeSelection(to: clipboard, types: types))
    XCTAssertTrue(types.contains { clipboard.string(forType: $0) == note })

    view.layout()
    let foldWidget = try XCTUnwrap(view.subviews.compactMap { $0 as? NSButton }.first { $0.title == "…" })
    XCTAssertGreaterThan(foldWidget.frame.width, 0)
    foldWidget.performClick(nil)
    XCTAssertEqual(view.foldPositions.map(\.line), [1])
    let match = text.range(of: "Hidden match")
    view.setSelectedRange(match)
    view.scrollRangeToVisible(match)
    XCTAssertEqual(view.foldPositions, [])
    XCTAssertGreaterThan(lineY("End"), foldedY)
    XCTAssertEqual(view.string, note)
    let deadline = ContinuousClock.now + .seconds(5)
    while !store.loadFolds().isEmpty && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(20))
    }
    XCTAssertEqual(store.loadFolds(), [])
    XCTAssertEqual(try store.load(), note)
  }

  @MainActor
  func testEditingMovesUntouchedFoldAndUnfoldsTouchedBlock() throws {
    _ = NSApplication.shared
    let view = FoldingTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 200))
    view.string = "Before\nHeading\n\tchild\nEnd"
    view.restoreFolds([FoldPosition(line: 1, column: 7)])
    view.insertText("New\n", replacementRange: NSRange(location: 0, length: 0))
    XCTAssertEqual(view.foldPositions, [FoldPosition(line: 2, column: 7)])
    let child = (view.string as NSString).range(of: "child")
    view.insertText("edited", replacementRange: child)
    XCTAssertEqual(view.foldPositions, [])
  }

  @MainActor
  func testEditingTheNativeTextViewAutosavesAndReopens() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("content.txt")
    let fixture = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
      .appendingPathComponent("data/v1.4.3-light/content.txt")
    let original = try String(contentsOf: fixture, encoding: .utf8)
    let addedText = "\n\t[✓] Grüße"
    let expected = Data((original + addedText).utf8)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: fixture, to: file)

    _ = NSApplication.shared
    do {
      let store = try NoteStore(directory: directory)
      let editor = Editor(store: store, initialNote: try XCTUnwrap(store.load()))
      let textView = try XCTUnwrap(editor.window.initialFirstResponder as? NSTextView)
      XCTAssertEqual(textView.string, original)

      textView.insertText(addedText, replacementRange: NSRange(location: original.utf16.count, length: 0))
      let deadline = ContinuousClock.now + .seconds(5)
      while (try? Data(contentsOf: file)) != expected && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(20))
      }
      XCTAssertEqual(try Data(contentsOf: file), expected)
      withExtendedLifetime(editor) {}
    }

    let store = try NoteStore(directory: directory)
    let editor = Editor(store: store, initialNote: try XCTUnwrap(store.load()))
    let textView = try XCTUnwrap(editor.window.initialFirstResponder as? NSTextView)
    XCTAssertEqual(textView.string, original + addedText)
  }
}
