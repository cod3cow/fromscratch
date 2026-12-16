class WindowPlacement : Object {
  public signal void changed (WindowState state);

  private weak Gtk.Window window;
  private WindowState state;
  private bool restore_position;
  private bool restored;
  private bool settling;
  private uint position_timer;
  private uint settle_timer;

  public WindowPlacement (Gtk.Window window, WindowState? saved) {
    this.window = window;
    WindowState initial = { 0, 0, 550, 450, false };
    state = saved ?? initial;
    restore_position = saved != null;
    fit_on_monitor (window.get_display ());
    window.set_default_size (state.width, state.height);
    window.map.connect (mapped);
    window.unmap.connect (unmapped);
    window.notify["maximized"].connect (() => capture ());
    window.notify["fullscreened"].connect (() => capture ());
    window.notify["default-width"].connect (() => capture ());
    window.notify["default-height"].connect (() => capture ());
  }

  private void fit_on_monitor (Gdk.Display display) {
    state.width = int.max (300, state.width);
    state.height = int.max (200, state.height);
    var monitors = display.get_monitors ();
    var first = monitors.get_item (0) as Gdk.Monitor;
    if (first == null)
      return;

    if (!is_x11 (display)) {
      var work = first.get_geometry ();
      state.width = int.min (state.width, work.width);
      state.height = int.min (state.height, work.height);
      return;
    }

    for (uint i = 0; i < monitors.get_n_items (); i++) {
      var monitor = monitors.get_item (i) as Gdk.Monitor;
      var area = monitor.get_geometry ();
      if (state.x >= area.x && state.y >= area.y
          && (int64) state.x + state.width <= (int64) area.x + area.width
          && (int64) state.y + state.height <= (int64) area.y + area.height)
        return;
    }

    var area = first.get_geometry ();
    state.width = int.min (state.width, area.width);
    state.height = int.min (state.height, area.height);
    state.x = area.x + (area.width - state.width) / 2;
    state.y = area.y + (area.height - state.height) / 2;
  }

  private void mapped () {
    var surface = window.get_surface ();
    int x, y;
    bool x11 = window_position (window, out x, out y);
    if (!restored) {
      restored = true;
      surface.layout.connect (() => capture ());
      if (restore_position && x11)
        move_window (window, state.x, state.y);
      if (state.maximized)
        window.maximize ();
      // Wait for the window manager's initial configure before observing normal bounds.
      settling = true;
      settle_timer = Timeout.add (350, () => {
        settle_timer = 0;
        settling = false;
        capture ();
        return Source.REMOVE;
      });
    }
    if (x11 && position_timer == 0) {
      position_timer = Timeout.add (200, () => {
        capture ();
        return Source.CONTINUE;
      });
    }
  }

  private void unmapped () {
    if (position_timer != 0) {
      Source.remove (position_timer);
      position_timer = 0;
    }
  }

  public void capture (bool force = false) {
    if (window == null || !restored)
      return;
    if (settling && !force)
      return;

    var current = state;
    if (window.get_mapped () && !settling && !window.is_fullscreen ()) {
      current.maximized = window.is_maximized ();
      if (!current.maximized) {
        int width, height;
        window.get_default_size (out width, out height);
        if (width >= 300 && height >= 200) {
          current.width = width;
          current.height = height;
          int x, y;
          if (window_position (window, out x, out y)) {
            current.x = x;
            current.y = y;
          }
        }
      }
    }
    if (force || !current.equals (state)) {
      state = current;
      changed (state);
    }
  }
}
