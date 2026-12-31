# SPDX-License-Identifier: BSD-2-Clause
"""Does what Firefox does with its menus: a window, then a libdbusmenu tree
for it, with no session bus to export it on."""
import ctypes as c
import itertools
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, GLib

dm = c.CDLL("libdbusmenu-glib.so.4")
glib = c.CDLL("libglib-2.0.so.0")
gobject = c.CDLL("libgobject-2.0.so.0")
for name in ("dbusmenu_menuitem_new", "dbusmenu_server_new"):
    getattr(dm, name).restype = c.c_void_p
glib.g_variant_new_parsed.restype = c.c_void_p

def text(item, name, value):
    dm.dbusmenu_menuitem_property_set(c.c_void_p(item), name.encode(), value.encode())

def item(parent, label=None, **properties):
    new = dm.dbusmenu_menuitem_new()
    if label:
        text(new, "label", label)
    for name, value in properties.items():
        text(new, name.replace("_", "-"), value)
    dm.dbusmenu_menuitem_child_append(c.c_void_p(parent), c.c_void_p(new))
    return new

ACTIVATED = c.CFUNCTYPE(None, c.c_void_p, c.c_uint, c.c_void_p)
EVENT = c.CFUNCTYPE(c.c_int, c.c_void_p, c.c_char_p, c.c_void_p, c.c_uint, c.c_void_p)

def connect(obj, signal, callback):
    gobject.g_signal_connect_data(c.c_void_p(obj), signal.encode(), callback, None, None, 0)

def activated(*_):
    print("ACTIVATED New Tab", flush=True)
    second.destroy()
    GLib.timeout_add(1000, Gtk.main_quit)

def opened(submenu, name, *_):
    if name != b"opened":
        return 0
    # Firefox replaces items, also outside the menu that opens
    if not filled:
        filled.append(item(submenu, "Page 1"))
    for parent, old in stale.pop(submenu, []):
        dm.dbusmenu_menuitem_child_delete(c.c_void_p(parent), c.c_void_p(old))
        stale[submenu] = [(parent, item(parent, "Replaced %d" % next(count)))]
    return 0

callbacks = (ACTIVATED(activated), EVENT(opened))
filled = []
stale = {}
count = itertools.count(1)

def menus(number):
    root = dm.dbusmenu_menuitem_new()
    file_menu = item(root, "_File", children_display="submenu")
    new_tab = item(file_menu, "New _Tab %d" % number)
    dm.dbusmenu_menuitem_property_set_variant(
        c.c_void_p(new_tab), b"shortcut",
        c.c_void_p(glib.g_variant_new_parsed(b"[['Control', 't']]")))
    connect(new_tab, "item-activated", callbacks[0])
    item(file_menu, type="separator")
    check = item(file_menu, "Full Screen", toggle_type="checkmark")
    dm.dbusmenu_menuitem_property_set_int(c.c_void_p(check), b"toggle-state", 1)
    off = item(file_menu, "Nothing")
    dm.dbusmenu_menuitem_property_set_bool(c.c_void_p(off), b"enabled", 0)
    recent = item(file_menu, "Recent", children_display="submenu")
    connect(recent, "event", callbacks[1])
    stale[recent] = [(file_menu, item(file_menu, "Old %d" % number))]
    server = dm.dbusmenu_server_new(("/com/canonical/menu/%d" % number).encode())
    dm.dbusmenu_server_set_root(c.c_void_p(server), c.c_void_p(root))
    return server

def window(number):
    new = Gtk.Window(title="dbusmenu test %d" % number)
    new.show_all()
    while Gtk.events_pending():
        Gtk.main_iteration()
    new.server = menus(number)
    return new

first = window(0)
second = window(1)
GLib.timeout_add_seconds(8, Gtk.main_quit)
Gtk.main()
