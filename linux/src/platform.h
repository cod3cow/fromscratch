#pragma once

#include <gtk/gtk.h>

gboolean fromscratch_register_font(void);
gboolean fromscratch_is_x11(GdkDisplay *display);
gboolean fromscratch_x11_position(GtkWindow *window, int *x, int *y);
void fromscratch_x11_move(GtkWindow *window, int x, int y);
