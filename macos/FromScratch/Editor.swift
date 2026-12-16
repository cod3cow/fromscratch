import AppKit

final class Editor: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextViewDelegate {
  let window: NSWindow
  private let textView = FoldingTextView()
  private let warning = NSTextField(wrappingLabelWithString: "")
  private var autosave: Autosave!
  private var quitting = false

  init(store: NoteStore, initialNote: String) {
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 550, height: 450),
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered, defer: false)
    super.init()

    window.title = "FromScratch"
    window.isReleasedWhenClosed = false
    window.contentMinSize = NSSize(width: 300, height: 200)
    window.center()
    window.delegate = self

    let scrollView = NSScrollView()
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true

    textView.isRichText = false
    textView.usesFindBar = true
    textView.importsGraphics = false
    textView.allowsUndo = true
    textView.isAutomaticQuoteSubstitutionEnabled = false
    textView.isAutomaticDashSubstitutionEnabled = false
    textView.isAutomaticTextReplacementEnabled = false
    textView.isAutomaticSpellingCorrectionEnabled = false
    textView.isContinuousSpellCheckingEnabled = false
    textView.isAutomaticLinkDetectionEnabled = false
    textView.textContainerInset = NSSize(width: 20, height: 20)
    textView.textContainer?.lineFragmentPadding = 0
    textView.textContainer?.widthTracksTextView = true
    textView.isHorizontallyResizable = false
    textView.isVerticallyResizable = true
    textView.autoresizingMask = [.width]
    textView.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
    let tabs = NSMutableParagraphStyle()
    tabs.tabStops = []
    tabs.defaultTabInterval = 4 * (textView.font?.maximumAdvancement.width ?? 8)
    textView.defaultParagraphStyle = tabs
    textView.string = initialNote
    textView.restoreFolds(store.loadFolds())
    textView.delegate = self
    scrollView.documentView = textView

    let content = NSStackView(views: [warning, scrollView])
    content.orientation = .vertical
    content.alignment = .leading
    content.spacing = 0
    NSLayoutConstraint.activate([
      scrollView.widthAnchor.constraint(equalTo: content.widthAnchor),
      warning.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -40)
    ])
    warning.isHidden = true
    window.contentView = content
    window.initialFirstResponder = textView

    autosave = Autosave(store: store, readNote: { [weak self] in
      self?.textView.string ?? ""
    }, readFolds: { [weak self] in
      self?.textView.foldPositions ?? []
    }, showError: { [weak self] in
      self?.showSaveError($0)
    })
    textView.foldsDidChange = { [weak self] in self?.autosave.foldsChanged() }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    installMenu()
    window.makeKeyAndOrderFront(nil)
    if #available(macOS 14, *) {
      NSApp.activate()
    } else {
      NSApp.activate(ignoringOtherApps: true)
    }
  }

  func textDidChange(_ notification: Notification) {
    autosave.noteChanged()
  }

  func applicationDidResignActive(_ notification: Notification) {
    if !quitting { autosave.flush() }
  }

  func applicationDidHide(_ notification: Notification) {
    if !quitting { autosave.flush() }
  }

  func windowDidMiniaturize(_ notification: Notification) {
    if !quitting { autosave.flush() }
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    NSApp.terminate(nil)
    return false
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if quitting { return .terminateLater }
    guard autosave.hasUnsavedChanges else { return .terminateNow }
    quitting = true
    textView.isEditable = false
    autosave.flush { [weak self] success in
      if !success {
        self?.quitting = false
        self?.textView.isEditable = true
      }
      sender.reply(toApplicationShouldTerminate: success)
    }
    return .terminateLater
  }

  private func showSaveError(_ error: Error?) {
    let firstWarning = warning.isHidden
    warning.isHidden = error == nil
    if let error {
      fputs("Could not save changes: \(error.localizedDescription)\n", stderr)
      warning.stringValue = "Could not save your changes. FromScratch will retry after the next edit."
      if firstWarning && NSWorkspace.shared.isVoiceOverEnabled {
        NSAccessibility.post(
          element: warning, notification: .announcementRequested,
          userInfo: [.announcement: warning.stringValue, .priority: NSAccessibilityPriorityLevel.high.rawValue])
      }
    }
  }

  @objc private func promptForLine(_ sender: Any?) {
    guard window.attachedSheet == nil else { return }
    let position = textView.cursorPosition
    let input = NSTextField(string: "\(position.line + 1):\(position.column)")
    input.frame.size.width = 220
    input.setAccessibilityLabel("Line")
    let alert = NSAlert()
    alert.messageText = "Go to Line"
    alert.informativeText = "Enter a line, line:column, relative offset or percentage."
    alert.addButton(withTitle: "Go")
    alert.addButton(withTitle: "Cancel")
    alert.accessoryView = input
    alert.window.initialFirstResponder = input
    alert.beginSheetModal(for: window) { [weak self] response in
      guard let self else { return }
      if response == .alertFirstButtonReturn { textView.jump(to: input.stringValue) }
      window.makeFirstResponder(textView)
    }
    input.selectText(nil)
  }

  private func installMenu() {
    let menu = NSMenu()
    let appItem = NSMenuItem()
    let appMenu = NSMenu(title: "FromScratch")
    appMenu.addItem(withTitle: "Hide FromScratch", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    appMenu.addItem(withTitle: "Quit FromScratch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu
    menu.addItem(appItem)

    let fileItem = NSMenuItem()
    let fileMenu = NSMenu(title: "File")
    fileMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    fileItem.submenu = fileMenu
    menu.addItem(fileItem)

    let editItem = NSMenuItem()
    let editMenu = NSMenu(title: "Edit")
    editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
    let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
    redo.keyEquivalentModifierMask = [.command, .shift]
    editMenu.addItem(.separator())
    editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    let findItem = NSMenuItem(title: "Find", action: nil, keyEquivalent: "")
    let findMenu = NSMenu(title: "Find")
    for (title, key, modifiers, action) in [
      ("Find…", "f", NSEvent.ModifierFlags.command, NSTextFinder.Action.showFindInterface),
      ("Find Next", "g", .command, .nextMatch),
      ("Find Previous", "g", [.command, .shift], .previousMatch),
      ("Find and Replace…", "f", [.command, .option], .showReplaceInterface)
    ] {
      let item = findMenu.addItem(withTitle: title, action: #selector(NSTextView.performTextFinderAction(_:)),
        keyEquivalent: key)
      item.keyEquivalentModifierMask = modifiers
      item.tag = action.rawValue
    }
    findItem.submenu = findMenu
    editMenu.addItem(findItem)
    let jump = editMenu.addItem(withTitle: "Go to Line…", action: #selector(promptForLine(_:)), keyEquivalent: "g")
    jump.keyEquivalentModifierMask = .control
    jump.target = self
    editMenu.addItem(.separator())
    editMenu.addItem(withTitle: "Toggle Checkbox", action: #selector(FoldingTextView.toggleCheckbox(_:)),
      keyEquivalent: "l")
    editMenu.addItem(withTitle: "Delete Lines", action: #selector(FoldingTextView.deleteCurrentLines(_:)),
      keyEquivalent: "d")
    editItem.submenu = editMenu
    menu.addItem(editItem)

    let viewItem = NSMenuItem()
    let viewMenu = NSMenu(title: "View")
    viewMenu.addItem(withTitle: "Fold All", action: #selector(FoldingTextView.foldAll(_:)),
      keyEquivalent: "").target = textView
    viewMenu.addItem(withTitle: "Unfold All", action: #selector(FoldingTextView.unfoldAll(_:)),
      keyEquivalent: "").target = textView
    viewItem.submenu = viewMenu
    menu.addItem(viewItem)
    NSApp.mainMenu = menu
  }
}
