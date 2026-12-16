// Only the immutable snapshot crosses from the GTK thread to the writer.
class Autosave : Object {
  public delegate void SaveCompletion (bool success);
  public signal void save_finished (string? error_message);

  private NoteStore store;
  private Gtk.TextBuffer buffer;
  private FoldingView view;
  private uint timer;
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
    if (writing) {
      flush_requested = true;
      return;
    }
    if (!dirty && !folds_dirty) {
      finish (true);
      return;
    }

    Gtk.TextIter start, end;
    buffer.get_bounds (out start, out end);
    var snapshot = dirty ? buffer.get_text (start, end, true) : null;
    bool save_folds = folds_dirty;
    var positions = save_folds ? view.fold_positions () : new FoldPosition[0];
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
      Idle.add (() => {
        did_write (error_message, snapshot != null, save_folds);
        return Source.REMOVE;
      });
      return null;
    });
  }

  private void did_write (string? error_message, bool wrote_note, bool wrote_folds) {
    writing = false;
    if (error_message != null) {
      dirty = dirty || wrote_note;
      folds_dirty = folds_dirty || wrote_folds;
    }
    save_finished (error_message);

    if (flush_requested || (error_message == null && completion != null && (dirty || folds_dirty))) {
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
