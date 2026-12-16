// Only the immutable snapshot crosses from the GTK thread to the writer.
class Autosave : Object {
  public delegate void SaveCompletion (bool success);
  public signal void save_finished (string? error_message);

  private NoteStore store;
  private Gtk.TextBuffer buffer;
  private uint timer;
  private bool dirty;
  private bool writing;
  private bool flush_requested;
  private SaveCompletion? completion;

  public Autosave (NoteStore store, Gtk.TextBuffer buffer) {
    this.store = store;
    this.buffer = buffer;
    buffer.changed.connect (note_changed);
  }

  private void note_changed () {
    dirty = true;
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
    if (!dirty) {
      finish (true);
      return;
    }

    dirty = false;
    writing = true;
    Gtk.TextIter start, end;
    buffer.get_bounds (out start, out end);
    var snapshot = buffer.get_text (start, end, true);
    new Thread<void*> ("fromscratch-save", () => {
      string? error_message = null;
      try {
        store.save (snapshot);
      } catch (Error error) {
        error_message = error.message;
      }
      Idle.add (() => {
        did_write (error_message);
        return Source.REMOVE;
      });
      return null;
    });
  }

  private void did_write (string? error_message) {
    writing = false;
    if (error_message != null)
      dirty = true;
    save_finished (error_message);

    if (flush_requested) {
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
