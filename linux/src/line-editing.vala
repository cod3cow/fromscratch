class LineEditing {
  public enum Command { CHECKBOX, DELETE, MOVE_UP, MOVE_DOWN }

  private struct Edit {
    int start;
    int end;
    string text;
  }

  public static void apply (Gtk.TextBuffer buffer, FoldDocument doc, Command command) {
    Gtk.TextIter anchor, caret;
    buffer.get_iter_at_mark (out anchor, buffer.get_selection_bound ());
    buffer.get_iter_at_mark (out caret, buffer.get_insert ());
    bool forward = caret.compare (anchor) >= 0;
    int start = forward ? anchor.get_offset () : caret.get_offset ();
    int end = forward ? caret.get_offset () : anchor.get_offset ();
    var from = doc.position_at (buffer, start);
    var through = doc.position_at (buffer, end);

    if (command == Command.MOVE_UP || command == Command.MOVE_DOWN) {
      int delta = command == Command.MOVE_UP ? -1 : 1;
      int last = start != end && through.column == 0 ? through.line - 1 : through.line;
      move (buffer, doc, from, through, int.max (from.line, last), delta, forward);
      return;
    }

    Edit[] edits = {};
    if (command == Command.CHECKBOX) {
      for (int line = from.line; line <= through.line; line++)
        edits += checkbox_edit (buffer, doc, line);
    } else {
      int past = through.line + 1 < doc.line_count ? doc.line_start (through.line + 1) : doc.line_end (through.line);
      int first = doc.line_start (from.line);
      if (first == past)
        return;
      bool joins_cr_and_lf = first > 0 && past < buffer.get_char_count ()
        && slice (buffer, first - 1, first) == "\r" && slice (buffer, past, past + 1) == "\n";
      Edit deletion = { first, past, joins_cr_and_lf ? "\r" : "" };
      edits += deletion;
    }
    bool deleting = command == Command.DELETE;
    int new_start = map_offset (start, edits, start != end && from.column == 0, deleting);
    int new_end = map_offset (end, edits, false, deleting);
    buffer.begin_user_action ();
    for (int i = edits.length - 1; i >= 0; i--)
      replace (buffer, edits[i]);
    select_offsets (buffer, new_start, new_end, forward);
    buffer.end_user_action ();
  }

  private static Edit checkbox_edit (Gtk.TextBuffer buffer, FoldDocument doc, int line) {
    Gtk.TextIter prefix, end;
    buffer.get_iter_at_offset (out prefix, doc.line_start (line));
    buffer.get_iter_at_offset (out end, doc.line_end (line));
    while (prefix.compare (end) < 0 && FoldDocument.is_indent_space (prefix.get_char ()))
      prefix.forward_char ();
    var body = buffer.get_text (prefix, end, true);
    int offset = prefix.get_offset ();
    if (body.has_prefix ("[✓] ") || body.has_prefix ("[ ] ")) {
      Edit edit = { offset + 1, offset + 2, body.has_prefix ("[✓] ") ? " " : "✓" };
      return edit;
    }
    Edit edit = { offset, offset, "[ ] " };
    return edit;
  }

  private static void move (Gtk.TextBuffer buffer, FoldDocument doc, FoldPosition from,
                            FoldPosition through, int last, int delta, bool forward) {
    if ((delta < 0 && from.line == 0) || (delta > 0 && last + 1 == doc.line_count))
      return;

    int first = from.line + int.min (0, delta);
    int end = last + int.max (0, delta);
    int edit_end = doc.line_end (end);
    bool previous_was_cr = first > 0 && line_break (buffer, doc, first - 1) == "\r";
    var replacement = new StringBuilder ();
    for (int line = first; line <= end; line++) {
      int source = delta < 0 ? (line == end ? first : line + 1) : (line == first ? end : line - 1);
      var body = slice (buffer, doc.line_start (source), doc.line_end (source));
      replacement.append (body);
      var separator = line_break (buffer, doc, line);
      // A blank line between a lone CR and LF must remain a separate line.
      bool joins_cr_and_lf = body == "" && previous_was_cr && separator == "\n";
      if (line < end)
        replacement.append (joins_cr_and_lf ? "\r\n" : separator);
      else if (joins_cr_and_lf) {
        replacement.append ("\r\n");
        edit_end = doc.line_start (line + 1);
      }
      previous_was_cr = separator == "\r";
    }

    buffer.begin_user_action ();
    Edit edit = { doc.line_start (first), edit_end, replacement.str };
    replace (buffer, edit);
    var result = new FoldDocument (buffer);
    from.line += delta;
    through.line += delta;
    var start = result.iter_at (buffer, from);
    Gtk.TextIter finish;
    if (through.line >= result.line_count)
      buffer.get_end_iter (out finish);
    else
      finish = result.iter_at (buffer, through);
    buffer.select_range (forward ? finish : start, forward ? start : finish);
    buffer.end_user_action ();
  }

  private static string line_break (Gtk.TextBuffer buffer, FoldDocument doc, int line) {
    if (line + 1 == doc.line_count)
      return "";
    return slice (buffer, doc.line_end (line), doc.line_start (line + 1));
  }

  private static string slice (Gtk.TextBuffer buffer, int first, int past) {
    Gtk.TextIter start, end;
    buffer.get_iter_at_offset (out start, first);
    buffer.get_iter_at_offset (out end, past);
    return buffer.get_text (start, end, true);
  }

  private static void replace (Gtk.TextBuffer buffer, Edit edit) {
    Gtk.TextIter start, end;
    buffer.get_iter_at_offset (out start, edit.start);
    if (edit.start != edit.end) {
      buffer.get_iter_at_offset (out end, edit.end);
      buffer.delete (ref start, ref end);
    }
    if (edit.text != "")
      buffer.insert (ref start, edit.text, -1);
  }

  private static int map_offset (int offset, Edit[] edits, bool before_insertion, bool deleting) {
    int delta = 0;
    foreach (var edit in edits) {
      if (offset < edit.start || (before_insertion && offset == edit.start))
        break;
      int inserted = (int) edit.text.char_count ();
      if (offset <= edit.end)
        return edit.start + delta + (deleting ? 0 : inserted);
      delta += inserted - (edit.end - edit.start);
    }
    return offset + delta;
  }

  private static void select_offsets (Gtk.TextBuffer buffer, int first, int past, bool forward) {
    Gtk.TextIter start, end;
    buffer.get_iter_at_offset (out start, first);
    buffer.get_iter_at_offset (out end, past);
    buffer.select_range (forward ? end : start, forward ? start : end);
  }
}
