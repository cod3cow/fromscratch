enum Theme {
  SYSTEM,
  LIGHT,
  DARK;

  public string name () {
    switch (this) {
      case LIGHT: return "light";
      case DARK: return "dark";
      default: return "system";
    }
  }

  public static bool parse (string? name, out Theme value) {
    value = SYSTEM;
    switch (name) {
      case "system": return true;
      case "light": value = LIGHT; return true;
      case "dark": value = DARK; return true;
      default: return false;
    }
  }

  public static Theme toggle (bool shown_dark, bool system_dark) {
    bool dark = !shown_dark;
    return dark == system_dark ? SYSTEM : dark ? DARK : LIGHT;
  }
}

struct WindowState {
  public int x;
  public int y;
  public int width;
  public int height;
  public bool maximized;

  public bool equals (WindowState other) {
    return x == other.x && y == other.y && width == other.width && height == other.height
      && maximized == other.maximized;
  }
}

class FontScale {
  public static double normalized (double value) {
    return value.is_finite () ? Math.round (value.clamp (0.5, 2.5) * 10) / 10 : 1;
  }
}
