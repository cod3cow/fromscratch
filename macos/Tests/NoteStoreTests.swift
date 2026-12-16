import Foundation
import XCTest

final class NoteStoreTests: XCTestCase {
  func testLegacyNoteCanBeEditedAndReopened() throws {
    for name in ["v1.4.3-light", "v1.6.0-dark"] {
      try checkRoundTrip(fixtureName: name)
    }
  }

  private func checkRoundTrip(fixtureName: String) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let fixture = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
      .appendingPathComponent("data/\(fixtureName)")
    for name in ["content.txt", "lightTheme"] {
      try FileManager.default.copyItem(
        at: fixture.appendingPathComponent(name), to: directory.appendingPathComponent(name))
    }
    let original = try String(contentsOf: fixture.appendingPathComponent("content.txt"), encoding: .utf8)
    let edited = original + "\n\t[✓] Grüße 👩‍💻"
    do {
      let store = try NoteStore(directory: directory)
      XCTAssertEqual(try store.load(), original)
      try store.save(edited)
    }
    XCTAssertEqual(try NoteStore(directory: directory).load(), edited)
    XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent("content.txt")), Data(edited.utf8))
    XCTAssertEqual(
      try Data(contentsOf: directory.appendingPathComponent("lightTheme")),
      try Data(contentsOf: fixture.appendingPathComponent("lightTheme")))
  }

  func testMissingAndEmptyNoteAreDistinct() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try NoteStore(directory: directory)
    XCTAssertNil(try store.load())
    try store.save("")
    XCTAssertEqual(try store.load(), "")
  }

  func testFailedSaveCanBeRetried() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try NoteStore(directory: directory)
    try store.save("original")

    let temporary = directory.appendingPathComponent("content.txt.tmp")
    try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: false)
    XCTAssertThrowsError(try store.save("changed"))
    XCTAssertEqual(try store.load(), "original")
    try FileManager.default.removeItem(at: temporary)

    try store.save("changed")
    XCTAssertEqual(try store.load(), "changed")
  }
}
