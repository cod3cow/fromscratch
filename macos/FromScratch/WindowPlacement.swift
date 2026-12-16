import AppKit

struct WindowPlacement {
  static func restore(_ state: WindowState, on window: NSWindow) {
    let screens = NSScreen.screens
    guard let primary = screens.first else { return }
    let bounds = state.bounds
    var frame = NSRect(x: CGFloat(bounds.x),
      y: primary.frame.maxY - CGFloat(bounds.y) - CGFloat(bounds.height),
      width: CGFloat(max(bounds.width, 300)), height: CGFloat(max(bounds.height, 200)))
    let screen = screens.first { $0.visibleFrame.contains(frame) } ?? primary
    let work = screen.visibleFrame
    frame.size.width = min(frame.width, work.width)
    frame.size.height = min(frame.height, work.height)
    if !work.contains(frame) {
      frame.origin = NSPoint(x: work.midX - frame.width / 2, y: work.midY - frame.height / 2)
    }
    window.setFrame(frame, display: false)
  }

  static func bounds(of window: NSWindow) -> WindowState.Bounds {
    let frame = window.frame
    let top = NSScreen.screens.first?.frame.maxY ?? frame.maxY
    return WindowState.Bounds(
      x: Int(frame.minX.rounded()), y: Int((top - frame.maxY).rounded()),
      width: Int(frame.width.rounded()), height: Int(frame.height.rounded()))
  }
}
