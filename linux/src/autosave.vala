// Only the immutable snapshot crosses from the GTK thread to the writer.
class Autosave : Object {
  public delegate void SaveCompletion (bool success);
  public signal void save_finished (string? error_message);

  private class Settings : Object {
    public double? font_scale;
    public Theme? theme;
    public bool light;
    public WindowState? window_state;

    public bool pending {
      get { return font_scale != null || theme != null || window_state != null; }
    }

    public Settings save (NoteStore store, out string? message) {
      var failed = new Settings ();
      message = null;
      try {
        if (font_scale != null)
          store.save_font_scale (font_scale);
      } catch (Error error) {
        failed.font_scale = font_scale;
        message = error.message;
      }
      try {
        if (theme != null)
          store.save_appearance (theme, light);
      } catch (Error error) {
        failed.theme = theme;
        failed.light = light;
        message = message ?? error.message;
      }
      try {
        if (window_state != null)
          store.save_window_state (window_state);
      } catch (Error error) {
        failed.window_state = window_state;
        message = message ?? error.message;
      }
      return failed;
    }

    public void retry (Settings failed) {
      if (font_scale == null)
        font_scale = failed.font_scale;
      if (theme == null) {
        theme = failed.theme;
        light = failed.light;
      }
      if (window_state == null)
        window_state = failed.window_state;
    }
  }

  private NoteStore store;
  private Gtk.TextBuffer buffer;
  private FoldingView view;
  private uint timer;
  private uint window_timer;
  private Settings settings = new Settings ();
  private bool dirty;
  private bool folds_dirty;
  private bool writing;
  private bool flush_requested;
  private SaveCompletion? completion;

  public Autosave (NoteStore store, FoldingView view) {
    this.store = store;
    this.view = view;
    this.buffer = view.buffer;
    buffer.changed.connect (note_changed);
    view.folds_changed.connect (folds_changed);
  }

  public void font_changed (double scale) {
    settings.font_scale = scale;
    flush ();
  }

  public void appearance_changed (Theme theme, bool light) {
    settings.theme = theme;
    settings.light = light;
    flush ();
  }

  public void window_changed (WindowState state) {
    settings.window_state = state;
    if (window_timer != 0)
      Source.remove (window_timer);
    window_timer = Timeout.add (250, () => {
      window_timer = 0;
      flush ();
      return Source.REMOVE;
    });
  }

  private void note_changed () {
    dirty = true;
    folds_changed ();
  }

  private void folds_changed () {
    folds_dirty = true;
    if (timer != 0)
      Source.remove (timer);
    timer = Timeout.add (300, () => {
      timer = 0;
      flush ();
      return Source.REMOVE;
    });
  }

  public void flush (owned SaveCompletion? on_completion = null) {
    if (on_completion != null)
      completion = (owned) on_completion;
    if (timer != 0) {
      Source.remove (timer);
      timer = 0;
    }
    if (window_timer != 0) {
      Source.remove (window_timer);
      window_timer = 0;
    }
    if (writing) {
      flush_requested = true;
      return;
    }
    if (!dirty && !folds_dirty && !settings.pending) {
      finish (true);
      return;
    }

    Gtk.TextIter start, end;
    buffer.get_bounds (out start, out end);
    var snapshot = dirty ? buffer.get_text (start, end, true) : null;
    bool save_folds = folds_dirty;
    var positions = save_folds ? view.fold_positions () : new FoldPosition[0];
    var setting_snapshot = settings;
    settings = new Settings ();
    dirty = false;
    folds_dirty = false;
    writing = true;
    new Thread<void*> ("fromscratch-save", () => {
      string? error_message = null;
      try {
        if (snapshot != null)
          store.save (snapshot);
        if (save_folds)
          store.save_folds (positions);
      } catch (Error error) {
        error_message = error.message;
      }
      string? settings_error;
      var failed = setting_snapshot.save (store, out settings_error);
      Idle.add (() => {
        did_write (error_message, snapshot != null, save_folds, failed, settings_error);
        return Source.REMOVE;
      });
      return null;
    });
  }

  private void did_write (string? error_message, bool wrote_note, bool wrote_folds,
                          Settings failed_settings, string? settings_error) {
    writing = false;
    bool newer_changes = dirty || folds_dirty || settings.pending;
    if (error_message != null) {
      dirty = dirty || wrote_note;
      folds_dirty = folds_dirty || wrote_folds;
    }
    settings.retry (failed_settings);
    save_finished (error_message ?? settings_error);

    if (flush_requested || (error_message == null && completion != null && newer_changes)) {
      flush_requested = false;
      flush ();
    } else {
      finish (error_message == null);
    }
  }

  private void finish (bool success) {
    var callback = (owned) completion;
    if (callback != null)
      callback (success);
  }
}
