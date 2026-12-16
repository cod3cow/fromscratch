class Editor : Adw.ApplicationWindow {
  private delegate void EditorAction ();
  private FoldingView text_view;
  private EditorSearch search;
  private Gtk.MenuButton menu;
  private Gtk.Popover? jump_popover;
  private Gtk.ShortcutsWindow? shortcuts_window;
  private Adw.ToastOverlay toasts;
  private Adw.Toast? save_toast;
  private Gtk.Label warning;
  private Autosave autosave;
  private WindowPlacement placement;
  private Theme theme;
  private SimpleAction appearance_action;
  private Adw.StyleManager style;
  private Gtk.CssProvider editor_style;
  private double font_scale;
  private bool resolving_appearance;
  private bool closing;

  public Editor (Gtk.Application application, NoteStore store, string initial_note) {
    Object (application: application, title: "FromScratch");
    set_size_request (300, 200);
    placement = new WindowPlacement (this, store.load_window_state ());
    add_css_class ("fromscratch-window");

    var toolbar = new Adw.ToolbarView ();
    toolbar.top_bar_style = Adw.ToolbarStyle.FLAT;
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
    text_view.left_margin = 20;
    text_view.right_margin = 20;
    text_view.restore_folds (store.load_folds ());
    text_view.add_css_class ("fromscratch-note");
    style = Adw.StyleManager.get_default ();
    editor_style = new Gtk.CssProvider ();
    Gtk.StyleContext.add_provider_for_display (get_display (), editor_style, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
    apply_font (store.load_font_scale (), false);

    add_editor_action ("toggle-fold", text_view.toggle_current_fold);
    add_editor_action ("fold-all", text_view.fold_all);
    add_editor_action ("unfold-all", text_view.unfold_all);
    add_editor_action ("find", () => search.show ());
    add_editor_action ("replace", () => search.show (true));
    add_editor_action ("replace-all", () => search.show (true, true));
    add_editor_action ("go-to-line", prompt_for_line);
    add_editor_action ("toggle-appearance", toggle_appearance);
    add_editor_action ("increase-font", () => apply_font (font_scale + 0.1));
    add_editor_action ("decrease-font", () => apply_font (font_scale - 0.1));
    add_editor_action ("reset-font", () => apply_font (1));
    add_editor_action ("save", confirm_autosave);
    add_editor_action ("fullscreen", toggle_fullscreen);
    add_editor_action ("shortcuts", toggle_shortcuts);
    application.set_accels_for_action ("win.toggle-fold", { "<Ctrl>k", "<Ctrl>bracketleft", "<Ctrl>bracketright" });
    application.set_accels_for_action ("win.find", { "<Ctrl>f" });
    application.set_accels_for_action ("win.replace", { "<Ctrl><Shift>f" });
    application.set_accels_for_action ("win.replace-all", { "<Ctrl><Shift>r" });
    application.set_accels_for_action ("win.go-to-line", { "<Ctrl>g" });
    application.set_accels_for_action ("win.toggle-appearance", { "<Ctrl>i" });
    application.set_accels_for_action ("win.increase-font", { "<Ctrl>equal", "<Ctrl>plus" });
    application.set_accels_for_action ("win.decrease-font", { "<Ctrl>minus" });
    application.set_accels_for_action ("win.reset-font", { "<Ctrl>0" });
    application.set_accels_for_action ("win.save", { "<Ctrl>s" });
    application.set_accels_for_action ("win.fullscreen", { "F11" });
    application.set_accels_for_action ("win.shortcuts", { "F1", "<Ctrl>question" });

    theme = store.load_theme ();
    appearance_action = new SimpleAction.stateful ("appearance", VariantType.STRING, new Variant.string (theme.name ()));
    appearance_action.activate.connect ((value) => {
      Theme option = Theme.SYSTEM;
      if (value != null && Theme.parse (value.get_string (), out option))
        apply_appearance (option);
    });
    add_action (appearance_action);
    apply_appearance (theme, false);

    var view_menu = new GLib.Menu ();
    var appearance_menu = new GLib.Menu ();
    appearance_menu.append (_ ("Follow System"), "win.appearance::system");
    appearance_menu.append (_ ("Light"), "win.appearance::light");
    appearance_menu.append (_ ("Dark"), "win.appearance::dark");
    view_menu.append_submenu (_ ("Appearance"), appearance_menu);
    var font_menu = new GLib.Menu ();
    font_menu.append (_ ("Increase Font Size"), "win.increase-font");
    font_menu.append (_ ("Decrease Font Size"), "win.decrease-font");
    font_menu.append (_ ("Reset Font Size"), "win.reset-font");
    view_menu.append_section (null, font_menu);
    view_menu.append (_ ("Fold All"), "win.fold-all");
    view_menu.append (_ ("Unfold All"), "win.unfold-all");
    view_menu.append (_ ("Go to Line…"), "win.go-to-line");
    view_menu.append (_ ("Full Screen"), "win.fullscreen");
    view_menu.append (_ ("Keyboard Shortcuts"), "win.shortcuts");
    var application_menu = new GLib.Menu ();
    application_menu.append (_ ("About FromScratch"), "app.about");
    view_menu.append_section (null, application_menu);
    menu = new Gtk.MenuButton () { icon_name = "open-menu-symbolic", menu_model = view_menu };
    menu.update_property (Gtk.AccessibleProperty.LABEL, _ ("View"), -1);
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
    toasts = new Adw.ToastOverlay () { child = toolbar };
    content = toasts;
    set_focus (text_view);

    autosave = new Autosave (store, text_view);
    autosave.save_finished.connect (show_save_error);
    placement.changed.connect (autosave.window_changed);
    style.notify["dark"].connect (resolved_appearance_changed);
    style.notify["high-contrast"].connect (update_editor_style);
    var escape = new Gtk.EventControllerKey ();
    escape.key_pressed.connect ((key, code, state) => {
      if (key == Gdk.Key.Escape && is_fullscreen () && !search.bar.search_mode_enabled
          && jump_popover == null && shortcuts_window?.visible != true) {
        unfullscreen ();
        return true;
      }
      return false;
    });
    ((Gtk.Widget) this).add_controller (escape);
    notify["is-active"].connect (() => {
      if (!is_active && !closing)
        autosave.flush ();
    });
    unmap.connect (() => {
      if (!closing)
        autosave.flush ();
    });
  }

  private void confirm_autosave () {
    if (closing)
      return;
    autosave.flush ((success) => {
      if (success && !closing) {
        save_toast?.dismiss ();
        save_toast = new Adw.Toast (_ ("Already saved! ;)")) { timeout = 1 };
        toasts.add_toast (save_toast);
      }
    });
  }

  private void toggle_fullscreen () {
    if (is_fullscreen ())
      unfullscreen ();
    else
      fullscreen ();
  }

  private void toggle_shortcuts () {
    if (shortcuts_window == null) {
      var builder = new Gtk.Builder.from_resource ("/eco/schmidt/FromScratch/shortcuts.ui");
      var overview = builder.get_object ("keyboard-shortcuts") as Gtk.ShortcutsWindow;
      overview.transient_for = this;
      overview.destroy_with_parent = true;
      overview.hide_on_close = true;
      var keys = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
      keys.key_pressed.connect ((key, code, state) => {
        if (key == Gdk.Key.F1 || (key == Gdk.Key.question && (state & Gdk.ModifierType.CONTROL_MASK) != 0)) {
          shortcuts_window.close ();
          return true;
        }
        return false;
      });
      ((Gtk.Widget) overview).add_controller (keys);
      shortcuts_window = overview;
    }
    if (shortcuts_window.visible)
      shortcuts_window.close ();
    else
      shortcuts_window.present ();
  }

  public override bool close_request () {
    if (!closing) {
      jump_popover?.popdown ();
      closing = true;
      text_view.editable = false;
      placement.capture (true);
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

  private void apply_font (double value, bool save = true) {
    font_scale = FontScale.normalized (value);
    text_view.top_margin = (int) Math.round (48 * font_scale);
    text_view.bottom_margin = (int) Math.round (64 * font_scale);
    // GTK chooses the stem width from this ratio and the height of the caret.
    Gtk.Settings.get_for_display (get_display ()).gtk_cursor_aspect_ratio = 0.075 / font_scale;
    update_editor_style ();
    if (save)
      autosave.font_changed (font_scale);
  }

  private void update_editor_style () {
    string background = style.dark ? "#1e1e1e" : "#fbfbfb";
    string strong = style.dark ? "#f2f2f2" : "#000000";
    string text = style.high_contrast ? strong : style.dark ? "#d6d6d6" : "#2b2b2b";
    string marker = style.high_contrast ? strong : style.dark ? "#bdbdbd" : "#565656";
    var line = Gdk.RGBA ();
    line.parse (text);
    line.alpha = 0.06f;
    text_view.set_active_line_color (line);

    string css = """
      @define-color fromscratch_bg %s;
      @define-color fromscratch_text %s;
      @define-color fromscratch_strong %s;
      @define-color fromscratch_marker %s;
      .fromscratch-window, .fromscratch-window headerbar,
      .fromscratch-note, .fromscratch-note text {
        background-color: @fromscratch_bg;
        color: @fromscratch_text;
      }
      .fromscratch-window headerbar { box-shadow: none; border-bottom: 0; }
      .fromscratch-note {
        font-family: 'Fira Code', monospace;
        font-size: %spx;
        line-height: 1.25;
        font-feature-settings: "calt";
        caret-color: @accent_bg_color;
      }
      .fromscratch-window button.fromscratch-fold { color: @fromscratch_marker; }
      .fromscratch-window button.fromscratch-fold-widget {
        background-color: alpha(@fromscratch_text, 0.06);
      }
      .fromscratch-window button.fromscratch-fold:hover {
        color: @fromscratch_strong;
        background-color: alpha(@fromscratch_text, 0.12);
      }
      """;
    editor_style.load_from_string (css.printf (background, text, strong, marker, (font_scale * 16).to_string ()));
  }

  private void apply_appearance (Theme value, bool save = true) {
    theme = value;
    resolving_appearance = true;
    switch (value) {
      case Theme.LIGHT: style.color_scheme = Adw.ColorScheme.FORCE_LIGHT; break;
      case Theme.DARK: style.color_scheme = Adw.ColorScheme.FORCE_DARK; break;
      default: style.color_scheme = Adw.ColorScheme.DEFAULT; break;
    }
    resolving_appearance = false;
    update_editor_style ();
    appearance_action.set_state (new Variant.string (theme.name ()));
    if (save)
      autosave.appearance_changed (theme, !style.dark);
  }

  private void toggle_appearance () {
    bool shown = style.dark;
    resolving_appearance = true;
    style.color_scheme = Adw.ColorScheme.DEFAULT;
    apply_appearance (Theme.toggle (shown, style.dark));
  }

  private void resolved_appearance_changed () {
    if (resolving_appearance)
      return;
    update_editor_style ();
    if (theme == Theme.SYSTEM)
      autosave.appearance_changed (theme, !style.dark);
  }

  private void show_save_error (string? message) {
    bool first_warning = !warning.visible;
    warning.visible = message != null;
    if (message != null) {
      stderr.printf ("Could not save changes: %s\n", message);
      warning.label = _ ("Could not save your changes. FromScratch will retry after the next edit.");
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
      placeholder_text = _ ("Line, line:column, offset or %")
    };
    input.update_property (Gtk.AccessibleProperty.LABEL, _ ("Go to Line"), -1);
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
