import AppKit
import XCTest

final class EditorTests: XCTestCase {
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
