private string fixtures;
private string cases_file;

private void test_settings_from_shared_data_directories () {
  string[] names = { "fontSize", "lightTheme", "theme", "windowstate" };
  try {
    var parser = new Json.Parser ();
    parser.load_from_file (cases_file);
    var examples = parser.get_root ().get_object ().get_object_member ("dataDirectories").get_array_member ("cases");
    foreach (unowned Json.Node entry in examples.get_elements ()) {
      var item = entry.get_object ();
      var name = item.get_string_member ("dir");
      var directory = DirUtils.make_tmp ("fromscratch-settings-XXXXXX");
      try {
        foreach (var key in names) {
          var path = Path.build_filename (fixtures, name, key);
          if (FileUtils.test (path, FileTest.EXISTS)) {
            string value;
            FileUtils.get_contents (path, out value);
            FileUtils.set_contents (Path.build_filename (directory, key), value);
          }
        }
        var store = new NoteStore (directory);
        assert (store.load_font_scale () == item.get_double_member ("fontSize"));
        assert (store.load_theme ().name () == item.get_string_member ("theme"));
        var expected = item.get_member ("window");
        var actual = store.load_window_state ();
        if (expected.is_null ()) {
          assert (actual == null);
        } else {
          var frame = expected.get_object ();
          assert (actual != null);
          assert (actual.x == frame.get_int_member ("x") && actual.y == frame.get_int_member ("y"));
          assert (actual.width == frame.get_int_member ("width") && actual.height == frame.get_int_member ("height"));
          assert (actual.maximized == frame.get_boolean_member ("maximized"));
        }
      } finally {
        foreach (var key in names)
          FileUtils.remove (Path.build_filename (directory, key));
        FileUtils.remove (Path.build_filename (directory, ".lock"));
        DirUtils.remove (directory);
      }
    }
    assert (FontScale.normalized (0.1) == 0.5);
    assert (FontScale.normalized (2.51) == 2.5);
    assert (Theme.toggle (true, true) == Theme.LIGHT && Theme.toggle (false, true) == Theme.SYSTEM);
  } catch (Error error) {
    Test.fail_printf ("%s", error.message);
  }
}

private string full_text (Gtk.TextBuffer buffer) {
  Gtk.TextIter start, end;
  buffer.get_bounds (out start, out end);
  return buffer.get_text (start, end, true);
}

private void test_search_replace_preserves_hidden_text_and_groups_undo () {
  const string original = "Title\n\t📌 Item 12\n\tItem 34\nfooter";
  try {
    var buffer = new GtkSource.Buffer (null);
    buffer.enable_undo = false;
    buffer.text = original;
    buffer.enable_undo = true;
    Gtk.TextIter from, to;
    buffer.get_iter_at_line (out from, 1);
    buffer.get_iter_at_line (out to, 3);
    var hidden = new Gtk.TextTag ("folded") { invisible = true };
    buffer.tag_table.add (hidden);
    buffer.apply_tag (hidden, from, to);

    var search = new NoteSearch (buffer);
    assert (search.prepare ("/(item) ([0-9]+)/i"));
    SearchMatch first;
    assert (search.find (0, true, false, out first));
    assert (search.replace (first, "$1 #$2") == 1);
    assert (full_text (buffer) == "Title\n\t📌 Item #12\n\tItem 34\nfooter");
    buffer.undo ();
    assert (full_text (buffer) == original);
    assert (search.prepare ("/(item) ([0-9]+)/i"));
    assert (search.replace (null, "$2 $1") == 2);
    assert (full_text (buffer) == "Title\n\t📌 12 Item\n\t34 Item\nfooter");
    buffer.undo ();
    assert (full_text (buffer) == original);
  } catch (Error error) {
    Test.fail_printf ("%s", error.message);
  }
}

private void test_shared_jump_cases () {
  try {
    var parser = new Json.Parser ();
    parser.load_from_file (cases_file);
    var fixture = parser.get_root ().get_object ().get_object_member ("jumpToLine");
    var cursor = fixture.get_object_member ("cursor");
    FoldPosition current = { (int) cursor.get_int_member ("line"), (int) cursor.get_int_member ("ch") };
    foreach (unowned Json.Node example in fixture.get_array_member ("cases").get_elements ()) {
      var item = example.get_object ();
      FoldPosition target;
      bool valid = JumpToLine.parse (item.get_string_member ("input"), current, (int) fixture.get_int_member ("lineCount"), out target);
      var line = item.get_member ("line");
      assert (valid == !line.is_null ());
      if (valid) {
        var column = item.get_member ("ch");
        assert (target.line == line.get_int ());
        assert (target.column == (column.get_value_type () == typeof (int64) ? column.get_int () : current.column));
      }
    }
  } catch (Error error) {
    Test.fail_printf ("%s", error.message);
  }
}

private Gtk.TextBuffer fixture_buffer (Json.Array lines) {
  var note = new StringBuilder ();
  for (uint i = 0; i < lines.get_length (); i++) {
    if (i > 0)
      note.append_c ('\n');
    note.append (lines.get_string_element (i));
  }
  var buffer = new Gtk.TextBuffer (null);
  buffer.text = note.str;
  return buffer;
}

private void test_shared_checkbox_cases () {
  try {
    var parser = new Json.Parser ();
    parser.load_from_file (cases_file);
    var fixture = parser.get_root ().get_object ().get_object_member ("checkboxToggle");
    foreach (unowned Json.Node entry in fixture.get_array_member ("cases").get_elements ()) {
      var example = entry.get_object ();
      var buffer = fixture_buffer (example.get_array_member ("lines"));
      var expected = fixture_buffer (example.get_array_member ("result"));
      var selection = example.get_array_member ("selection");
      var doc = new FoldDocument (buffer);
      Gtk.TextIter start, end;
      buffer.get_iter_at_offset (out start, doc.line_start ((int) selection.get_int_element (0)));
      buffer.get_iter_at_offset (out end, doc.line_start ((int) selection.get_int_element (1)));
      buffer.select_range (end, start);
      LineEditing.apply (buffer, doc, LineEditing.Command.CHECKBOX);
      assert (full_text (buffer) == full_text (expected));
    }
  } catch (Error error) {
    Test.fail_printf ("%s", error.message);
  }
}

private void test_line_operations_keep_selection_and_delimiters () {
  var buffer = new Gtk.TextBuffer (null);
  buffer.enable_undo = false;
  buffer.text = "📌 top\r\nchild\nlast";
  buffer.enable_undo = true;
  var doc = new FoldDocument (buffer);
  Gtk.TextIter anchor, caret;
  buffer.get_iter_at_offset (out anchor, doc.line_start (1));
  buffer.get_iter_at_offset (out caret, doc.line_start (2));
  buffer.select_range (caret, anchor);
  LineEditing.apply (buffer, doc, LineEditing.Command.MOVE_UP);
  assert (full_text (buffer) == "child\r\n📌 top\nlast");
  assert (buffer.get_selection_bounds (out anchor, out caret));
  assert (buffer.get_text (anchor, caret, true) == "child\r\n");
  buffer.undo ();
  assert (full_text (buffer) == "📌 top\r\nchild\nlast");
  buffer.get_end_iter (out caret);
  buffer.place_cursor (caret);
  LineEditing.apply (buffer, new FoldDocument (buffer), LineEditing.Command.DELETE);
  assert (full_text (buffer) == "📌 top\r\nchild\n");

  buffer.text = "top\rfoo\n";
  buffer.get_iter_at_offset (out caret, 4);
  buffer.place_cursor (caret);
  LineEditing.apply (buffer, new FoldDocument (buffer), LineEditing.Command.MOVE_DOWN);
  assert (full_text (buffer) == "top\r\r\nfoo");
  buffer.get_iter_at_mark (out caret, buffer.get_insert ());
  assert (caret.get_offset () == 6);

  buffer.text = "top\rfoo\n\nlast";
  buffer.get_iter_at_offset (out caret, 4);
  buffer.place_cursor (caret);
  LineEditing.apply (buffer, new FoldDocument (buffer), LineEditing.Command.DELETE);
  assert (full_text (buffer) == "top\r\r\nlast");
  buffer.get_iter_at_mark (out caret, buffer.get_insert ());
  assert (caret.get_offset () == 4);
}

private void test_shared_folding_cases () {
  try {
    var parser = new Json.Parser ();
    parser.load_from_file (cases_file);
    var root = parser.get_root ().get_object ();
    var ranges = root.get_object_member ("foldRanges").get_array_member ("cases");
    foreach (unowned Json.Node example in ranges.get_elements ()) {
      var item = example.get_object ();
      var doc = new FoldDocument (fixture_buffer (item.get_array_member ("lines")));
      var expected = item.get_array_member ("folds");
      uint matched = 0;
      for (int line = 0; line < doc.line_count; line++) {
        var block = doc.block_at (line);
        if (block != null) {
          assert (matched < expected.get_length ());
          var pair = expected.get_object_element (matched++);
          assert (block.line == pair.get_int_member ("start"));
          assert (block.last_line == pair.get_int_member ("end"));
        }
      }
      assert (matched == expected.get_length ());
    }

    var toggles = root.get_object_member ("foldToggleTarget");
    var buffer = fixture_buffer (toggles.get_array_member ("lines"));
    var doc = new FoldDocument (buffer);
    foreach (unowned Json.Node example in toggles.get_array_member ("cases").get_elements ()) {
      var item = example.get_object ();
      var folded = new HashTable<int, Gtk.TextMark> (direct_hash, direct_equal);
      foreach (unowned Json.Node line in item.get_array_member ("folded").get_elements ())
        folded.insert ((int) line.get_int (), buffer.get_insert ());
      assert (doc.toggle_target ((int) item.get_int_member ("cursorLine"), folded) == item.get_int_member ("target"));
    }
    buffer.text = "📌 root\r\n\tchild\r\nnext";
    doc = new FoldDocument (buffer);
    assert (FoldDocument.utf16_column (buffer, doc.block_at (0)) == 7);
    assert (doc.toggle_target (2, new HashTable<int, Gtk.TextMark> (direct_hash, direct_equal)) == -1);
    buffer.text = "a\u2029b\n\tchild";
    doc = new FoldDocument (buffer);
    assert (FoldDocument.utf16_column (buffer, doc.block_at (0)) == 3);
  } catch (Error error) {
    Test.fail_printf ("%s", error.message);
  }
}

private void check_round_trip (string fixture_name) {
  try {
    var directory = DirUtils.make_tmp ("fromscratch-test-XXXXXX");
    var content_path = Path.build_filename (directory, "content.txt");
    var theme_path = Path.build_filename (directory, "lightTheme");
    try {
      string original, theme;
      FileUtils.get_contents (Path.build_filename (fixtures, fixture_name, "content.txt"), out original);
      FileUtils.get_contents (Path.build_filename (fixtures, fixture_name, "lightTheme"), out theme);
      FileUtils.set_contents (content_path, original);
      FileUtils.set_contents (theme_path, theme);

      var edited = original + "\n\t[✓] Grüße 👩‍💻";
      {
        var store = new NoteStore (directory);
        assert (store.load () == original);
        store.save (edited);
      }
      var reopened = new NoteStore (directory);
      assert (reopened.load () == edited);
      string written, saved_theme;
      FileUtils.get_contents (content_path, out written);
      FileUtils.get_contents (theme_path, out saved_theme);
      assert (written == edited);
      assert (saved_theme == theme);
    } finally {
      FileUtils.remove (content_path);
      FileUtils.remove (theme_path);
      FileUtils.remove (Path.build_filename (directory, ".lock"));
      DirUtils.remove (directory);
    }
  } catch (Error error) {
    Test.fail_printf ("%s", error.message);
  }
}

private void test_legacy_note_can_be_edited_and_reopened () {
  check_round_trip ("v1.4.3-light");
  check_round_trip ("v1.6.0-dark");
}

private void test_missing_and_empty_note_are_distinct () {
  try {
    var directory = DirUtils.make_tmp ("fromscratch-test-XXXXXX");
    try {
      var store = new NoteStore (directory);
      assert (store.load () == null);
      store.save ("");
      assert (store.load () == "");
    } finally {
      FileUtils.remove (Path.build_filename (directory, "content.txt"));
      FileUtils.remove (Path.build_filename (directory, ".lock"));
      DirUtils.remove (directory);
    }
  } catch (Error error) {
    Test.fail_printf ("%s", error.message);
  }
}

private void test_failed_save_can_be_retried () {
  try {
    var directory = DirUtils.make_tmp ("fromscratch-test-XXXXXX");
    var temporary = Path.build_filename (directory, "content.txt.tmp");
    try {
      var store = new NoteStore (directory);
      store.save ("original");
      assert (DirUtils.create (temporary, 0700) == 0);
      bool failed = false;
      try {
        store.save ("changed");
      } catch (Error error) {
        failed = true;
      }
      assert (failed);
      assert (store.load () == "original");
      assert (DirUtils.remove (temporary) == 0);
      store.save ("changed");
      assert (store.load () == "changed");
    } finally {
      DirUtils.remove (temporary);
      FileUtils.remove (Path.build_filename (directory, "content.txt"));
      FileUtils.remove (Path.build_filename (directory, ".lock"));
      DirUtils.remove (directory);
    }
  } catch (Error error) {
    Test.fail_printf ("%s", error.message);
  }
}

int main (string[] args) {
  Test.init (ref args);
  fixtures = args[1];
  cases_file = args[2];
  Test.add_func ("/folding/shared-cases", test_shared_folding_cases);
  Test.add_func ("/navigation/shared-jump-cases", test_shared_jump_cases);
  Test.add_func ("/settings/shared-data-directories", test_settings_from_shared_data_directories);
  Test.add_func ("/search/replace-hidden-and-undo", test_search_replace_preserves_hidden_text_and_groups_undo);
  Test.add_func ("/editing/shared-checkbox-cases", test_shared_checkbox_cases);
  Test.add_func ("/editing/move-and-delete-lines", test_line_operations_keep_selection_and_delimiters);
  Test.add_func ("/note-store/legacy-round-trip", test_legacy_note_can_be_edited_and_reopened);
  Test.add_func ("/note-store/missing-and-empty", test_missing_and_empty_note_are_distinct);
  Test.add_func ("/note-store/failed-save-and-retry", test_failed_save_can_be_retried);
  return Test.run ();
}
