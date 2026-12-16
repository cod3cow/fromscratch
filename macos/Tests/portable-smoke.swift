import AppKit
import CoreGraphics
import Foundation

enum SmokeError: Error {
  case usage, windowDidNotOpen, appDidNotQuit, noteWasWritten
}

func waitFor(_ check: () -> Bool) -> Bool {
  let deadline = Date().addingTimeInterval(8)
  while Date() < deadline {
    if check() { return true }
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
  }
  return false
}

func smokeTest(executable: String) throws {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent("fromscratch-smoke-\(UUID())")
  let app = Process()
  app.executableURL = URL(fileURLWithPath: executable)
  app.arguments = ["--portable", directory.path]
  try app.run()
  defer {
    if app.isRunning {
      app.terminate()
      app.waitUntilExit()
    }
    try? FileManager.default.removeItem(at: directory)
  }

  guard waitFor({
    let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
    return windows.contains {
      $0[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier
        && $0[kCGWindowLayer as String] as? Int == 0
    }
  }) else { throw SmokeError.windowDidNotOpen }

  guard NSRunningApplication(processIdentifier: app.processIdentifier)?.terminate() == true,
        waitFor({ !app.isRunning }), app.terminationStatus == 0
  else { throw SmokeError.appDidNotQuit }
  guard !FileManager.default.fileExists(atPath: directory.appendingPathComponent("content.txt").path)
  else { throw SmokeError.noteWasWritten }
}

guard CommandLine.arguments.count == 2 else { throw SmokeError.usage }
try smokeTest(executable: CommandLine.arguments[1])
print("macOS portable editor smoke test passed.")
