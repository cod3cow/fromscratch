class EditorSearch : Object {
  public Gtk.SearchBar bar { get; private set; }

  private FoldingView view;
  private Gtk.TextBuffer buffer;
  private NoteSearch search;
  private Gtk.Entry query;
  private Gtk.Entry replacement;
  private Gtk.Box replace_panel;
  private Gtk.Label status;
  private Gtk.TextTag highlight;
  private Gtk.DrawingArea markers;
  private Adw.StyleManager style;
  private Gdk.RGBA accent;
  private int[] match_lines = {};
  private SearchMatch? selected;
  private uint refresh_source;
  private uint highlight_source;
  private bool has_highlights;
  private bool enter_replaces_all;
  private string last_query = "";

  public EditorSearch (FoldingView view, Gtk.Overlay overlay) {
    this.view = view;
    buffer = view.buffer;
    search = new NoteSearch (buffer);

    highlight = new Gtk.TextTag ("search-match");
    buffer.tag_table.add (highlight);
    markers = new Gtk.DrawingArea () {
      content_width = 4, halign = Gtk.Align.END, valign = Gtk.Align.FILL,
      margin_end = 3, can_target = false, visible = false
    };
    markers.set_draw_func (draw_markers);
    overlay.add_overlay (markers);
    view.vadjustment.changed.connect (markers.queue_draw);
    style = Adw.StyleManager.get_default ();
    style.notify["accent-color-rgba"].connect (update_accent);
    update_accent ();

    bar = new Gtk.SearchBar () { show_close_button = true };
    query = new Gtk.Entry () { placeholder_text = _ ("Find"), hexpand = true };
    query.update_property (Gtk.AccessibleProperty.LABEL, _ ("Find"), -1);
    query.activate.connect (() => {
      if (replace_panel.visible && enter_replaces_all) {
        if (prepare_search ()) {
          replacement.grab_focus ();
          replacement.select_region (0, -1);
        } else {
          message (_ ("Enter a search term"));
        }
      } else {
        find (true);
      }
    });
    query.changed.connect (query_changed);
    bar.add_controller (search_keys ());

    var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
    row.append (query);
    row.append (icon_button ("go-up-symbolic", _ ("Find previous"), () => find (false)));
    row.append (icon_button ("go-down-symbolic", _ ("Find next"), () => find (true)));

    replace_panel = new Gtk.Box (Gtk.Orientation.VERTICAL, 4) { visible = false };
    replacement = new Gtk.Entry () { placeholder_text = _ ("Replace with") };
    replacement.update_property (Gtk.AccessibleProperty.LABEL, _ ("Replace with"), -1);
    replacement.activate.connect (() => replace (enter_replaces_all));
    replace_panel.append (replacement);
    var buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
    buttons.append (button (_ ("Replace"), () => replace (false)));
    buttons.append (button (_ ("Skip"), skip_match));
    buttons.append (button (_ ("Replace All"), () => replace (true)));
    buttons.append (button (_ ("Stop"), stop_replacing));
    replace_panel.append (buttons);

    status = new Gtk.Label (null) { visible = false, wrap = true, xalign = 0 };
    var panel = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
    panel.append (row);
    panel.append (replace_panel);
    panel.append (status);
    bar.child = panel;
    bar.connect_entry (query);
    bar.notify["search-mode-enabled"].connect (() => {
      if (bar.search_mode_enabled) {
        schedule_highlights ();
      } else {
        stop_replacing ();
        cancel_highlights ();
        clear_highlights ();
        view.grab_focus ();
      }
    });
    buffer.changed.connect (() => {
      selected = null;
      schedule_highlights ();
    });
  }

  public void show (bool replacing = false, bool all = false) {
    replace_panel.visible = replacing;
    enter_replaces_all = all;
    bar.search_mode_enabled = true;
    if (query.text == "")
      query.text = last_query;
    query.grab_focus ();
    query.select_region (0, -1);
  }

  private delegate void ButtonAction ();

  private Gtk.Button button (string label, owned ButtonAction action) {
    var control = new Gtk.Button.with_label (label);
    control.clicked.connect (() => action ());
    return control;
  }

  private Gtk.Button icon_button (string name, string label, owned ButtonAction action) {
    var control = new Gtk.Button.from_icon_name (name) { tooltip_text = label, focusable = false };
    control.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
    control.clicked.connect (() => action ());
    return control;
  }

  private Gtk.EventControllerKey search_keys () {
    var keys = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
    keys.key_pressed.connect ((key, code, modifiers) => {
      if (key == Gdk.Key.Escape) {
        bar.search_mode_enabled = false;
        return true;
      }
      if ((key == Gdk.Key.Return || key == Gdk.Key.KP_Enter) &&
          (modifiers & Gdk.ModifierType.SHIFT_MASK) != 0) {
        find (false);
        return true;
      }
      return false;
    });
    return keys;
  }

  private void stop_replacing () {
    replace_panel.visible = false;
    selected = null;
    message (null);
    if (bar.search_mode_enabled)
      query.grab_focus ();
  }

  private void query_changed () {
    selected = null;
    message (null);
    schedule_highlights ();
  }

  private void message (string? text) {
    status.label = text ?? "";
    status.visible = text != null;
  }

  private void find (bool forward) {
    selected = null;
    if (!prepare_search ())
      return;
    Gtk.TextIter start, end;
    if (!buffer.get_selection_bounds (out start, out end)) {
      buffer.get_iter_at_mark (out start, buffer.get_insert ());
      end = start;
    }

    SearchMatch match;
    if (!search.find ((forward ? end : start).get_offset (), forward, true, out match)) {
      message (_ ("No match found"));
      return;
    }
    selected = match;
    message (null);
    buffer.get_iter_at_offset (out start, match.start);
    buffer.get_iter_at_offset (out end, match.end);
    view.reveal_match (start, end);
  }

  private void skip_match () {
    var previous = selected;
    find (true);
    if (previous != null && selected != null && previous.start == selected.start && previous.end == selected.end)
      message (_ ("No other matches"));
  }

  private void replace (bool all) {
    if (!view.editable || !prepare_search ())
      return;
    if (!all && !has_selected_match ()) {
      find (true);
      return;
    }
    cancel_highlights ();
    try {
      uint count = search.replace (all ? null : selected, replacement.text);
      if (count == 0)
        message (_ ("No match found"));
      else if (all)
        message (_ ("%u replaced").printf (count));
      else
        find (true);
    } catch (Error error) {
      message (error.message);
    }
    schedule_highlights ();
  }

  private bool has_selected_match () {
    if (selected == null)
      return false;
    Gtk.TextIter start, end;
    if (!buffer.get_selection_bounds (out start, out end))
      return false;
    return start.get_offset () == selected.start && end.get_offset () == selected.end;
  }

  private void schedule_highlights () {
    cancel_highlights ();
    if (!bar.search_mode_enabled)
      return;
    refresh_source = Timeout.add (100, () => {
      refresh_source = 0;
      highlight_matches ();
      return Source.REMOVE;
    });
  }

  private void cancel_highlights () {
    if (refresh_source != 0)
      Source.remove (refresh_source);
    if (highlight_source != 0)
      Source.remove (highlight_source);
    refresh_source = highlight_source = 0;
  }

  private void clear_highlights () {
    if (has_highlights) {
      Gtk.TextIter start, end;
      buffer.get_bounds (out start, out end);
      buffer.remove_tag (highlight, start, end);
      has_highlights = false;
    }
    match_lines = {};
    markers.visible = false;
  }

  private void highlight_matches () {
    clear_highlights ();
    if (!prepare_search ())
      return;
    int offset = 0;
    highlight_source = Idle.add (() => {
      for (int batch = 0; batch < 128; batch++) {
        SearchMatch match;
        if (!search.find (offset, true, false, out match)) {
          highlight_source = 0;
          markers.visible = match_lines.length > 0;
          markers.queue_draw ();
          return Source.REMOVE;
        }
        Gtk.TextIter start, end;
        buffer.get_iter_at_offset (out start, match.start);
        buffer.get_iter_at_offset (out end, match.end);
        buffer.apply_tag (highlight, start, end);
        has_highlights = true;
        int line = start.get_line ();
        if (match_lines.length == 0 || match_lines[match_lines.length - 1] != line)
          match_lines += line;
        offset = int.max (match.end, match.start + 1);
        if (offset > buffer.get_char_count ()) {
          highlight_source = 0;
          markers.visible = match_lines.length > 0;
          markers.queue_draw ();
          return Source.REMOVE;
        }
      }
      return Source.CONTINUE;
    });
  }

  private bool prepare_search () {
    if (!search.prepare (query.text))
      return false;
    last_query = query.text;
    return true;
  }

  private void draw_markers (Gtk.DrawingArea area, Cairo.Context context, int width, int height) {
    double extent = double.max (1, view.vadjustment.upper);
    context.set_source_rgba (accent.red, accent.green, accent.blue, 0.70);
    int previous = -1;
    foreach (int line in match_lines) {
      Gtk.TextIter start;
      buffer.get_iter_at_line (out start, line);
      int top, line_height;
      view.get_line_yrange (start, out top, out line_height);
      int limit = int.max (0, height - 2);
      int y = ((int) (top / extent * limit)).clamp (0, limit);
      if (y != previous)
        context.rectangle (0, y, width, 2);
      previous = y;
    }
    context.fill ();
  }

  private void update_accent () {
    var system_accent = style.get_accent_color_rgba ();
    if (system_accent != null)
      accent = system_accent;
    else
      accent.parse ("#3584e4");
    var tint = accent;
    tint.alpha = 0.25f;
    highlight.background_rgba = tint;
    markers.queue_draw ();
  }
}
