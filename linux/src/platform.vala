[CCode (cname = "fromscratch_register_font", cheader_filename = "platform.h")]
extern bool register_bundled_font ();

[CCode (cname = "fromscratch_is_x11", cheader_filename = "platform.h")]
extern bool is_x11 (Gdk.Display display);

[CCode (cname = "fromscratch_x11_position", cheader_filename = "platform.h")]
extern bool window_position (Gtk.Window window, out int x, out int y);

[CCode (cname = "fromscratch_x11_move", cheader_filename = "platform.h")]
extern void move_window (Gtk.Window window, int x, int y);
