import Foundation

enum Theme: String, Codable, CaseIterable {
  case system, light, dark

  static func toggled(shownDark: Bool, systemDark: Bool) -> Theme {
    let dark = !shownDark
    return dark == systemDark ? .system : dark ? .dark : .light
  }
}

struct WindowState: Codable, Equatable {
  struct Bounds: Codable, Equatable {
    var x: Int
    var y: Int
    var width: Int
    var height: Int
  }

  var bounds: Bounds
  var isMaximized: Bool

  var valid: Bool {
    bounds.width > 0 && bounds.height > 0
  }
}

enum FontScale {
  static func normalized(_ value: Double) -> Double {
    guard value.isFinite else { return 1 }
    return (min(max(value, 0.5), 2.5) * 10).rounded() / 10
  }
}
