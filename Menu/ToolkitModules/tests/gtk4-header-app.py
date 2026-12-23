# SPDX-License-Identifier: BSD-2-Clause
# GTK 4 programs as smoke.sh needs them: menu buttons in a header bar, or with
# "bar" as first argument a GtkPopoverMenuBar with the same window actions.
import sys
import gi
gi.require_version("Gtk", "4.0")
from gi.repository import Gtk, Gio, GLib

MODE, SECONDS = sys.argv[1], int(sys.argv[2])

MAIN = """<interface><menu id="main">
<section><item><attribute name="label">_New Window</attribute><attribute name="action">app.new</attribute></item></section>
<section>
<item><attribute name="label">_Wrap</attribute><attribute name="action">win.wrap</attribute></item>
<item><attribute name="label">Off</attribute><attribute name="action">win.off</attribute></item>
<item><attribute name="label">Page Off</attribute><attribute name="action">page.off</attribute></item>
<item><attribute name="label">Never Seen</attribute><attribute name="action">win.off</attribute><attribute name="hidden-when">action-disabled</attribute></item>
</section>
<section><attribute name="label">Order</attribute>
<item><attribute name="label">By Name</attribute><attribute name="action">win.sort</attribute><attribute name="target">name</attribute></item>
<item><attribute name="label">By Size</attribute><attribute name="action">win.sort</attribute><attribute name="target">size</attribute></item>
</section>
<section><attribute name="label">Lone Heading</attribute><item><attribute name="custom">nothing</attribute></item></section>
<section>
<submenu id="devices"><attribute name="label">Devices</attribute><attribute name="submenu-action">win.devices-open</attribute></submenu>
</section>
<section>
<item><attribute name="label">_Manual</attribute><attribute name="action">app.help</attribute></item>
<item><attribute name="label">_About Test</attribute><attribute name="action">app.about</attribute></item>
</section>
</menu></interface>"""


class App(Gtk.Application):
    def do_startup(self):
        Gtk.Application.do_startup(self)
        for name in ("new", "help", "about"):
            action = Gio.SimpleAction.new(name, None)
            action.connect("activate", lambda a, _: print("ACTIVATED", a.get_name(), flush=True))
            self.add_action(action)
        self.set_accels_for_action("app.new", ["<Control>n"])

    def do_activate(self):
        self.win = win = Gtk.ApplicationWindow(application=self, title="gad header")
        win.add_action(Gio.SimpleAction.new_stateful("wrap", None, GLib.Variant("b", True)))
        win.add_action(Gio.SimpleAction.new_stateful("sort", GLib.VariantType("s"), GLib.Variant("s", "size")))
        off = Gio.SimpleAction.new("off", None)
        off.set_enabled(False)
        win.add_action(off)
        # items that exist only while the submenu is open
        self.times = 0
        opened = Gio.SimpleAction.new_stateful("devices-open", None, GLib.Variant("b", False))
        opened.connect("change-state", self.devices)
        win.add_action(opened)
        builder = Gtk.Builder.new_from_string(MAIN, -1)
        self.device_menu = builder.get_object("devices")
        content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.entry = Gtk.Entry()
        if MODE == "bar":
            bar_model = Gio.Menu()
            bar_model.append_submenu("Doc", builder.get_object("main"))
            self.bar = Gtk.PopoverMenuBar.new_from_model(bar_model)
            content.append(self.bar)
        else:
            header = Gtk.HeaderBar()
            win.set_titlebar(header)
            made = Gtk.MenuButton(label="Made")
            made.set_create_popup_func(self.make)
            header.pack_start(made)
            recent = Gtk.MenuButton(label="Open", tooltip_text="Recent")
            self.recent_menu = Gio.Menu()
            self.recent_count = 0
            recent.set_menu_model(self.recent_menu)
            recent.connect("notify::active", self.recent)
            header.pack_start(recent)
            plain = Gtk.MenuButton(label="Plain", popover=Gtk.Popover(child=Gtk.Label(label="no menu")))
            header.pack_start(plain)
            main = Gtk.MenuButton(icon_name="open-menu-symbolic", tooltip_text="Main Menu", primary=True,
                                  menu_model=builder.get_object("main"))
            # actions only this button knows
            page = Gio.SimpleActionGroup()
            page_off = Gio.SimpleAction.new("off", None)
            page_off.set_enabled(False)
            page.add_action(page_off)
            main.insert_action_group("page", page)
            header.pack_end(main)
        content.append(self.entry)
        win.set_child(content)
        win.present()
        self.entry.grab_focus()
        GLib.timeout_add_seconds(3, off.set_enabled, True)
        GLib.timeout_add_seconds(SECONDS, self.finish)

    def devices(self, action, state):
        action.set_state(state)
        self.device_menu.remove_all()
        if state.get_boolean():
            self.times += 1
            self.device_menu.append("Device %d" % self.times, "app.new")

    def make(self, button):
        self.times += 1
        menu = Gio.Menu()
        menu.append("Made Item", "app.new")
        button.set_menu_model(menu)

    def recent(self, button, _):
        if button.get_active():
            self.recent_count += 1
            self.recent_menu.remove_all()
            self.recent_menu.append("Recent %d" % self.recent_count, "app.new")

    def finish(self):
        focus = self.win.get_focus()
        print("FOCUS KEPT", focus is not None and focus.is_ancestor(self.entry), flush=True)
        if MODE == "bar":
            print("MENUBAR VISIBLE", self.bar.get_visible(), flush=True)
        self.quit()


App(application_id="io.github.gershwin-desktop.HeaderTest", flags=Gio.ApplicationFlags.NON_UNIQUE).run([])
