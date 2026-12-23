# SPDX-License-Identifier: BSD-2-Clause
# A GTK 3 program without a menu bar: menus of the three kinds a menu button in a
# header bar can have.
import sys
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, Gio, GLib

SECONDS = int(sys.argv[1])

MAIN = """<interface><menu id="main">
<section><item><attribute name="label">_New Window</attribute><attribute name="action">app.new</attribute></item></section>
<section><item><attribute name="label">_Wrap</attribute><attribute name="action">win.wrap</attribute></item>
<item><attribute name="label">Off</attribute><attribute name="action">win.off</attribute></item></section>
<section><submenu><attribute name="label">Zoom</attribute>
<item><attribute name="label">Larger</attribute><attribute name="action">app.new</attribute></item></submenu></section>
<section><item><attribute name="label">_About Test</attribute><attribute name="action">app.about</attribute></item></section>
</menu></interface>"""


class App(Gtk.Application):
    def do_startup(self):
        Gtk.Application.do_startup(self)
        for name in ("new", "about"):
            action = Gio.SimpleAction.new(name, None)
            action.connect("activate", lambda a, _: print("ACTIVATED", a.get_name(), flush=True))
            self.add_action(action)
        self.set_accels_for_action("app.new", ["<Primary>n"])

    def do_activate(self):
        win = Gtk.ApplicationWindow(application=self, title="gad header 3")
        win.add_action(Gio.SimpleAction.new_stateful("wrap", None, GLib.Variant("b", True)))
        off = Gio.SimpleAction.new("off", None)
        off.set_enabled(False)
        win.add_action(off)
        header = Gtk.HeaderBar(show_close_button=True)
        win.set_titlebar(header)

        # a GtkMenu, filled when it is shown
        self.count = 0
        menu = Gtk.Menu()
        menu.connect("show", self.refill)
        header.pack_start(Gtk.MenuButton(label="Recent", popup=menu))

        # a popover put together from model buttons
        popover = Gtk.PopoverMenu()
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        for text, action in (("Built", "app.new"), ("Built Off", "win.off")):
            box.add(Gtk.ModelButton(text=text, action_name=action))
        box.show_all()
        popover.add(box)
        header.pack_start(Gtk.MenuButton(label="Hand", popover=popover))

        plain = Gtk.Popover()
        plain.add(Gtk.Label(label="no menu", visible=True))
        header.pack_start(Gtk.MenuButton(label="Plain", popover=plain))

        header.pack_end(Gtk.MenuButton(tooltip_text="Main Menu",
                                       image=Gtk.Image(icon_name="open-menu-symbolic"),
                                       menu_model=Gtk.Builder.new_from_string(MAIN, -1).get_object("main")))
        win.show_all()
        GLib.timeout_add_seconds(3, off.set_enabled, True)
        GLib.timeout_add_seconds(SECONDS, self.quit)

    def refill(self, menu):
        for child in menu.get_children():
            menu.remove(child)
        self.count += 1
        menu.append(Gtk.MenuItem.new_with_label("Recent %d" % self.count))
        menu.show_all()


App(application_id="io.github.gershwin-desktop.HeaderTest3", flags=Gio.ApplicationFlags.NON_UNIQUE).run([])
