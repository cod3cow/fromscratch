class Editor : Adw.ApplicationWindow {
  private delegate void EditorAction ();
  private FoldingView text_view;
  private EditorSearch search;
  private Gtk.MenuButton menu;
  private Gtk.Popover? jump_popover;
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
    add_editor_action ("find", () => search.show ());
    add_editor_action ("replace", () => search.show (true));
    add_editor_action ("replace-all", () => search.show (true, true));
    add_editor_action ("go-to-line", prompt_for_line);
    application.set_accels_for_action ("win.toggle-fold", { "<Ctrl>k", "<Ctrl>bracketleft", "<Ctrl>bracketright" });
    application.set_accels_for_action ("win.find", { "<Ctrl>f" });
    application.set_accels_for_action ("win.replace", { "<Ctrl><Shift>f" });
    application.set_accels_for_action ("win.replace-all", { "<Ctrl><Shift>r" });
    application.set_accels_for_action ("win.go-to-line", { "<Ctrl>g" });

    var view_menu = new GLib.Menu ();
    view_menu.append ("Fold All", "win.fold-all");
    view_menu.append ("Unfold All", "win.unfold-all");
    view_menu.append ("Go to Line…", "win.go-to-line");
    menu = new Gtk.MenuButton () { icon_name = "open-menu-symbolic", menu_model = view_menu };
    menu.update_property (Gtk.AccessibleProperty.LABEL, "View", -1);
    header.pack_end (menu);

    var scroll = new Gtk.ScrolledWindow ();
    scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
    scroll.vexpand = true;
    scroll.child = text_view;
    var overlay = new Gtk.Overlay () { child = scroll, vexpand = true };
    text_view.attach_controls (overlay);
    search = new EditorSearch (text_view, overlay);

    warning = new Gtk.Label (null);
    warning.wrap = true;
    warning.xalign = 0;
    warning.margin_start = warning.margin_end = 20;
    warning.margin_top = warning.margin_bottom = 8;
    warning.visible = false;

    var editor_content = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    editor_content.append (search.bar);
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
      jump_popover?.popdown ();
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

  private void prompt_for_line () {
    if (jump_popover != null)
      return;
    var position = text_view.cursor_position ();
    var input = new Gtk.Entry () {
      text = "%d:%d".printf (position.line + 1, position.column),
      placeholder_text = "Line, line:column, offset or %"
    };
    input.update_property (Gtk.AccessibleProperty.LABEL, "Go to Line", -1);
    var popover = new Gtk.Popover () { child = input };
    jump_popover = popover;
    popover.set_parent (menu);
    popover.closed.connect (close_jump_popover);
    input.changed.connect (() => input.remove_css_class ("error"));
    input.activate.connect (() => {
      if (text_view.jump_to (input.text))
        jump_popover?.popdown ();
      else
        input.add_css_class ("error");
    });
    popover.popup ();
    input.grab_focus ();
    input.select_region (0, -1);
  }

  private void close_jump_popover () {
    var popover = jump_popover;
    jump_popover = null;
    popover?.unparent ();
    text_view.grab_focus ();
  }
}
