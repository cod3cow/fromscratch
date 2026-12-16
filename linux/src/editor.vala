class Editor : Adw.ApplicationWindow {
  private delegate void EditorAction ();
  private FoldingView text_view;
  private Gtk.SearchBar search_bar;
  private Gtk.Entry search_entry;
  private Gtk.Label warning;
  private Autosave autosave;
  private bool closing;

  public Editor (Gtk.Application application, NoteStore store, string initial_note) {
    Object (application: application, title: "FromScratch");
    set_default_size (550, 450);
    set_size_request (300, 200);

    var toolbar = new Adw.ToolbarView ();
    var header = new Adw.HeaderBar ();
    header.title_widget = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    toolbar.add_top_bar (header);

    var buffer = new GtkSource.Buffer (null);
    buffer.implicit_trailing_newline = false;
    buffer.text = initial_note;
    buffer.enable_undo = true;

    text_view = new FoldingView (buffer);
    text_view.monospace = true;
    text_view.wrap_mode = Gtk.WrapMode.WORD_CHAR;
    text_view.tab_width = 4;
    text_view.left_margin = 20;
    text_view.right_margin = 20;
    text_view.top_margin = 20;
    text_view.bottom_margin = 20;
    text_view.restore_folds (store.load_folds ());

    add_editor_action ("toggle-fold", text_view.toggle_current_fold);
    add_editor_action ("fold-all", text_view.fold_all);
    add_editor_action ("unfold-all", text_view.unfold_all);
    add_editor_action ("find", () => {
      search_bar.search_mode_enabled = true;
      search_entry.grab_focus ();
    });
    application.set_accels_for_action ("win.toggle-fold", { "<Ctrl>k", "<Ctrl>bracketleft", "<Ctrl>bracketright" });
    application.set_accels_for_action ("win.find", { "<Ctrl>f" });

    var view_menu = new GLib.Menu ();
    view_menu.append ("Fold All", "win.fold-all");
    view_menu.append ("Unfold All", "win.unfold-all");
    var menu = new Gtk.MenuButton () { icon_name = "open-menu-symbolic", menu_model = view_menu };
    menu.update_property (Gtk.AccessibleProperty.LABEL, "View", -1);
    header.pack_end (menu);

    var scroll = new Gtk.ScrolledWindow ();
    scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
    scroll.vexpand = true;
    scroll.child = text_view;
    var overlay = new Gtk.Overlay () { child = scroll, vexpand = true };
    text_view.attach_controls (overlay);

    warning = new Gtk.Label (null);
    warning.wrap = true;
    warning.xalign = 0;
    warning.margin_start = warning.margin_end = 20;
    warning.margin_top = warning.margin_bottom = 8;
    warning.visible = false;

    var editor_content = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    editor_content.append (make_search_bar ());
    editor_content.append (warning);
    editor_content.append (overlay);
    toolbar.content = editor_content;
    content = toolbar;
    set_focus (text_view);

    autosave = new Autosave (store, text_view);
    autosave.save_finished.connect (show_save_error);
    notify["is-active"].connect (() => {
      if (!is_active && !closing)
        autosave.flush ();
    });
    unmap.connect (() => {
      if (!closing)
        autosave.flush ();
    });
  }

  public override bool close_request () {
    if (!closing) {
      closing = true;
      text_view.editable = false;
      autosave.flush ((success) => {
        if (success) {
          Idle.add (() => {
            destroy ();
            return Source.REMOVE;
          });
        } else {
          closing = false;
          text_view.editable = true;
        }
      });
    }
    return true;
  }

  private void show_save_error (string? message) {
    bool first_warning = !warning.visible;
    warning.visible = message != null;
    if (message != null) {
      stderr.printf ("Could not save changes: %s\n", message);
      warning.label = "Could not save your changes. FromScratch will retry after the next edit.";
      if (first_warning)
        warning.announce (warning.label, Gtk.AccessibleAnnouncementPriority.HIGH);
    }
  }

  private void add_editor_action (string name, owned EditorAction callback) {
    var action = new SimpleAction (name, null);
    action.activate.connect (() => callback ());
    add_action (action);
  }

  private Gtk.SearchBar make_search_bar () {
    search_bar = new Gtk.SearchBar () { show_close_button = true };
    search_entry = new Gtk.Entry () { placeholder_text = "Find", hexpand = true };
    search_entry.activate.connect (() => find_match (true));
    search_entry.changed.connect (() => search_entry.remove_css_class ("error"));
    var keys = new Gtk.EventControllerKey ();
    keys.key_pressed.connect ((key, code, modifiers) => {
      if (key == Gdk.Key.Escape) {
        search_bar.search_mode_enabled = false;
        text_view.grab_focus ();
        return true;
      }
      if ((key == Gdk.Key.Return || key == Gdk.Key.KP_Enter) &&
          (modifiers & Gdk.ModifierType.SHIFT_MASK) != 0) {
        find_match (false);
        return true;
      }
      return false;
    });
    search_entry.add_controller (keys);
    var previous = new Gtk.Button.from_icon_name ("go-up-symbolic") { tooltip_text = "Find previous" };
    var next = new Gtk.Button.from_icon_name ("go-down-symbolic") { tooltip_text = "Find next" };
    previous.clicked.connect (() => find_match (false));
    next.clicked.connect (() => find_match (true));
    var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
    row.append (search_entry);
    row.append (previous);
    row.append (next);
    search_bar.child = row;
    search_bar.connect_entry (search_entry);
    return search_bar;
  }

  private void find_match (bool forward) {
    var query = search_entry.text;
    if (query == "")
      return;

    var settings = new GtkSource.SearchSettings () { wrap_around = true };
    int delimiter = query.last_index_of ("/");
    string flags = delimiter > 0 ? query.substring (delimiter + 1) : "";
    if (query.has_prefix ("/") && delimiter > 1 && (flags == "" || flags == "i")) {
      settings.regex_enabled = true;
      settings.case_sensitive = flags != "i";
      query = query.substring (1, delimiter - 1);
    } else {
      settings.case_sensitive = query.down () != query;
    }
    settings.search_text = query;

    var buffer = text_view.buffer;
    Gtk.TextIter start, end;
    buffer.get_bounds (out start, out end);
    var searchable = new GtkSource.Buffer (null);
    searchable.text = buffer.get_text (start, end, true);
    var search = new GtkSource.SearchContext (searchable, settings);
    if (!buffer.get_selection_bounds (out start, out end)) {
      buffer.get_iter_at_mark (out start, buffer.get_insert ());
      end = start;
    }
    Gtk.TextIter origin, match_start, match_end;
    searchable.get_iter_at_offset (out origin, (forward ? end : start).get_offset ());
    bool wrapped;
    bool found = forward
      ? search.forward (origin, out match_start, out match_end, out wrapped)
      : search.backward (origin, out match_start, out match_end, out wrapped);
    if (!found) {
      search_entry.add_css_class ("error");
      return;
    }
    search_entry.remove_css_class ("error");
    buffer.get_iter_at_offset (out start, match_start.get_offset ());
    buffer.get_iter_at_offset (out end, match_end.get_offset ());
    text_view.reveal_match (start, end);
  }
}
