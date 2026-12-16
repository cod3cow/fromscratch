class FoldingView : GtkSource.View {
  public signal void folds_changed ();

  private Gtk.TextTag hidden;
  private FoldDocument? document;
  private Gtk.TextMark[] marks = {};
  private HashTable<Gtk.TextMark, Gtk.TextMark> ends = new HashTable<Gtk.TextMark, Gtk.TextMark> (direct_hash, direct_equal);
  private HashTable<int, Gtk.TextMark> folded = new HashTable<int, Gtk.TextMark> (direct_hash, direct_equal);
  private FoldBlock[] visible_folds = {};
  private bool folds_need_reconciliation;
  private bool editing_user_action;
  private bool folds_removed_during_action;
  private class FoldControls : Object {
    public Gtk.Button marker;
    public Gtk.Button? widget;
  }

  private HashTable<int, FoldControls> controls = new HashTable<int, FoldControls> (direct_hash, direct_equal);
  private weak Gtk.Overlay? controls_overlay;
  private int hovered_line = -1;
  private uint controls_tick;
  private int allocated_width;
  private int allocated_height;
  private Gdk.RGBA active_line_color;

  public FoldingView (GtkSource.Buffer source) {
    Object (buffer: source);
    tab_width = 4;
    indent_width = 4;
    auto_indent = true;
    indent_on_tab = true;
    insert_spaces_instead_of_tabs = false;

    var keys = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
    keys.key_pressed.connect (handle_line_shortcut);
    add_controller (keys);
    hidden = new Gtk.TextTag ("folded") { invisible = true };
    buffer.tag_table.add (hidden);
    buffer.insert_text.connect (before_insert);
    buffer.begin_user_action.connect (() => { editing_user_action = true; });
    buffer.end_user_action.connect (() => {
      editing_user_action = false;
      if (folds_removed_during_action) {
        folds_removed_during_action = false;
        update_folds ();
        folds_changed ();
      }
    });
    buffer.delete_range.connect ((start, end) => {
      reveal (start.get_offset (), end.get_offset (), true);
    });
    buffer.changed.connect (() => {
      document = null;
      hovered_line = -1;
      folds_need_reconciliation = marks.length > 0;
      queue_controls ();
    });
    buffer.mark_set.connect ((iter, mark) => {
      if (mark == buffer.get_insert ())
        queue_draw ();
    });

    var css = new Gtk.CssProvider ();
    css.load_from_string ("""
      .fromscratch-fold { min-width: 18px; min-height: 16px; padding: 0; border: none; box-shadow: none; }
      .fromscratch-fold-widget { background-color: alpha(currentColor, 0.06); border-radius: 4px; }
    """);
    Gtk.StyleContext.add_provider_for_display (get_display (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
  }

  public void set_active_line_color (Gdk.RGBA color) {
    active_line_color = color;
    queue_draw ();
  }

  public override void snapshot_layer (Gtk.TextViewLayer layer, Gtk.Snapshot snapshot) {
    base.snapshot_layer (layer, snapshot);
    if (layer != Gtk.TextViewLayer.BELOW_TEXT)
      return;
    Gtk.TextIter caret;
    buffer.get_iter_at_mark (out caret, buffer.get_insert ());
    int top, height;
    get_line_yrange (caret, out top, out height);
    Gdk.Rectangle viewport;
    get_visible_rect (out viewport);
    var rectangle = Graphene.Rect ();
    rectangle.init (viewport.x, top, viewport.width, height);
    snapshot.append_color (active_line_color, rectangle);
  }

  private bool handle_line_shortcut (uint key, uint code, Gdk.ModifierType state) {
    var shortcut = state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK |
      Gdk.ModifierType.ALT_MASK | Gdk.ModifierType.SUPER_MASK | Gdk.ModifierType.META_MASK);
    if (!editable || (shortcut != Gdk.ModifierType.CONTROL_MASK &&
        !(key == Gdk.Key.slash && shortcut == (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK))))
      return false;

    LineEditing.Command command;
    switch (key) {
      case Gdk.Key.Up: command = LineEditing.Command.MOVE_UP; break;
      case Gdk.Key.Down: command = LineEditing.Command.MOVE_DOWN; break;
      case Gdk.Key.d: command = LineEditing.Command.DELETE; break;
      case Gdk.Key.l:
      case Gdk.Key.slash: command = LineEditing.Command.CHECKBOX; break;
      default: return false;
    }
    LineEditing.apply (buffer, fold_document (), command);
    scroll_mark_onscreen (buffer.get_insert ());
    return true;
  }

  private void before_insert (ref Gtk.TextIter at, string text, int length) {
    reveal (at.get_offset (), at.get_offset (), true);
  }

  public void attach_controls (Gtk.Overlay overlay) {
    controls_overlay = overlay;
    vadjustment.value_changed.connect (queue_controls);
    var motion = new Gtk.EventControllerMotion () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
    motion.motion.connect ((x, y) => {
      int bx, by;
      window_to_buffer_coords (Gtk.TextWindowType.WIDGET, (int) x, (int) y, out bx, out by);
      Gtk.TextIter iter;
      get_iter_at_location (out iter, bx, by);
      int top, height;
      get_line_yrange (iter, out top, out height);
      int line = by >= top && by < top + height ? fold_document ().line_at (iter.get_offset ()) : -1;
      if (line != hovered_line) {
        reconcile_folds ();
        hovered_line = line;
        queue_controls ();
      }
    });
    motion.leave.connect (() => {
      hovered_line = -1;
      queue_controls ();
    });
    overlay.add_controller (motion);
    queue_controls ();
  }

  public void restore_folds (FoldPosition[] positions) {
    if (positions.length == 0)
      return;
    foreach (var position in positions) {
      var block = fold_document ().block_at (position.line);
      if (block != null && !folded.contains (block.line)) {
        var mark = mark_heading (block);
        folded.insert (block.line, mark);
      }
    }
    update_folds ();
  }

  public FoldPosition[] fold_positions () {
    if (marks.length == 0)
      return {};
    reconcile_folds ();
    var positions = new FoldPosition[folded.size ()];
    int index = 0;
    var doc = fold_document ();
    var lines = folded.get_keys ();
    lines.sort ((a, b) => b - a);
    foreach (int line in lines) {
      var block = doc.block_at (line);
      positions[index++] = { line, FoldDocument.utf16_column (buffer, block) };
    }
    return positions;
  }

  public void toggle_current_fold () {
    reconcile_folds ();
    Gtk.TextIter caret;
    buffer.get_iter_at_mark (out caret, buffer.get_insert ());
    var doc = fold_document ();
    toggle_fold (doc.toggle_target (doc.line_at (caret.get_offset ()), folded));
  }

  public void fold_all () {
    clear_marks ();
    var doc = fold_document ();
    int line = 0;
    while (line < doc.line_count) {
      var block = doc.block_at (line);
      if (block != null) {
        mark_heading (block);
        line = block.last_line + 1;
      } else {
        line++;
      }
    }
    update_folds ();
    move_caret_outside_fold ();
    folds_changed ();
  }

  public void unfold_all () {
    if (marks.length == 0)
      return;
    clear_marks ();
    update_folds ();
    folds_changed ();
  }

  public void reveal_match (Gtk.TextIter start, Gtk.TextIter end) {
    reveal (start.get_offset (), end.get_offset ());
    buffer.select_range (end, start);
    scroll_to_iter (start, 0.1, false, 0, 0);
  }

  public FoldPosition cursor_position () {
    Gtk.TextIter cursor;
    buffer.get_iter_at_mark (out cursor, buffer.get_insert ());
    return fold_document ().position_at (buffer, cursor.get_offset ());
  }

  public bool jump_to (string input) {
    var doc = fold_document ();
    FoldPosition destination;
    if (!JumpToLine.parse (input, cursor_position (), doc.line_count, out destination))
      return false;
    var cursor = doc.iter_at (buffer, destination);
    reveal_match (cursor, cursor);
    return true;
  }

  public override void copy_clipboard () {
    Gtk.TextIter start, end;
    if (buffer.get_selection_bounds (out start, out end))
      get_clipboard ().set_text (buffer.get_text (start, end, true));
  }

  public override void cut_clipboard () {
    if (!editable)
      return;
    Gtk.TextIter start, end;
    if (buffer.get_selection_bounds (out start, out end)) {
      copy_clipboard ();
      buffer.delete_interactive (ref start, ref end, true);
    }
  }

  public override void size_allocate (int width, int height, int baseline) {
    base.size_allocate (width, height, baseline);
    if (width == allocated_width && height == allocated_height)
      return;
    allocated_width = width;
    allocated_height = height;
    if (controls.size () > 0)
      queue_controls ();
  }

  private FoldDocument fold_document () {
    if (document == null)
      document = new FoldDocument (buffer);
    return document;
  }

  private Gtk.TextMark mark_heading (FoldBlock block) {
    Gtk.TextIter heading, end;
    buffer.get_iter_at_offset (out heading, block.start);
    buffer.get_iter_at_offset (out end, block.end);
    var mark = buffer.create_mark (null, heading, true);
    ends.insert (mark, buffer.create_mark (null, end, false));
    marks += mark;
    return mark;
  }

  private void clear_marks () {
    foreach (var mark in marks)
      delete_mark (mark);
    marks = {};
  }

  private void delete_mark (Gtk.TextMark mark) {
    var end = ends.lookup (mark);
    buffer.delete_mark (end);
    ends.remove (mark);
    buffer.delete_mark (mark);
  }

  private void reconcile_folds () {
    if (folds_need_reconciliation)
      update_folds ();
  }

  private void toggle_fold (int line) {
    var block = fold_document ().block_at (line);
    if (block == null)
      return;
    var existing = folded.lookup (line);
    if (existing == null) {
      mark_heading (block);
    } else {
      Gtk.TextMark[] remaining = {};
      foreach (var mark in marks) {
        if (mark != existing)
          remaining += mark;
      }
      marks = remaining;
      delete_mark (existing);
    }
    update_folds ();
    move_caret_outside_fold ();
    folds_changed ();
  }

  private void reveal (int start, int end, bool editing = false) {
    if (marks.length == 0)
      return;
    Gtk.TextMark[] remaining = {};
    foreach (var mark in marks) {
      Gtk.TextIter heading, last;
      buffer.get_iter_at_mark (out heading, mark);
      buffer.get_iter_at_mark (out last, ends.lookup (mark));
      int first = heading.get_offset ();
      int past = last.get_offset ();
      bool touches = editing ? start <= past && first <= end
        : (start == end ? first < start && start <= past : start < past && first < end);
      if (touches)
        delete_mark (mark);
      else
        remaining += mark;
    }
    if (remaining.length != marks.length) {
      marks = remaining;
      if (editing && editing_user_action) {
        folds_removed_during_action = true;
      } else {
        update_folds ();
        folds_changed ();
      }
    }
  }

  private void update_folds () {
    folds_need_reconciliation = false;
    var doc = fold_document ();
    folded.remove_all ();
    Gtk.TextMark[] valid = {};
    foreach (var mark in marks) {
      Gtk.TextIter heading;
      buffer.get_iter_at_mark (out heading, mark);
      var block = doc.block_at (doc.line_at (heading.get_offset ()));
      if (block != null && block.start == heading.get_offset () && !folded.contains (block.line)) {
        folded.insert (block.line, mark);
        Gtk.TextIter last;
        buffer.get_iter_at_offset (out last, block.end);
        buffer.move_mark (ends.lookup (mark), last);
        valid += mark;
      } else {
        delete_mark (mark);
      }
    }
    marks = valid;

    Gtk.TextIter start, end;
    buffer.get_bounds (out start, out end);
    buffer.remove_tag (hidden, start, end);
    visible_folds = {};
    var lines = folded.get_keys ();
    lines.sort ((a, b) => a - b);
    int covered_through = -1;
    foreach (int line in lines) {
      if (line <= covered_through)
        continue;
      var block = doc.block_at (line);
      visible_folds += block;
      covered_through = block.last_line;
      if (block.last_line + 1 < doc.line_count) {
        buffer.get_iter_at_offset (out start, doc.line_start (block.line + 1));
        buffer.get_iter_at_offset (out end, doc.line_start (block.last_line + 1));
      } else {
        buffer.get_iter_at_offset (out start, block.start);
        buffer.get_end_iter (out end);
      }
      buffer.apply_tag (hidden, start, end);
    }
    queue_controls ();
  }

  private void move_caret_outside_fold () {
    if (buffer.has_selection)
      return;
    Gtk.TextIter caret;
    buffer.get_iter_at_mark (out caret, buffer.get_insert ());
    int offset = caret.get_offset ();
    foreach (var block in visible_folds) {
      if (offset > block.start && offset <= block.end) {
        buffer.get_iter_at_offset (out caret, block.start);
        buffer.place_cursor (caret);
        return;
      }
    }
  }

  private void queue_controls () {
    if (controls_tick != 0)
      return;
    controls_tick = add_tick_callback (() => {
      if (get_width () <= 0 || get_height () <= 0)
        return Source.CONTINUE;
      controls_tick = 0;
      refresh_controls ();
      return Source.REMOVE;
    });
  }

  private void refresh_controls () {
    if (controls_overlay == null)
      return;
    var wanted = new HashTable<int, FoldBlock> (direct_hash, direct_equal);
    foreach (var block in visible_folds)
      wanted.insert (block.line, block);
    if (hovered_line >= 0 && !folded.contains (hovered_line)) {
      var open_block = fold_document ().block_at (hovered_line);
      if (open_block != null)
        wanted.insert (hovered_line, open_block);
    }
    foreach (int line in controls.get_keys ()) {
      var control = controls.lookup (line);
      if (!wanted.contains (line) || (control.widget != null) != folded.contains (line)) {
        controls_overlay.remove_overlay (control.marker);
        if (control.widget != null)
          controls_overlay.remove_overlay (control.widget);
        controls.remove (line);
      }
    }
    foreach (var block in wanted.get_values ())
      position_controls (block, folded.contains (block.line));
  }

  private void position_controls (FoldBlock block, bool closed) {
    var control = controls.lookup (block.line);
    if (control == null) {
      control = new FoldControls ();
      control.marker = make_button (closed ? "▸" : "▾", block.line, closed);
      if (closed)
        control.widget = make_button ("…", block.line, true);
      controls.insert (block.line, control);
    }
    Gtk.TextIter start, end;
    if (closed) {
      buffer.get_iter_at_mark (out end, folded.lookup (block.line));
      start = end;
      start.set_line_offset (0);
    } else {
      buffer.get_iter_at_offset (out start, fold_document ().line_start (block.line));
      buffer.get_iter_at_offset (out end, block.start);
    }
    Gdk.Rectangle first, last;
    get_iter_location (start, out first);
    get_iter_location (end, out last);
    place_button (control.marker, 1, first.y);
    if (control.widget != null)
      place_button (control.widget, int.min (get_width () - 20, last.x), last.y);
  }

  private void place_button (Gtk.Button button, int x, int y) {
    int wx, wy;
    buffer_to_window_coords (Gtk.TextWindowType.WIDGET, x, y, out wx, out wy);
    button.visible = wy >= 0 && wy + 16 <= get_height ();
    button.margin_start = int.max (0, wx);
    button.margin_top = int.max (0, wy);
  }

  private Gtk.Button make_button (string label, int line, bool closed) {
    var button = new Gtk.Button.with_label (label) {
      focusable = false, halign = Gtk.Align.START, valign = Gtk.Align.START
    };
    button.add_css_class ("flat");
    button.add_css_class ("fromscratch-fold");
    if (label == "…")
      button.add_css_class ("fromscratch-fold-widget");
    button.update_property (Gtk.AccessibleProperty.LABEL, closed ? _ ("Unfold block") : _ ("Fold block"), -1);
    button.clicked.connect (() => {
      int target = line;
      if (closed) {
        var mark = folded.lookup (line);
        if (mark != null) {
          Gtk.TextIter heading;
          buffer.get_iter_at_mark (out heading, mark);
          target = fold_document ().line_at (heading.get_offset ());
        }
      }
      reconcile_folds ();
      toggle_fold (target);
    });
    controls_overlay.add_overlay (button);
    controls_overlay.set_clip_overlay (button, true);
    return button;
  }
}
