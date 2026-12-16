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
  private string temporary_path;
  private int lock_descriptor = -1;

  public NoteStore (string directory) throws Error {
    if (DirUtils.create_with_parents (directory, 0700) != 0)
      throw new NoteStoreError.IO ("%s", Posix.strerror (Posix.errno));

    content_path = Path.build_filename (directory, "content.txt");
    temporary_path = content_path + ".tmp";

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
    FileUtils.set_contents_full (
      temporary_path, contents, contents.length,
      FileSetContentsFlags.CONSISTENT | FileSetContentsFlags.DURABLE, 0600);
    if (FileUtils.rename (temporary_path, content_path) != 0) {
      var reason = Posix.strerror (Posix.errno);
      FileUtils.unlink (temporary_path);
      throw new NoteStoreError.IO ("%s", reason);
    }
  }
}
