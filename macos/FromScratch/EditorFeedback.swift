import AppKit

final class UpdateBanner: NSStackView {
  private let link = NSButton(title: "", target: nil, action: nil)
  private let dismiss = NSButton(title: "×", target: nil, action: nil)

  init(target: AnyObject, openAction: Selector, dismissAction: Selector) {
    super.init(frame: .zero)
    orientation = .horizontal
    alignment = .centerY
    edgeInsets = NSEdgeInsets(top: 4, left: 20, bottom: 4, right: 12)
    spacing = 8
    link.isBordered = false
    link.alignment = .left
    link.lineBreakMode = .byTruncatingTail
    link.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    link.target = target
    link.action = openAction
    dismiss.bezelStyle = .inline
    dismiss.setAccessibilityLabel(String(localized: "Dismiss update notification"))
    dismiss.target = target
    dismiss.action = dismissAction
    addArrangedSubview(link)
    addArrangedSubview(dismiss)
    isHidden = true
  }

  required init?(coder: NSCoder) { nil }

  func show(_ release: UpdateRelease) {
    let message = String(localized: "There's an update available! Get version \(release.version.description)")
    link.attributedTitle = NSAttributedString(string: message, attributes: [.foregroundColor: NSColor.linkColor])
    link.toolTip = message
    isHidden = false
    NSAccessibility.post(element: link, notification: .announcementRequested,
      userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
  }
}

final class SaveToast: NSVisualEffectView {
  static let message = String(localized: "Already saved! ;)")
  private var bottom: NSLayoutConstraint?
  private var hideTimer: Timer?
  private var generation = 0

  override init(frame: NSRect) {
    super.init(frame: frame)
    material = .popover
    blendingMode = .withinWindow
    state = .active
    wantsLayer = true
    layer?.cornerRadius = 8
    layer?.masksToBounds = true
    isHidden = true

    let label = NSTextField(labelWithString: Self.message)
    label.translatesAutoresizingMaskIntoConstraints = false
    addSubview(label)
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
      label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
      label.topAnchor.constraint(equalTo: topAnchor, constant: 6),
      label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6)
    ])
  }

  required init?(coder: NSCoder) { nil }

  func attach(to parent: NSView) {
    translatesAutoresizingMaskIntoConstraints = false
    parent.addSubview(self)
    let bottom = bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -40)
    self.bottom = bottom
    NSLayoutConstraint.activate([centerXAnchor.constraint(equalTo: parent.centerXAnchor), bottom])
  }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  func show() {
    guard let parent = superview, let bottom else { return }
    generation += 1
    let current = generation
    hideTimer?.invalidate()
    if isHidden {
      bottom.constant = -40
      isHidden = false
      parent.layoutSubtreeIfNeeded()
    }
    move(to: 16, bottom: bottom, parent: parent)
    NSAccessibility.post(element: self, notification: .announcementRequested,
      userInfo: [.announcement: Self.message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    let timer = Timer(timeInterval: 1, repeats: false) { [weak self] _ in
      guard let self, self.generation == current,
        let parent = self.superview, let bottom = self.bottom else { return }
      self.move(to: -40, bottom: bottom, parent: parent) { [weak self] in
        if self?.generation == current { self?.isHidden = true }
      }
    }
    hideTimer = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  private func move(to inset: CGFloat, bottom: NSLayoutConstraint, parent: NSView,
    completion: (() -> Void)? = nil
  ) {
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      bottom.constant = inset
      parent.layoutSubtreeIfNeeded()
      completion?()
    } else {
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.12
        context.allowsImplicitAnimation = true
        bottom.animator().constant = inset
        parent.layoutSubtreeIfNeeded()
      } completionHandler: {
        completion?()
      }
    }
  }
}

final class EditorWindow: NSWindow {
  var canExitFullscreenOnEscape: (() -> Bool)?

  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, event.keyCode == 53,
      event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
      styleMask.contains(.fullScreen), attachedSheet == nil, canExitFullscreenOnEscape?() == true
    {
      toggleFullScreen(nil)
      return
    }
    super.sendEvent(event)
  }
}

final class ShortcutSheet: NSPanel {
  var dismiss: (() -> Void)?

  private static let rows: [(String, String)] = [
    (String(localized: "Enter"), String(localized: "Copy indentation to a new line")),
    ("Tab / ⇧Tab", String(localized: "Indent / Unindent")),
    ("⌘↑ / ⌘↓", String(localized: "Move lines up / down")),
    ("⌘D", String(localized: "Delete lines")),
    ("⌘L / ⌘/", String(localized: "Toggle checkboxes")),
    ("⌘K / ⌘[ / ⌘]", String(localized: "Fold or unfold")),
    (String(localized: "⌘Home / ⌘End"), String(localized: "Go to start / end of note")),
    ("⌃G", String(localized: "Go to line")),
    ("⌘F", String(localized: "Find")),
    ("⌘G / ⇧⌘G", String(localized: "Next / previous match")),
    ("⌥⌘F", String(localized: "Find and replace")),
    ("⌘X / ⌘C / ⌘V", String(localized: "Cut / Copy / Paste")),
    ("⌘A", String(localized: "Select all")),
    ("⌘Z / ⇧⌘Z", String(localized: "Undo / Redo")),
    ("⌘= / ⌘+", String(localized: "Increase font size")),
    ("⌘− / ⌘0", String(localized: "Decrease / Reset font size")),
    ("⌘I", String(localized: "Toggle light / dark")),
    ("F11 / ⌃⌘F", String(localized: "Toggle fullscreen")),
    ("Esc", String(localized: "Close Find / Leave fullscreen")),
    ("⌘S", String(localized: "Confirm autosave")),
    ("⌘W / ⌘Q", String(localized: "Close / Quit")),
    ("F1", String(localized: "Show / Hide Keyboard Shortcuts"))
  ]

  init() {
    super.init(contentRect: NSRect(x: 0, y: 0, width: 460, height: 400),
      styleMask: [.titled], backing: .buffered, defer: false)
    title = String(localized: "Keyboard Shortcuts")
    isReleasedWhenClosed = false
    let heading = NSTextField(labelWithString: title)
    heading.font = .boldSystemFont(ofSize: 18)
    let done = NSButton(title: String(localized: "Done"), target: self, action: #selector(closeSheet(_:)))
    done.bezelStyle = .rounded
    done.keyEquivalent = "\r"
    let scroll = NSTextView.scrollableTextView()
    let textView = scroll.documentView as! NSTextView
    textView.isEditable = false
    textView.isSelectable = true
    textView.drawsBackground = false
    textView.textContainerInset = NSSize(width: 0, height: 8)

    let paragraph = NSMutableParagraphStyle()
    paragraph.tabStops = [NSTextTab(textAlignment: .left, location: 150)]
    paragraph.paragraphSpacing = 4
    textView.textStorage?.setAttributedString(NSAttributedString(
      string: Self.rows.map { "\($0)\t\($1)" }.joined(separator: "\n"),
      attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor,
                   .paragraphStyle: paragraph]))
    scroll.drawsBackground = false

    let body = NSStackView(views: [heading, scroll, done])
    body.orientation = .vertical
    body.alignment = .leading
    body.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)
    body.spacing = 12
    let root = NSView()
    contentView = root
    root.addSubview(body)
    body.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      body.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      body.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      body.topAnchor.constraint(equalTo: root.topAnchor),
      body.bottomAnchor.constraint(equalTo: root.bottomAnchor),
      scroll.widthAnchor.constraint(equalTo: body.widthAnchor, constant: -40)
    ])
    initialFirstResponder = done
  }

  required init?(coder: NSCoder) { nil }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown,
      event.charactersIgnoringModifiers?.utf16.first == UInt16(NSF1FunctionKey) || event.keyCode == 53
    {
      dismiss?()
      return
    }
    super.sendEvent(event)
  }

  @objc private func closeSheet(_ sender: Any?) { dismiss?() }
}
