import Darwin
import Foundation

final class NoteStore {
  enum ReadError: LocalizedError {
    case invalidUTF8

    var errorDescription: String? { "content.txt is not valid UTF-8." }
  }

  enum LockError: Error {
    case inUse(owner: pid_t?)
  }

  private let content: URL
  private let temporaryContent: URL
  private let lockDescriptor: Int32

  init(directory: URL) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    content = directory.appendingPathComponent("content.txt")
    temporaryContent = directory.appendingPathComponent("content.txt.tmp")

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
    if unlink(temporaryContent.path) != 0 && errno != ENOENT { throw Self.posixError }
    let descriptor = open(temporaryContent.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
    guard descriptor >= 0 else { throw Self.posixError }

    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    defer { _ = unlink(temporaryContent.path) }
    try handle.write(contentsOf: Data(text.utf8))
    try handle.synchronize()
    try handle.close()
    guard rename(temporaryContent.path, content.path) == 0 else { throw Self.posixError }
  }

  private static var posixError: POSIXError {
    POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
  }
}
