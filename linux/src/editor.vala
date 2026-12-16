class Editor : Adw.ApplicationWindow {
  private GtkSource.View text_view;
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

    text_view = new GtkSource.View.with_buffer (buffer);
    text_view.monospace = true;
    text_view.wrap_mode = Gtk.WrapMode.WORD_CHAR;
    text_view.tab_width = 4;
    text_view.left_margin = 20;
    text_view.right_margin = 20;
    text_view.top_margin = 20;
    text_view.bottom_margin = 20;

    var scroll = new Gtk.ScrolledWindow ();
    scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
    scroll.vexpand = true;
    scroll.child = text_view;

    warning = new Gtk.Label (null);
    warning.wrap = true;
    warning.xalign = 0;
    warning.margin_start = warning.margin_end = 20;
    warning.margin_top = warning.margin_bottom = 8;
    warning.visible = false;

    var editor_content = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    editor_content.append (warning);
    editor_content.append (scroll);
    toolbar.content = editor_content;
    content = toolbar;
    set_focus (text_view);

    autosave = new Autosave (store, buffer);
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
      stderr.printf ("Could not save note: %s\n", message);
      warning.label = "Could not save your note. FromScratch will retry after the next edit.";
      if (first_warning)
        warning.announce (warning.label, Gtk.AccessibleAnnouncementPriority.HIGH);
    }
  }
}
