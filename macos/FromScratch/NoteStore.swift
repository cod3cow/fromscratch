import Darwin
import Foundation

final class NoteStore {
  enum ReadError: LocalizedError {
    case invalidUTF8

    var errorDescription: String? { String(localized: "content.txt is not valid UTF-8.") }
  }

  enum LockError: Error {
    case inUse(owner: pid_t?)
  }

  private let content: URL
  private let directory: URL
  private let lockDescriptor: Int32

  init(directory: URL) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    self.directory = directory
    content = directory.appendingPathComponent("content.txt")

    let lock = directory.appendingPathComponent(".lock")
    let descriptor = open(lock.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard descriptor >= 0 else { throw Self.posixError }
    guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
      let code = errno
      var owner: pid_t = 0
      let count = pread(descriptor, &owner, MemoryLayout<pid_t>.size, 0)
      _ = close(descriptor)
      if code == EWOULDBLOCK {
        throw LockError.inUse(owner: count == MemoryLayout<pid_t>.size && owner > 0 ? owner : nil)
      }
      throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }
    lockDescriptor = descriptor
    // The lock enforces exclusivity. The PID lets a second launch activate this specific window.
    var owner = getpid()
    _ = pwrite(descriptor, &owner, MemoryLayout<pid_t>.size, 0)
  }

  deinit {
    _ = close(lockDescriptor)
  }

  func load() throws -> String? {
    let bytes: Data
    do {
      bytes = try Data(contentsOf: content)
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
      return nil
    }
    let text = String(decoding: bytes, as: UTF8.self)
    guard text.utf8.elementsEqual(bytes) else { throw ReadError.invalidUTF8 }
    return text
  }

  func save(_ text: String) throws {
    try write(Data(text.utf8), to: content)
  }

  func loadFolds() -> [FoldPosition] {
    guard let saved = readSetting("folds", as: SavedFolds.self) else { return [] }
    return saved.folds.compactMap {
      guard $0.count == 2, $0[0] >= 0, $0[1] >= 0 else { return nil }
      return FoldPosition(line: $0[0], column: $0[1])
    }
  }

  func saveFolds(_ positions: [FoldPosition]) throws {
    try writeSetting("folds", SavedFolds(folds: positions.map { [$0.line, $0.column] }))
  }

  func loadFontScale() -> Double {
    FontScale.normalized(readSetting("fontSize", as: Double.self) ?? 1)
  }

  func loadTheme() -> Theme {
    if let theme = readSetting("theme", as: Theme.self) { return theme }
    let path = directory.appendingPathComponent("theme").path
    return !FileManager.default.fileExists(atPath: path) && readSetting("lightTheme", as: Bool.self) == true
      ? .light : .system
  }

  func loadWindowState() -> WindowState? {
    guard let state = readSetting("windowstate", as: WindowState.self) else { return nil }
    guard state.valid else {
      fputs("Could not read windowstate: expected a positive window size.\n", stderr)
      return nil
    }
    return state
  }

  func saveFontScale(_ value: Double) throws { try writeSetting("fontSize", value) }

  func saveAppearance(_ theme: Theme, light: Bool) throws {
    try writeSetting("theme", theme)
    try writeSetting("lightTheme", light)
  }

  func saveWindowState(_ state: WindowState) throws { try writeSetting("windowstate", state) }

  func loadHiddenUpdateVersion() -> String? {
    readSetting("hideUpdateMessage", as: HiddenUpdate.self)?.version
  }

  func saveHiddenUpdateVersion(_ version: String) throws {
    try writeSetting("hideUpdateMessage", HiddenUpdate(version: version))
  }

  private func readSetting<T: Decodable>(_ name: String, as type: T.Type) -> T? {
    do {
      let file = directory.appendingPathComponent(name)
      return try JSONDecoder().decode(type, from: Data(contentsOf: file))
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
      return nil
    } catch {
      fputs("Could not read \(name): \(error.localizedDescription)\n", stderr)
      return nil
    }
  }

  private func writeSetting<T: Encodable>(_ name: String, _ value: T) throws {
    try write(JSONEncoder().encode(value), to: directory.appendingPathComponent(name))
  }

  private struct SavedFolds: Codable {
    let folds: [[Int]]
  }

  private struct HiddenUpdate: Codable {
    let version: String
  }

  private func write(_ bytes: Data, to url: URL) throws {
    let temporary = url.appendingPathExtension("tmp")
    if unlink(temporary.path) != 0 && errno != ENOENT { throw Self.posixError }
    let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
    guard descriptor >= 0 else { throw Self.posixError }

    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    defer { _ = unlink(temporary.path) }
    try handle.write(contentsOf: bytes)
    try handle.synchronize()
    try handle.close()
    guard rename(temporary.path, url.path) == 0 else { throw Self.posixError }
  }

  private static var posixError: POSIXError {
    POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
  }
}
