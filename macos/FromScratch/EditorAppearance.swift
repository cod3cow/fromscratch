import AppKit

enum EditorPalette {
  static let background = color("FromScratchBackground", light: 0xfbfbfb, dark: 0x1e1e1e)
  static let text = color("FromScratchText", light: 0x2b2b2b, dark: 0xd6d6d6)
  static let strongText = color("FromScratchStrongText", light: 0x000000, dark: 0xf2f2f2)
  static let marker = color("FromScratchFoldMarker", light: 0x565656, dark: 0xbdbdbd)

  static var increaseContrast: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }

  private static func color(_ name: String, light: UInt32, dark: UInt32) -> NSColor {
    NSColor(name: NSColor.Name(name)) { appearance in
      let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
      return NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
        green: CGFloat((rgb >> 8) & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
  }
}

final class EditorBackground: NSView {
  private let material = NSVisualEffectView()
  private final class Tint: NSView {
    var fillOpaque = false

    override func draw(_ dirtyRect: NSRect) {
      EditorPalette.background.withAlphaComponent(fillOpaque ? 1 : 0.35).setFill()
      dirtyRect.fill()
    }
  }

  private let tint = Tint()
  private var displayObserver: NSObjectProtocol?
  var displayOptionsChanged: (() -> Void)?

  override init(frame: NSRect) {
    super.init(frame: frame)
    material.material = .underWindowBackground
    material.blendingMode = .behindWindow
    material.state = .active
    for background in [material, tint] {
      background.frame = bounds
      background.autoresizingMask = [.width, .height]
      addSubview(background)
    }
    refresh()
    displayObserver = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      self?.refresh()
      self?.displayOptionsChanged?()
    }
  }

  required init?(coder: NSCoder) { nil }

  deinit {
    if let displayObserver {
      NSWorkspace.shared.notificationCenter.removeObserver(displayObserver)
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    tint.needsDisplay = true
  }

  private func refresh() {
    tint.fillOpaque = EditorPalette.increaseContrast || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    material.isHidden = tint.fillOpaque
    tint.needsDisplay = true
  }
}
