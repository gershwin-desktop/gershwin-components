# SPDX-License-Identifier: BSD-2-Clause
"""A program with a tray icon made with appindicator, run with no session bus."""
import ctypes as c
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, GLib
# Loaded after GTK has loaded its modules, as programs do.
indicator = c.CDLL("libayatana-appindicator3.so.1", mode=c.RTLD_GLOBAL)

gtk = c.CDLL("libgtk-3.so.0")
gobject = c.CDLL("libgobject-2.0.so.0")
for name in ("gtk_menu_new", "gtk_menu_item_new_with_label", "gtk_check_menu_item_new_with_label",
             "gtk_separator_menu_item_new"):
    getattr(gtk, name).restype = c.c_void_p
indicator.app_indicator_new.restype = c.c_void_p
ACTIVATE = c.CFUNCTYPE(None, c.c_void_p, c.c_void_p)

def chosen(*_):
    print("CHOSEN Quit", flush=True)
    Gtk.main_quit()

callback = ACTIVATE(chosen)

def add(menu, item):
    gtk.gtk_menu_shell_append(c.c_void_p(menu), c.c_void_p(item))
    gtk.gtk_widget_show(c.c_void_p(item))
    return item

menu = gtk.gtk_menu_new()
check = add(menu, gtk.gtk_check_menu_item_new_with_label(b"Mute"))
gtk.gtk_check_menu_item_set_active(c.c_void_p(check), 1)
add(menu, gtk.gtk_separator_menu_item_new())
quit_item = add(menu, gtk.gtk_menu_item_new_with_label(b"Quit"))
gobject.g_signal_connect_data(c.c_void_p(quit_item), b"activate", callback, None, None, 0)

item = indicator.app_indicator_new(b"gad-tray", b"edit-copy", 0)
indicator.app_indicator_set_title(c.c_void_p(item), b"Tray Test")
indicator.app_indicator_set_menu(c.c_void_p(item), c.c_void_p(menu))
indicator.app_indicator_set_status(c.c_void_p(item), 1)
GLib.timeout_add_seconds(8, Gtk.main_quit)
Gtk.main()
