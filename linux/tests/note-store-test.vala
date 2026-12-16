private string fixtures;
private string cases_file;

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
  Test.add_func ("/note-store/legacy-round-trip", test_legacy_note_can_be_edited_and_reopened);
  Test.add_func ("/note-store/missing-and-empty", test_missing_and_empty_note_are_distinct);
  Test.add_func ("/note-store/failed-save-and-retry", test_failed_save_can_be_retried);
  return Test.run ();
}
