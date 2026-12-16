[CCode (cname = "FROMSCRATCH_VERSION", cheader_filename = "config.h")]
private extern const string VERSION;

[CCode (cname = "FROMSCRATCH_DEV", cheader_filename = "config.h")]
private extern const bool DEVELOPMENT_BUILD;

private const string HELP = """Usage: fromscratch [OPTION]
  --portable [DIRECTORY]  Save in DIRECTORY (default: ./userdata).
  -h, --help              Show this help.
  --version               Show the version.
""";

class FromScratch : Adw.Application {
  private string directory;
  public int startup_status { get; private set; }

  public FromScratch (string directory, bool isolated) {
    Object (
      application_id: "eco.schmidt.FromScratch",
      flags: isolated ? ApplicationFlags.NON_UNIQUE : ApplicationFlags.DEFAULT_FLAGS);
    this.directory = directory;
  }

  protected override void startup () {
    base.startup ();
    if (!register_bundled_font ())
      stderr.printf ("Could not load Fira Code. Using the system monospace font.\n");
    var close = new SimpleAction ("close", null);
    close.activate.connect (() => active_window?.close ());
    add_action (close);
    set_accels_for_action ("app.close", {"<Ctrl>q", "<Ctrl>w"});
  }

  protected override void activate () {
    if (active_window != null) {
      active_window.present ();
      return;
    }

    try {
      var store = new NoteStore (directory);
      var note = store.load ();
      if (note == null) {
        var welcome = resources_lookup_data ("/eco/schmidt/FromScratch/welcome.txt", ResourceLookupFlags.NONE);
        note = (string) welcome.get_data ();
      }
      new Editor (this, store, note).present ();
    } catch (NoteStoreError.IN_USE error) {
      stdout.printf ("FromScratch is already running for %s.\n", directory);
    } catch (Error error) {
      startup_status = 1;
      stderr.printf ("Could not open FromScratch: %s\n", error.message);
      hold ();
      var dialog = new Adw.AlertDialog ("Could not open FromScratch", error.message);
      dialog.add_response ("close", "Close");
      dialog.close_response = "close";
      dialog.response.connect (() => release ());
      dialog.present (null);
    }
  }
}

int main (string[] args) {
  foreach (var arg in args[1:args.length]) {
    if (arg == "-h" || arg == "--help") {
      stdout.puts (HELP);
      return 0;
    }
    if (arg == "--version") {
      stdout.printf ("FromScratch %s\n", VERSION);
      return 0;
    }
  }

  string? portable_directory = null;
  if (args.length > 1) {
    if (args[1] == "--portable" && args.length <= 3) {
      portable_directory = args.length == 3 ? args[2] : "";
    } else if (args[1].has_prefix ("--portable=") && args.length == 2) {
      portable_directory = args[1].substring ("--portable=".length);
    } else {
      stderr.printf ("Invalid arguments. See --help.\n");
      return 1;
    }
  }

  string directory;
  if (portable_directory != null) {
    directory = Filename.canonicalize (portable_directory == "" ? "userdata" : portable_directory);
  } else {
    directory = Path.build_filename (Environment.get_home_dir (), ".fromscratch");
    if (DEVELOPMENT_BUILD)
      directory = Path.build_filename (directory, "dev");
  }

  var application = new FromScratch (directory, portable_directory != null || DEVELOPMENT_BUILD);
  int status = application.run ({args[0]});
  return application.startup_status == 0 ? status : application.startup_status;
}
