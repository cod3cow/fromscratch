[CCode (cname = "flock", cheader_filename = "sys/file.h")]
private extern int flock (int descriptor, int operation);

[CCode (cname = "LOCK_EX", cheader_filename = "sys/file.h")]
private extern const int LOCK_EX;

[CCode (cname = "LOCK_NB", cheader_filename = "sys/file.h")]
private extern const int LOCK_NB;

errordomain NoteStoreError {
  IN_USE,
  IO,
  INVALID_CONTENT
}

class NoteStore : Object {
  private string content_path;
  private string folds_path;
  private int lock_descriptor = -1;

  public NoteStore (string directory) throws Error {
    if (DirUtils.create_with_parents (directory, 0700) != 0)
      throw new NoteStoreError.IO ("%s", Posix.strerror (Posix.errno));

    content_path = Path.build_filename (directory, "content.txt");
    folds_path = Path.build_filename (directory, "folds");

    var lock_path = Path.build_filename (directory, ".lock");
    lock_descriptor = Posix.open (lock_path, Posix.O_CREAT | Posix.O_RDWR | Posix.O_CLOEXEC | Posix.O_NOFOLLOW, 0600);
    if (lock_descriptor < 0)
      throw new NoteStoreError.IO ("%s", Posix.strerror (Posix.errno));
    if (flock (lock_descriptor, LOCK_EX | LOCK_NB) != 0) {
      if (Posix.errno == Posix.EWOULDBLOCK)
        throw new NoteStoreError.IN_USE ("The data directory is already in use.");
      throw new NoteStoreError.IO ("%s", Posix.strerror (Posix.errno));
    }
  }

  ~NoteStore () {
    if (lock_descriptor >= 0)
      Posix.close (lock_descriptor);
  }

  public string? load () throws Error {
    string contents;
    size_t length;
    try {
      FileUtils.get_contents (content_path, out contents, out length);
    } catch (FileError.NOENT error) {
      return null;
    }
    if (!contents.validate ((ssize_t) length))
      throw new NoteStoreError.INVALID_CONTENT ("content.txt is not valid UTF-8 text.");
    return contents;
  }

  public void save (string contents) throws Error {
    write (content_path, contents);
  }

  public FoldPosition[] load_folds () {
    FoldPosition[] positions = {};
    try {
      string contents;
      FileUtils.get_contents (folds_path, out contents);
      var parser = new Json.Parser ();
      parser.load_from_data (contents);
      var root = parser.get_root ();
      var object = root != null && root.get_node_type () == Json.NodeType.OBJECT ? root.get_object () : null;
      var member = object != null ? object.get_member ("folds") : null;
      if (member == null || member.get_node_type () != Json.NodeType.ARRAY)
        throw new NoteStoreError.INVALID_CONTENT ("Invalid folds setting.");
      foreach (unowned Json.Node entry in member.get_array ().get_elements ()) {
        if (entry.get_node_type () != Json.NodeType.ARRAY)
          continue;
        var pair = entry.get_array ();
        if (pair.get_length () != 2)
          continue;
        var line = pair.get_element (0);
        var column = pair.get_element (1);
        if (line.get_value_type () != typeof (int64) || column.get_value_type () != typeof (int64))
          continue;
        int64 l = line.get_int ();
        int64 c = column.get_int ();
        if (l >= 0 && l <= int.MAX && c >= 0 && c <= int.MAX) {
          FoldPosition position = { (int) l, (int) c };
          positions += position;
        }
      }
    } catch (FileError.NOENT error) {
      return {};
    } catch (Error error) {
      stderr.printf ("Could not read folds: %s\n", error.message);
    }
    return positions;
  }

  public void save_folds (FoldPosition[] positions) throws Error {
    var json = new Json.Builder ();
    json.begin_object ().set_member_name ("folds").begin_array ();
    foreach (var position in positions)
      json.begin_array ().add_int_value (position.line).add_int_value (position.column).end_array ();
    json.end_array ().end_object ();
    var writer = new Json.Generator ();
    writer.set_root (json.get_root ());
    write (folds_path, writer.to_data (null));
  }

  private static void write (string path, string contents) throws Error {
    var temporary_path = path + ".tmp";
    FileUtils.set_contents_full (
      temporary_path, contents, contents.length,
      FileSetContentsFlags.CONSISTENT | FileSetContentsFlags.DURABLE, 0600);
    if (FileUtils.rename (temporary_path, path) != 0) {
      var reason = Posix.strerror (Posix.errno);
      FileUtils.unlink (temporary_path);
      throw new NoteStoreError.IO ("%s", reason);
    }
  }
}
