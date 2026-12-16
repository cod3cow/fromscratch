import AppKit
import XCTest

final class EditorTests: XCTestCase {
  func testUpdateReleaseAcceptsOnlyStableVersionTagsFromSuccessfulResponses() throws {
    func release(_ tag: String, status: Int = 200, draft: Bool = false, prerelease: Bool = false) -> UpdateRelease? {
      UpdateRelease.decode(Data("""
        {"tag_name":"\(tag)","draft":\(draft),"prerelease":\(prerelease)}
        """.utf8), status: status)
    }

    let latest = try XCTUnwrap(release("v2.10.0"))
    XCTAssertGreaterThan(latest.version, try XCTUnwrap(ReleaseVersion("2.9.99")))
    XCTAssertEqual(latest.page.absoluteString, "https://github.com/cod3cow/fromscratch/releases/tag/v2.10.0")
    XCTAssertEqual(release("2.10.0")?.version, latest.version)
    for tag in ["v2.10", "2..0.1", "v2.10.0-rc.1", "v2.10.0/extra", "v+2.10.0"] {
      XCTAssertNil(release(tag), tag)
    }
    XCTAssertNil(release("v2.10.0", status: 404))
    XCTAssertNil(release("v2.10.0", draft: true))
    XCTAssertNil(release("v2.10.0", prerelease: true))
  }

  @MainActor
  func testManualUpdateOffersReleaseAndRemembersDismissalInPortableProfile() async throws {
    let app = NSApplication.shared
    let menus = (app.mainMenu, app.helpMenu, app.windowsMenu)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try NoteStore(directory: directory)
    let release = try XCTUnwrap(UpdateRelease.decode(
      Data(#"{"tag_name":"v2.1.0","draft":false,"prerelease":false}"#.utf8), status: 200))
    let editor = Editor(store: store, initialNote: "note", version: "2.0.0", fetchRelease: { release })
    defer {
      if let sheet = editor.window.attachedSheet { editor.window.endSheet(sheet) }
      editor.window.orderOut(nil)
      (app.mainMenu, app.helpMenu, app.windowsMenu) = menus
    }
    editor.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    let menu = try XCTUnwrap(app.mainMenu?.items.first?.submenu)
    let check = try XCTUnwrap(menu.item(withTitle: "Check for Updates…"))
    let banner = try XCTUnwrap(editor.window.contentView?.subviews
      .compactMap { $0 as? NSStackView }.flatMap(\.arrangedSubviews).compactMap { $0 as? UpdateBanner }.first)
    XCTAssertTrue(banner.isHidden)

    XCTAssertTrue(app.sendAction(try XCTUnwrap(check.action), to: check.target, from: check))
    let deadline = ContinuousClock.now + .seconds(5)
    while banner.isHidden && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
    XCTAssertFalse(banner.isHidden)
    let buttons = banner.arrangedSubviews.compactMap { $0 as? NSButton }
    XCTAssertEqual(buttons.first?.attributedTitle.string, "There's an update available! Get version 2.1.0")
    let dismiss = try XCTUnwrap(buttons.first { $0.title == "×" })
    XCTAssertTrue(app.sendAction(try XCTUnwrap(dismiss.action), to: dismiss.target, from: dismiss))
    XCTAssertTrue(banner.isHidden)

    let saveDeadline = ContinuousClock.now + .seconds(5)
    while store.loadHiddenUpdateVersion() == nil && ContinuousClock.now < saveDeadline {
      try await Task.sleep(for: .milliseconds(20))
    }
    let settings = try Data(contentsOf: directory.appendingPathComponent("hideUpdateMessage"))
    XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: settings), ["version": "2.1.0"])
    XCTAssertNil(try store.load())

    XCTAssertTrue(app.sendAction(try XCTUnwrap(check.action), to: check.target, from: check))
    let repeatDeadline = ContinuousClock.now + .seconds(5)
    while editor.window.attachedSheet == nil && ContinuousClock.now < repeatDeadline {
      try await Task.sleep(for: .milliseconds(20))
    }
    XCTAssertNotNil(editor.window.attachedSheet)
    XCTAssertTrue(banner.isHidden)
  }

  @MainActor
  func testSaveShortcutConfirmsDurableWriteAndDismissesToast() async throws {
    let app = NSApplication.shared
    let menu = app.mainMenu
    let helpMenu = app.helpMenu
    let windowMenu = app.windowsMenu
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try NoteStore(directory: directory)
    let editor = Editor(store: store, initialNote: "note")
    defer {
      editor.window.orderOut(nil)
      app.mainMenu = menu
      app.helpMenu = helpMenu
      app.windowsMenu = windowMenu
    }
    editor.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    let view = try XCTUnwrap(editor.window.initialFirstResponder as? NSTextView)
    let toast = try XCTUnwrap(editor.window.contentView?.subviews.compactMap { $0 as? SaveToast }.first)
    let file = try XCTUnwrap(app.mainMenu?.items.compactMap(\.submenu).first { $0.title == "File" })
    let save = try XCTUnwrap(file.item(withTitle: "Save"))
    XCTAssertEqual(save.keyEquivalent, "s")
    view.insertText(" changed", replacementRange: NSRange(location: 4, length: 0))
    XCTAssertTrue(toast.isHidden)
    XCTAssertTrue(app.sendAction(try XCTUnwrap(save.action), to: save.target, from: save))

    let deadline = ContinuousClock.now + .seconds(5)
    while toast.isHidden && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
    XCTAssertFalse(toast.isHidden)
    XCTAssertEqual(try store.load(), "note changed")
    let hideDeadline = ContinuousClock.now + .seconds(3)
    while !toast.isHidden && ContinuousClock.now < hideDeadline { try await Task.sleep(for: .milliseconds(20)) }
    XCTAssertTrue(toast.isHidden)
  }

  @MainActor
  func testShortcutSheetOpensFromHelpAndF1DismissesIt() async throws {
    let app = NSApplication.shared
    let menu = app.mainMenu
    let previousHelp = app.helpMenu
    let windowMenu = app.windowsMenu
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try NoteStore(directory: directory)
    let editor = Editor(store: store, initialNote: "note")
    defer {
      if let sheet = editor.window.attachedSheet { editor.window.endSheet(sheet) }
      editor.window.orderOut(nil)
      app.mainMenu = menu
      app.helpMenu = previousHelp
      app.windowsMenu = windowMenu
    }
    editor.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    let item = try XCTUnwrap(app.helpMenu?.item(withTitle: "Keyboard Shortcuts"))
    let f1 = String(UnicodeScalar(NSF1FunctionKey)!)
    XCTAssertEqual(item.keyEquivalent, f1)
    XCTAssertTrue(app.sendAction(try XCTUnwrap(item.action), to: item.target, from: item))
    let sheet = try XCTUnwrap(editor.window.attachedSheet as? ShortcutSheet)
    let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
      windowNumber: sheet.windowNumber, context: nil, characters: f1, charactersIgnoringModifiers: f1,
      isARepeat: false, keyCode: 122))
    sheet.sendEvent(event)
    let deadline = ContinuousClock.now + .seconds(5)
    while editor.window.attachedSheet != nil && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(20))
    }
    XCTAssertNil(editor.window.attachedSheet)
  }

  @MainActor
  func testRenderedActiveLineFollowsCaret() throws {
    _ = NSApplication.shared
    let frame = NSRect(x: 0, y: 0, width: 240, height: 100)
    let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.isOpaque = false
    window.backgroundColor = .clear
    defer { window.close() }
    let view = FoldingTextView(frame: frame)
    view.drawsBackground = false
    view.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
    view.string = "first\nsecond"
    window.contentView = view
    let container = try XCTUnwrap(view.textContainer)
    try XCTUnwrap(view.layoutManager).ensureLayout(for: container)

    func highlightedRows(at offset: Int) throws -> [Int] {
      view.setSelectedRange(NSRange(location: offset, length: 0))
      view.invalidateActiveLine()
      let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: bitmap)
      return (0..<bitmap.pixelsHigh).filter { row in
        let alpha = bitmap.colorAt(x: bitmap.pixelsWide * 3 / 4, y: row)?.alphaComponent ?? 0
        return alpha > 0.03 && alpha < 0.12
      }
    }
    let first = try highlightedRows(at: 0)
    let second = try highlightedRows(at: 6)
    XCTAssertFalse(first.isEmpty)
    XCTAssertFalse(second.isEmpty)
    XCTAssertTrue(Set(first).isDisjoint(with: second))
  }

  @MainActor
  func testEditorUsesUnifiedChromeAndPaddingFromFontScale() throws {
    _ = NSApplication.shared
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try NoteStore(directory: directory)
    try store.saveFontScale(1.5)
    let editor = Editor(store: store, initialNote: "heading\n\tchild")
    let window = editor.window
    let root = try XCTUnwrap(window.contentView)
    root.layoutSubtreeIfNeeded()
    let view = try XCTUnwrap(window.initialFirstResponder as? NSTextView)
    let scroll = try XCTUnwrap(view.enclosingScrollView)
    XCTAssertTrue(window.styleMask.contains(.fullSizeContentView))
    XCTAssertTrue(window.titlebarAppearsTransparent)
    XCTAssertEqual(window.titleVisibility, .hidden)
    XCTAssertEqual(window.toolbarStyle, .unified)
    XCTAssertTrue(window.isMovableByWindowBackground)
    let material = try XCTUnwrap(root.subviews.compactMap { $0 as? NSVisualEffectView }.first)
    XCTAssertEqual(material.material, .underWindowBackground)
    XCTAssertEqual(material.blendingMode, .behindWindow)
    XCTAssertEqual(view.textContainerInset.width, 20)
    XCTAssertEqual(scroll.contentInsets.bottom, 96)
    let chrome = root.bounds.height - window.contentLayoutRect.height
    XCTAssertEqual(chrome + scroll.contentInsets.top, max(chrome, 72), accuracy: 0.01)
  }

  @MainActor
  func testOpaqueEditorPaletteHasContrastInBothAppearances() throws {
    func luminance(_ color: NSColor) -> CGFloat? {
      guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
      func linear(_ value: CGFloat) -> CGFloat {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
      }
      return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent)
        + 0.0722 * linear(rgb.blueComponent)
    }
    for name in [NSAppearance.Name.aqua, .darkAqua] {
      let appearance = try XCTUnwrap(NSAppearance(named: name))
      appearance.performAsCurrentDrawingAppearance {
        guard let background = luminance(EditorPalette.background),
          let text = luminance(EditorPalette.text), let marker = luminance(EditorPalette.marker)
        else {
          XCTFail("Palette colors should resolve to sRGB.")
          return
        }
        XCTAssertGreaterThanOrEqual((max(background, text) + 0.05) / (min(background, text) + 0.05), 4.5)
        XCTAssertGreaterThanOrEqual((max(background, marker) + 0.05) / (min(background, marker) + 0.05), 3)
      }
    }
  }

  @MainActor
  func testUnwritableFontSettingDoesNotBlockOtherSettingsOrClose() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try NoteStore(directory: directory)
    try FileManager.default.createDirectory(at: directory.appendingPathComponent("fontSize.tmp"),
      withIntermediateDirectories: false)
    var reported: Error?
    let autosave = Autosave(store: store, readNote: { "Welcome" }, readFolds: { [] }, showError: { reported = $0 })
    let state = WindowState(bounds: .init(x: 30, y: 40, width: 600, height: 500), isMaximized: false)
    autosave.fontChanged(1.3)
    autosave.windowChanged(state)
    let flushed = expectation(description: "The other settings still flush on close")
    autosave.flush { success in
      XCTAssertTrue(success)
      flushed.fulfill()
    }
    await fulfillment(of: [flushed], timeout: 5)
    XCTAssertNotNil(reported)
    XCTAssertEqual(store.loadWindowState(), state)
    XCTAssertNil(try store.load())
  }

  @MainActor
  func testEditorRestoresAndSavesPreferencesWithoutCreatingANote() async throws {
    let app = NSApplication.shared
    let oldAppearance = app.appearance
    let oldMenu = app.mainMenu
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try NoteStore(directory: directory)
    try store.saveFontScale(1.2)
    try store.saveAppearance(.light, light: true)
    let frame = WindowState(bounds: .init(x: 120, y: 80, width: 600, height: 500), isMaximized: false)
    try store.saveWindowState(frame)
    let editor = Editor(store: store, initialNote: "Welcome")
    defer {
      editor.window.orderOut(nil)
      app.mainMenu = oldMenu
      app.appearance = oldAppearance
    }
    let view = try XCTUnwrap(editor.window.initialFirstResponder as? NSTextView)
    XCTAssertEqual(view.font?.fontName, "FiraCode-Retina")
    XCTAssertEqual(view.font?.pointSize ?? 0, 19.2, accuracy: 0.01)
    XCTAssertEqual(app.appearance?.name, .aqua)
    XCTAssertEqual(editor.window.frame.width, 600)
    XCTAssertEqual(editor.window.frame.height, 500)

    editor.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    let viewMenu = try XCTUnwrap(app.mainMenu?.items.compactMap(\.submenu).first { $0.title == "View" })
    let appearances = try XCTUnwrap(viewMenu.item(withTitle: "Appearance")?.submenu)
    XCTAssertEqual(appearances.item(withTitle: "Light")?.state, .on)
    for item in [viewMenu.item(withTitle: "Increase Font Size"), appearances.item(withTitle: "Dark")] {
      let item = try XCTUnwrap(item)
      XCTAssertTrue(app.sendAction(try XCTUnwrap(item.action), to: item.target, from: item))
    }
    XCTAssertEqual(app.appearance?.name, .darkAqua)
    XCTAssertEqual(appearances.item(withTitle: "Dark")?.state, .on)
    var resized = editor.window.frame
    resized.size = NSSize(width: 620, height: 520)
    editor.window.setFrame(resized, display: false)
    editor.windowDidResize(Notification(name: NSWindow.didResizeNotification, object: editor.window))

    let deadline = ContinuousClock.now + .seconds(5)
    while ContinuousClock.now < deadline {
      if store.loadFontScale() == 1.3 && store.loadTheme() == .dark &&
          store.loadWindowState()?.bounds.width == 620 { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    XCTAssertEqual(store.loadFontScale(), 1.3)
    XCTAssertEqual(store.loadTheme(), .dark)
    let light = try Data(contentsOf: directory.appendingPathComponent("lightTheme"))
    XCTAssertEqual(try JSONDecoder().decode(Bool.self, from: light), false)
    XCTAssertEqual(store.loadWindowState()?.bounds.height, 520)
    XCTAssertNil(try store.load())
  }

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
