#include "platform.h"
#include "config.h"

#include <fontconfig/fontconfig.h>
#include <glib/gstdio.h>
#include <pango/pangocairo.h>
#include <stdlib.h>
#include <unistd.h>

#if FROMSCRATCH_X11
#include <gdk/x11/gdkx.h>
#include <X11/Xatom.h>
#endif

static char *font_file;

static void remove_font_file(void) {
  if (font_file != NULL)
    g_unlink(font_file);
  g_clear_pointer(&font_file, g_free);
}

gboolean fromscratch_register_font(void) {
  if (font_file != NULL)
    return TRUE;

  g_autoptr(GBytes) bytes = g_resources_lookup_data(
    "/eco/schmidt/FromScratch/fonts/FiraCode-Regular.otf",
    G_RESOURCE_LOOKUP_FLAGS_NONE, NULL);
  if (bytes == NULL)
    return FALSE;

  int fd = g_file_open_tmp("fromscratch-font-XXXXXX", &font_file, NULL);
  if (fd < 0)
    return FALSE;
  close(fd);

  gsize length = 0;
  const char *contents = g_bytes_get_data(bytes, &length);
  if (!g_file_set_contents(font_file, contents, length, NULL)
      || !FcConfigAppFontAddFile(NULL, (const FcChar8 *)font_file)) {
    remove_font_file();
    return FALSE;
  }

  pango_font_map_changed(pango_cairo_font_map_get_default());
  atexit(remove_font_file);
  return TRUE;
}

#if FROMSCRATCH_X11
static GdkSurface *x11_surface(GtkWindow *window) {
  GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(window));
  return surface != NULL && GDK_IS_X11_SURFACE(surface) ? surface : NULL;
}
#endif

gboolean fromscratch_is_x11(GdkDisplay *display) {
#if FROMSCRATCH_X11
  return GDK_IS_X11_DISPLAY(display);
#else
  return FALSE;
#endif
}

gboolean fromscratch_x11_position(GtkWindow *window, int *x, int *y) {
  *x = *y = 0;
#if FROMSCRATCH_X11
  GdkSurface *surface = x11_surface(window);
  if (surface != NULL) {
    Display *display = gdk_x11_display_get_xdisplay(gdk_surface_get_display(surface));
    Window child;
    if (XTranslateCoordinates(display, gdk_x11_surface_get_xid(surface),
          DefaultRootWindow(display), 0, 0, x, y, &child)) {
      int scale = gdk_surface_get_scale_factor(surface);
      *x /= scale;
      *y /= scale;
      return TRUE;
    }
  }
#endif
  return FALSE;
}

void fromscratch_x11_move(GtkWindow *window, int x, int y) {
#if FROMSCRATCH_X11
  GdkSurface *surface = x11_surface(window);
  if (surface == NULL)
    return;

  GdkDisplay *gdk_display = gdk_surface_get_display(surface);
  Display *display = gdk_x11_display_get_xdisplay(gdk_display);
  Window xid = gdk_x11_surface_get_xid(surface);
  int scale = gdk_surface_get_scale_factor(surface);
  GdkX11Screen *screen = gdk_x11_display_get_screen(gdk_display);
  if (gdk_x11_screen_supports_net_wm_hint(screen, "_NET_MOVERESIZE_WINDOW")) {
    XEvent event = {0};
    event.xclient.type = ClientMessage;
    event.xclient.window = xid;
    event.xclient.message_type = XInternAtom(display, "_NET_MOVERESIZE_WINDOW", False);
    event.xclient.format = 32;
    event.xclient.data.l[0] = StaticGravity | (1L << 8) | (1L << 9) | (1L << 12);
    event.xclient.data.l[1] = x * scale;
    event.xclient.data.l[2] = y * scale;
    XSendEvent(display, DefaultRootWindow(display), False,
      SubstructureRedirectMask | SubstructureNotifyMask, &event);
  } else {
    XMoveWindow(display, xid, x * scale, y * scale);
  }
  XFlush(display);
#endif
}
