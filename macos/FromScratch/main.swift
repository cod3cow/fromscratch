import AppKit

let help = String(localized: """
Usage: fromscratch [OPTION]
  --portable [DIRECTORY]  Save in DIRECTORY (default: ./userdata).
  -h, --help              Show this help.
  --version               Show the version.
""")

func dataDirectory(for arguments: [String]) throws -> URL? {
  if arguments.contains("-h") || arguments.contains("--help") {
    print(help)
    return nil
  }
  if arguments.contains("--version") {
    print("FromScratch \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
    return nil
  }
  if let option = arguments.first {
    if option == "--portable", arguments.count <= 2 {
      let path = arguments.dropFirst().first ?? ""
      return URL(fileURLWithPath: path.isEmpty ? "userdata" : path, isDirectory: true)
    }
    if option.hasPrefix("--portable="), arguments.count == 1 {
      let path = String(option.dropFirst("--portable=".count))
      return URL(fileURLWithPath: path.isEmpty ? "userdata" : path, isDirectory: true)
    }
    throw LaunchError.invalidArguments
  }

  let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".fromscratch", isDirectory: true)
  #if DEBUG
  return folder.appendingPathComponent("dev", isDirectory: true)
  #else
  return folder
  #endif
}

enum LaunchError: LocalizedError {
  case invalidArguments
  case missingWelcomeText

  var errorDescription: String? {
    switch self {
    case .invalidArguments: String(localized: "Invalid arguments. See --help.")
    case .missingWelcomeText: String(localized: "The welcome text is missing from the application bundle.")
    }
  }
}

func run() throws {
  let arguments = Array(CommandLine.arguments.dropFirst())
  guard let directory = try dataDirectory(for: arguments) else { return }
  let store: NoteStore
  do {
    store = try NoteStore(directory: directory)
  } catch NoteStore.LockError.inUse(let owner) {
    if arguments.isEmpty, let owner,
      let running = NSRunningApplication(processIdentifier: owner),
      running.bundleIdentifier == Bundle.main.bundleIdentifier
    {
      running.activate()
    }
    let message = String(localized: "FromScratch is already running for \(directory.path).")
    fputs(message + "\n", stderr)
    return
  }

  let initialNote: String
  if let savedNote = try store.load() {
    initialNote = savedNote
  } else {
    guard let welcomeURL = Bundle.main.url(forResource: "welcome", withExtension: "txt") else {
      throw LaunchError.missingWelcomeText
    }
    initialNote = try String(contentsOf: welcomeURL, encoding: .utf8)
  }

  let application = NSApplication.shared
  let editor = Editor(store: store, initialNote: initialNote)
  application.setActivationPolicy(.regular)
  application.delegate = editor
  application.run()
  withExtendedLifetime(editor) {}
}

do {
  try run()
} catch {
  let message = String(localized: "Could not open FromScratch. \(error.localizedDescription)")
  fputs("\(message)\n", stderr)
  if (error as? LaunchError) != .invalidArguments {
    let application = NSApplication.shared
    application.setActivationPolicy(.regular)
    if #available(macOS 14, *) {
      application.activate()
    } else {
      application.activate(ignoringOtherApps: true)
    }
    let alert = NSAlert()
    alert.messageText = String(localized: "Could not open FromScratch")
    alert.informativeText = error.localizedDescription
    alert.alertStyle = .critical
    alert.runModal()
  }
  exit(EXIT_FAILURE)
}
