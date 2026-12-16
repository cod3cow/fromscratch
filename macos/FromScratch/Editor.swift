import AppKit
import CoreText

final class Editor: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextViewDelegate {
  let window: EditorWindow
  private let textView = FoldingTextView()
  private let scrollView = NSScrollView()
  private let saveToast = SaveToast(frame: .zero)
  private let warning = NSTextField(wrappingLabelWithString: "")
  private lazy var updateBanner = UpdateBanner(target: self, openAction: #selector(openUpdate(_:)),
    dismissAction: #selector(dismissUpdate(_:)))
  private let currentVersion: ReleaseVersion?
  private let fetchRelease: () async -> UpdateRelease?
  private var updateCheck: Task<Void, Never>?
  private var hiddenUpdateVersion: ReleaseVersion?
  private var offeredUpdate: UpdateRelease?
  private var autosave: Autosave!
  private var quitting = false
  private var theme: Theme = .system
  private var fontScale = 1.0
  private var appearanceObservation: NSKeyValueObservation?
  private var resolvingAppearance = false
  private var lastDark: Bool?
  private var themeItems: [Theme: NSMenuItem] = [:]
  private var windowState: WindowState!
  private var trackWindow = false
  private var inFullscreen = false

  private static let registeredFont: Bool = {
    guard let file = Bundle(for: Editor.self).url(forResource: "FiraCode-Retina", withExtension: "otf") else {
      return false
    }
    return CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
      || NSFont(name: "FiraCode-Retina", size: 16) != nil
  }()

  init(store: NoteStore, initialNote: String,
    version: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
    fetchRelease: @escaping () async -> UpdateRelease? = UpdateRelease.latest
  ) {
    currentVersion = version.flatMap(ReleaseVersion.init)
    hiddenUpdateVersion = store.loadHiddenUpdateVersion().flatMap(ReleaseVersion.init)
    self.fetchRelease = fetchRelease
    window = EditorWindow(
      contentRect: NSRect(x: 0, y: 0, width: 550, height: 450),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    super.init()

    window.title = "FromScratch"
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.titlebarSeparatorStyle = .none
    window.toolbar = NSToolbar(identifier: NSToolbar.Identifier("FromScratch"))
    window.toolbarStyle = .unified
    window.showsToolbarButton = false
    window.isMovableByWindowBackground = true
    window.collectionBehavior.insert(.fullScreenPrimary)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.isReleasedWhenClosed = false
    window.contentMinSize = NSSize(width: 300, height: 200)
    window.center()
    let savedWindow = store.loadWindowState()
    if let savedWindow { WindowPlacement.restore(savedWindow, on: window) }
    windowState = WindowState(bounds: WindowPlacement.bounds(of: window), isMaximized: savedWindow?.isMaximized ?? false)
    window.delegate = self

    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.drawsBackground = false
    scrollView.automaticallyAdjustsContentInsets = false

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
    textView.textContainerInset = NSSize(width: 20, height: 0)
    textView.drawsBackground = false
    textView.textColor = EditorPalette.text
    textView.textContainer?.lineFragmentPadding = 0
    textView.textContainer?.widthTracksTextView = true
    textView.isHorizontallyResizable = false
    textView.isVerticallyResizable = true
    textView.autoresizingMask = [.width]
    textView.string = initialNote
    applyFont(store.loadFontScale())
    textView.insertionPointColor = .controlAccentColor
    textView.restoreFolds(store.loadFolds())
    textView.delegate = self
    scrollView.documentView = textView

    let content = NSStackView(views: [warning, updateBanner, scrollView])
    content.orientation = .vertical
    content.alignment = .leading
    content.spacing = 0
    NSLayoutConstraint.activate([
      scrollView.widthAnchor.constraint(equalTo: content.widthAnchor),
      updateBanner.widthAnchor.constraint(equalTo: content.widthAnchor),
      warning.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -40)
    ])
    warning.isHidden = true
    let background = EditorBackground(frame: .zero)
    background.displayOptionsChanged = { [weak textView] in textView?.refreshPalette() }
    window.contentView = background
    content.translatesAutoresizingMaskIntoConstraints = false
    background.addSubview(content)
    let top = (window.contentLayoutGuide as? NSLayoutGuide)?.topAnchor ?? background.topAnchor
    NSLayoutConstraint.activate([
      content.topAnchor.constraint(equalTo: top),
      content.leadingAnchor.constraint(equalTo: background.leadingAnchor),
      content.trailingAnchor.constraint(equalTo: background.trailingAnchor),
      content.bottomAnchor.constraint(equalTo: background.bottomAnchor)
    ])
    updateEditorInsets()
    saveToast.attach(to: background)
    window.initialFirstResponder = textView
    window.canExitFullscreenOnEscape = { [weak self] in
      guard let self else { return false }
      return !scrollView.isFindBarVisible && !textView.hasMarkedText()
    }

    autosave = Autosave(store: store, readNote: { [weak self] in
      self?.textView.string ?? ""
    }, readFolds: { [weak self] in
      self?.textView.foldPositions ?? []
    }, showError: { [weak self] in
      self?.showSaveError($0)
    })
    textView.foldsDidChange = { [weak self] in self?.autosave.foldsChanged() }
    applyTheme(store.loadTheme(), save: false)
    appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
      self?.resolvedAppearanceDidChange()
    }
  }

  deinit { updateCheck?.cancel() }

  func applicationDidFinishLaunching(_ notification: Notification) {
    installMenu()
    window.makeKeyAndOrderFront(nil)
    updateEditorInsets()
    if windowState.isMaximized { window.zoom(nil) }
    trackWindow = true
    if #available(macOS 14, *) {
      NSApp.activate()
    } else {
      NSApp.activate(ignoringOtherApps: true)
    }
    checkForUpdates(manually: false)
  }

  func textDidChange(_ notification: Notification) {
    textView.invalidateActiveLine()
    autosave.noteChanged()
  }

  func textViewDidChangeSelection(_ notification: Notification) {
    textView.invalidateActiveLine()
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

  func windowDidMove(_ notification: Notification) { saveWindow() }
  func windowDidResize(_ notification: Notification) {
    updateEditorInsets()
    saveWindow()
  }
  func windowWillEnterFullScreen(_ notification: Notification) {
    saveWindow()
    inFullscreen = true
  }
  func windowDidExitFullScreen(_ notification: Notification) {
    inFullscreen = false
    saveWindow()
  }
  func windowDidFailToEnterFullScreen(_ window: NSWindow) { inFullscreen = false }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    NSApp.terminate(nil)
    return false
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if quitting { return .terminateLater }
    saveWindow(force: true)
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

  private func saveWindow(force: Bool = false) {
    guard trackWindow, !quitting || force else { return }
    var state = windowState!
    if !inFullscreen && !window.styleMask.contains(.fullScreen) && !window.isMiniaturized {
      state.isMaximized = window.isZoomed
      if !state.isMaximized { state.bounds = WindowPlacement.bounds(of: window) }
    }
    if state != windowState || force {
      windowState = state
      autosave.windowChanged(state)
    }
  }

  private var shownDark: Bool {
    NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
  }

  private func applyTheme(_ value: Theme, save: Bool = true) {
    theme = value
    resolvingAppearance = true
    switch value {
    case .system: NSApp.appearance = nil
    case .light: NSApp.appearance = NSAppearance(named: .aqua)
    case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
    }
    resolvingAppearance = false
    lastDark = shownDark
    for (option, item) in themeItems { item.state = option == theme ? .on : .off }
    if save { autosave.appearanceChanged(theme, light: !shownDark) }
  }

  private func resolvedAppearanceDidChange() {
    guard !resolvingAppearance, theme == .system, shownDark != lastDark else { return }
    lastDark = shownDark
    autosave.appearanceChanged(theme, light: !shownDark)
  }

  @objc private func toggleTheme(_ sender: Any?) {
    let shown = shownDark
    resolvingAppearance = true
    NSApp.appearance = nil
    let system = shownDark
    applyTheme(Theme.toggled(shownDark: shown, systemDark: system))
  }

  @objc private func chooseTheme(_ sender: NSMenuItem) {
    if let name = sender.representedObject as? String, let value = Theme(rawValue: name) { applyTheme(value) }
  }

  private func applyFont(_ scale: Double, save: Bool = false) {
    fontScale = FontScale.normalized(scale)
    let size = CGFloat(16 * fontScale)
    let font = (Self.registeredFont ? NSFont(name: "FiraCode-Retina", size: size) : nil)
      ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    let paragraph = NSMutableParagraphStyle()
    paragraph.tabStops = []
    paragraph.defaultTabInterval = 4 * (" " as NSString).size(withAttributes: [.font: font]).width
    paragraph.minimumLineHeight = size * 1.25
    textView.defaultParagraphStyle = paragraph
    textView.font = font
    if let storage = textView.textStorage {
      storage.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: storage.length))
    }
    textView.typingAttributes[.paragraphStyle] = paragraph
    updateEditorInsets()
    if save { autosave.fontChanged(fontScale) }
  }

  private func updateEditorInsets() {
    guard let content = window.contentView else { return }
    let chrome = max(0, content.bounds.height - window.contentLayoutRect.height)
    let top = max(0, 48 * fontScale - chrome)
    let bottom = 64 * fontScale
    if scrollView.contentInsets.top != top || scrollView.contentInsets.bottom != bottom {
      scrollView.contentInsets = NSEdgeInsets(top: top, left: 0, bottom: bottom, right: 0)
    }
  }

  @objc private func increaseFont(_ sender: Any?) { applyFont(fontScale + 0.1, save: true) }
  @objc private func decreaseFont(_ sender: Any?) { applyFont(fontScale - 0.1, save: true) }
  @objc private func resetFont(_ sender: Any?) { applyFont(1, save: true) }

  @objc private func showAbout(_ sender: Any?) {
    var options: [NSApplication.AboutPanelOptionKey: Any] = [
      .credits: NSAttributedString(string: String(localized: "Maintained by Alexander Schmidt\nOriginally created by Kilian Valkhof"))
    ]
    if let icon = Bundle.main.url(forResource: "icon", withExtension: "icns").flatMap(NSImage.init(contentsOf:)) {
      options[.applicationIcon] = icon
    }
    NSApp.orderFrontStandardAboutPanel(options: options)
  }

  @objc private func openWebsite(_ sender: Any?) { NSWorkspace.shared.open(UpdateRelease.website) }
  @objc private func openSupport(_ sender: Any?) { NSWorkspace.shared.open(UpdateRelease.support) }
  @objc private func checkForUpdates(_ sender: Any?) { checkForUpdates(manually: true) }

  private func checkForUpdates(manually: Bool) {
    guard let currentVersion, !quitting else { return }
    updateCheck?.cancel()
    updateCheck = Task { @MainActor [weak self, fetchRelease] in
      if !manually { try? await Task.sleep(for: .seconds(5)) }
      guard !Task.isCancelled, let latest = await fetchRelease(), !Task.isCancelled,
        let self, !quitting else { return }

      if latest.version > currentVersion, latest.version != hiddenUpdateVersion {
        let announce = offeredUpdate?.version != latest.version
        offeredUpdate = latest
        if announce { updateBanner.show(latest) }
      } else {
        offeredUpdate = nil
        updateBanner.isHidden = true
        if manually, window.attachedSheet == nil { showUpdateResult(latest, currentVersion: currentVersion) }
      }
    }
  }

  private func showUpdateResult(_ latest: UpdateRelease, currentVersion: ReleaseVersion) {
    let alert = NSAlert()
    if latest.version > currentVersion {
      alert.messageText = String(localized: "There's an update available!")
      alert.addButton(withTitle: String(localized: "Get version \(latest.version.description)"))
      alert.addButton(withTitle: String(localized: "Cancel"))
      alert.beginSheetModal(for: window) { response in
        if response == .alertFirstButtonReturn { NSWorkspace.shared.open(latest.page) }
      }
    } else {
      alert.messageText = String(localized: "FromScratch is up to date.")
      alert.informativeText = String(localized: "You are using version \(currentVersion.description).")
      alert.addButton(withTitle: "OK")
      alert.beginSheetModal(for: window)
    }
  }

  @objc private func openUpdate(_ sender: Any?) {
    if let offeredUpdate { NSWorkspace.shared.open(offeredUpdate.page) }
  }

  @objc private func dismissUpdate(_ sender: Any?) {
    guard let offeredUpdate else { return }
    updateBanner.isHidden = true
    self.offeredUpdate = nil
    hiddenUpdateVersion = offeredUpdate.version
    autosave.hideUpdate(offeredUpdate.version.description)
  }

  private func showSaveError(_ error: Error?) {
    let firstWarning = warning.isHidden
    warning.isHidden = error == nil
    if let error {
      fputs("Could not save changes: \(error.localizedDescription)\n", stderr)
      warning.stringValue = String(localized: "Could not save your changes. FromScratch will retry after the next edit.")
      if firstWarning && NSWorkspace.shared.isVoiceOverEnabled {
        NSAccessibility.post(
          element: warning, notification: .announcementRequested,
          userInfo: [.announcement: warning.stringValue, .priority: NSAccessibilityPriorityLevel.high.rawValue])
      }
    }
  }

  @objc private func confirmAutosave(_ sender: Any?) {
    guard !quitting else { return }
    autosave.flush { [weak self] success in
      guard let self, !quitting, success else { return }
      saveToast.show()
    }
  }

  @objc private func toggleKeyboardShortcuts(_ sender: Any?) {
    if let sheet = window.attachedSheet {
      if sheet is ShortcutSheet { window.endSheet(sheet) }
      return
    }
    let sheet = ShortcutSheet()
    sheet.dismiss = { [weak window, weak sheet] in
      guard let window, let sheet, window.attachedSheet === sheet else { return }
      window.endSheet(sheet)
    }
    window.beginSheet(sheet)
  }

  @objc private func promptForLine(_ sender: Any?) {
    guard window.attachedSheet == nil else { return }
    let position = textView.cursorPosition
    let input = NSTextField(string: "\(position.line + 1):\(position.column)")
    input.frame.size.width = 220
    input.setAccessibilityLabel(String(localized: "Line"))
    let alert = NSAlert()
    alert.messageText = String(localized: "Go to Line")
    alert.informativeText = String(localized: "Enter a line, line:column, relative offset or percentage.")
    alert.addButton(withTitle: "Go")
    alert.addButton(withTitle: String(localized: "Cancel"))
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
    appMenu.addItem(withTitle: String(localized: "About FromScratch"), action: #selector(showAbout(_:)), keyEquivalent: "").target = self
    appMenu.addItem(withTitle: String(localized: "Website"), action: #selector(openWebsite(_:)), keyEquivalent: "").target = self
    appMenu.addItem(withTitle: String(localized: "Support"), action: #selector(openSupport(_:)), keyEquivalent: "").target = self
    appMenu.addItem(withTitle: String(localized: "Check for Updates…"), action: #selector(checkForUpdates(_:)), keyEquivalent: "").target = self
    appMenu.addItem(.separator())
    appMenu.addItem(withTitle: String(localized: "Hide FromScratch"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    let hideOthers = appMenu.addItem(withTitle: String(localized: "Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)),
      keyEquivalent: "h")
    hideOthers.keyEquivalentModifierMask = [.command, .option]
    appMenu.addItem(withTitle: String(localized: "Show All"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
    appMenu.addItem(.separator())
    appMenu.addItem(withTitle: String(localized: "Quit FromScratch"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu
    menu.addItem(appItem)

    let fileItem = NSMenuItem()
    let fileMenu = NSMenu(title: String(localized: "File"))
    fileMenu.addItem(withTitle: String(localized: "Save"), action: #selector(confirmAutosave(_:)), keyEquivalent: "s").target = self
    fileMenu.addItem(withTitle: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    fileItem.submenu = fileMenu
    menu.addItem(fileItem)

    let editItem = NSMenuItem()
    let editMenu = NSMenu(title: String(localized: "Edit"))
    editMenu.addItem(withTitle: String(localized: "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
    let redo = editMenu.addItem(withTitle: String(localized: "Redo"), action: Selector(("redo:")), keyEquivalent: "z")
    redo.keyEquivalentModifierMask = [.command, .shift]
    editMenu.addItem(.separator())
    editMenu.addItem(withTitle: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    editMenu.addItem(withTitle: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    editMenu.addItem(withTitle: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    editMenu.addItem(withTitle: String(localized: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    let findItem = NSMenuItem(title: String(localized: "Find"), action: nil, keyEquivalent: "")
    let findMenu = NSMenu(title: String(localized: "Find"))
    for (title, key, modifiers, action) in [
      (String(localized: "Find…"), "f", NSEvent.ModifierFlags.command, NSTextFinder.Action.showFindInterface),
      (String(localized: "Find Next"), "g", .command, .nextMatch),
      (String(localized: "Find Previous"), "g", [.command, .shift], .previousMatch),
      (String(localized: "Find and Replace…"), "f", [.command, .option], .showReplaceInterface)
    ] {
      let item = findMenu.addItem(withTitle: title, action: #selector(NSTextView.performTextFinderAction(_:)),
        keyEquivalent: key)
      item.keyEquivalentModifierMask = modifiers
      item.tag = action.rawValue
    }
    findItem.submenu = findMenu
    editMenu.addItem(findItem)
    let jump = editMenu.addItem(withTitle: String(localized: "Go to Line…"), action: #selector(promptForLine(_:)), keyEquivalent: "g")
    jump.keyEquivalentModifierMask = .control
    jump.target = self
    editMenu.addItem(.separator())
    editMenu.addItem(withTitle: String(localized: "Toggle Checkbox"), action: #selector(FoldingTextView.toggleCheckbox(_:)),
      keyEquivalent: "l")
    editMenu.addItem(withTitle: String(localized: "Delete Lines"), action: #selector(FoldingTextView.deleteCurrentLines(_:)),
      keyEquivalent: "d")
    editItem.submenu = editMenu
    menu.addItem(editItem)

    let viewItem = NSMenuItem()
    let viewMenu = NSMenu(title: String(localized: "View"))
    viewMenu.addItem(withTitle: String(localized: "Toggle Light/Dark"), action: #selector(toggleTheme(_:)), keyEquivalent: "i").target = self
    let appearanceItem = NSMenuItem(title: String(localized: "Appearance"), action: nil, keyEquivalent: "")
    let appearanceMenu = NSMenu(title: String(localized: "Appearance"))
    for (option, title) in [
      (Theme.system, String(localized: "Follow System")),
      (.light, String(localized: "Light")),
      (.dark, String(localized: "Dark"))
    ] {
      let item = appearanceMenu.addItem(withTitle: title, action: #selector(chooseTheme(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = option.rawValue
      item.state = option == theme ? .on : .off
      themeItems[option] = item
    }
    appearanceItem.submenu = appearanceMenu
    viewMenu.addItem(appearanceItem)
    viewMenu.addItem(.separator())
    viewMenu.addItem(withTitle: String(localized: "Increase Font Size"), action: #selector(increaseFont(_:)), keyEquivalent: "=").target = self
    let plus = viewMenu.addItem(withTitle: String(localized: "Increase Font Size"), action: #selector(increaseFont(_:)), keyEquivalent: "+")
    plus.target = self
    plus.isHidden = true
    plus.allowsKeyEquivalentWhenHidden = true
    viewMenu.addItem(withTitle: String(localized: "Decrease Font Size"), action: #selector(decreaseFont(_:)), keyEquivalent: "-").target = self
    viewMenu.addItem(withTitle: String(localized: "Reset Font Size"), action: #selector(resetFont(_:)), keyEquivalent: "0").target = self
    viewMenu.addItem(.separator())
    viewMenu.addItem(withTitle: String(localized: "Fold All"), action: #selector(FoldingTextView.foldAll(_:)),
      keyEquivalent: "").target = textView
    viewMenu.addItem(withTitle: String(localized: "Unfold All"), action: #selector(FoldingTextView.unfoldAll(_:)),
      keyEquivalent: "").target = textView
    viewMenu.addItem(.separator())
    let fullscreen = viewMenu.addItem(withTitle: String(localized: "Enter Full Screen"),
      action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
    fullscreen.keyEquivalentModifierMask = [.command, .control]
    fullscreen.target = window
    let f11 = viewMenu.addItem(withTitle: String(localized: "Toggle Full Screen"),
      action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: String(UnicodeScalar(NSF11FunctionKey)!))
    f11.keyEquivalentModifierMask = []
    f11.target = window
    f11.isHidden = true
    f11.allowsKeyEquivalentWhenHidden = true
    viewItem.submenu = viewMenu
    menu.addItem(viewItem)

    let windowItem = NSMenuItem()
    let windowMenu = NSMenu(title: String(localized: "Window"))
    windowMenu.addItem(withTitle: String(localized: "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    windowMenu.addItem(withTitle: String(localized: "Zoom"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
    windowMenu.addItem(.separator())
    windowMenu.addItem(withTitle: String(localized: "Bring All to Front"), action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
    windowItem.submenu = windowMenu
    menu.addItem(windowItem)

    let helpItem = NSMenuItem()
    let helpMenu = NSMenu(title: String(localized: "Help"))
    let shortcuts = helpMenu.addItem(withTitle: String(localized: "Keyboard Shortcuts"),
      action: #selector(toggleKeyboardShortcuts(_:)), keyEquivalent: String(UnicodeScalar(NSF1FunctionKey)!))
    shortcuts.keyEquivalentModifierMask = []
    shortcuts.target = self
    helpItem.submenu = helpMenu
    menu.addItem(helpItem)
    NSApp.mainMenu = menu
    NSApp.windowsMenu = windowMenu
    NSApp.helpMenu = helpMenu
  }
}
