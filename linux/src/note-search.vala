struct SearchMatch {
  public int start;
  public int end;
}

class NoteSearch : Object {
  private struct Edit {
    int start;
    int end;
    string? text;
  }

  private Gtk.TextBuffer note;
  private GtkSource.Buffer searchable;
  private GtkSource.SearchSettings settings;
  private GtkSource.SearchContext context;
  private string? query;
  private bool stale = true;

  public NoteSearch (Gtk.TextBuffer note) {
    this.note = note;
    searchable = new GtkSource.Buffer (null) { implicit_trailing_newline = false, enable_undo = false };
    settings = new GtkSource.SearchSettings ();
    context = new GtkSource.SearchContext (searchable, settings) { highlight = false };
    note.changed.connect (() => { stale = true; });
  }

  public bool prepare (string input) {
    if (input != query) {
      query = input;
      configure (input);
    }
    if (settings.search_text == null)
      return false;
    if (stale) {
      Gtk.TextIter start, end;
      note.get_bounds (out start, out end);
      searchable.text = note.get_text (start, end, true);
      stale = false;
    }
    return true;
  }

  public bool find (int origin, bool forward, bool wrap, out SearchMatch match) {
    if (find_from (origin, forward, out match))
      return true;
    return wrap && find_from (forward ? 0 : searchable.get_char_count (), forward, out match);
  }

  private bool find_from (int offset, bool forward, out SearchMatch match) {
    match = { 0, 0 };
    Gtk.TextIter from, start, end;
    searchable.get_iter_at_offset (out from, offset);
    bool wrapped;
    bool found = forward
      ? context.forward (from, out start, out end, out wrapped)
      : context.backward (from, out start, out end, out wrapped);
    if (found)
      match = { start.get_offset (), end.get_offset () };
    return found;
  }

  public uint replace (SearchMatch? match, string input) throws Error {
    string replacement = replacement_text (input, settings.regex_enabled);
    Edit[] edits = {};
    // Record GTK's exact edits on the fully visible buffer before touching the note.
    ulong deletion = searchable.delete_range.connect ((start, end) => {
      Edit edit = { start.get_offset (), end.get_offset (), null };
      edits += edit;
    });
    ulong insertion = searchable.insert_text.connect ((ref location, text, length) => {
      Edit edit = { location.get_offset (), location.get_offset (), text.substring (0, length) };
      edits += edit;
    });
    uint count = 0;
    try {
      if (match != null) {
        Gtk.TextIter start, end;
        searchable.get_iter_at_offset (out start, match.start);
        searchable.get_iter_at_offset (out end, match.end);
        if (context.replace (start, end, replacement, -1))
          count = 1;
      } else {
        count = context.replace_all (replacement, -1);
      }
    } finally {
      SignalHandler.disconnect (searchable, deletion);
      SignalHandler.disconnect (searchable, insertion);
      stale = stale || edits.length > 0;
    }

    if (count > 0) {
      note.begin_user_action ();
      foreach (var edit in edits) {
        Gtk.TextIter start, end;
        note.get_iter_at_offset (out start, edit.start);
        if (edit.text != null) {
          note.insert (ref start, edit.text, -1);
        } else {
          note.get_iter_at_offset (out end, edit.end);
          note.delete (ref start, ref end);
        }
      }
      note.end_user_action ();
    }
    return count;
  }

  private void configure (string input) {
    int delimiter = input.last_index_of ("/");
    var flags = delimiter > 0 ? input.substring (delimiter + 1) : "";
    bool delimited = input.has_prefix ("/") && delimiter > 0 && Regex.match_simple ("^[a-z]*$", flags);
    if (delimited) {
      var pattern = input.substring (1, delimiter - 1);
      bool ignore_case = flags.contains ("i");
      try {
        var regex = new Regex (pattern, ignore_case ? RegexCompileFlags.CASELESS : 0);
        settings.regex_enabled = true;
        settings.case_sensitive = !ignore_case;
        settings.search_text = regex.match ("") ? null : pattern;
        return;
      } catch (RegexError error) {
        // CodeMirror treated an invalid regular expression as a literal query.
      }
    }
    string literal = delimited ? input : unescape (input);
    settings.regex_enabled = false;
    settings.case_sensitive = literal.down () != literal;
    settings.search_text = literal == "" ? null : literal;
  }

  private static string replacement_text (string input, bool regex) {
    var text = unescape (input);
    if (!regex)
      return text;

    var replacement = new StringBuilder ();
    for (int i = 0; i < text.length; i++) {
      char c = text[i];
      if (c == '\\') {
        replacement.append ("\\\\");
      } else if (c == '$' && text[i + 1].isdigit ()) {
        replacement.append ("\\g<").append_c (text[++i]).append_c ('>');
      } else {
        replacement.append_c (c);
      }
    }
    return replacement.str;
  }

  private static string unescape (string input) {
    var text = new StringBuilder ();
    for (int i = 0; i < input.length; i++) {
      char c = input[i];
      if (c == '\\') {
        switch (input[i + 1]) {
          case 'n': text.append_c ('\n'); i++; continue;
          case 'r': text.append_c ('\r'); i++; continue;
          case 't': text.append_c ('\t'); i++; continue;
          case '\\': text.append_c ('\\'); i++; continue;
        }
      }
      text.append_c (c);
    }
    return text.str;
  }
}
