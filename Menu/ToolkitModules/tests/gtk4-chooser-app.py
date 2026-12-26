#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
# A GTK 4 program with the toolkit's own file dialogs, for tests/filepanel.sh:
# GtkFileChooserDialog (open, save, folder, multiple), GtkFileChooserNative
# and GtkFileDialog.  Prints what the program learns and whether a dialog
# window ever came on screen.
#   gtk4-chooser-app.py open|save|folder|multiple|native|filedialog folder
import sys
import warnings

import gi

gi.require_version("Gtk", "4.0")
from gi.repository import Gio, GLib, Gtk  # noqa: E402

warnings.filterwarnings("ignore", category=DeprecationWarning)

mode, folder = sys.argv[1], sys.argv[2]
app = Gtk.Application(application_id="org.example.ChooserTest%d" % (hash(mode) & 0xFFFF))
state = {}


def say(*words):
    print(*words, flush=True)


def watch_windows():
    # Any window besides the program's own one is a dialog that came up.
    toplevels = Gtk.Window.get_toplevels()
    for i in range(toplevels.get_n_items()):
        w = toplevels.get_item(i)
        if w is not state["window"] and w.get_mapped() and not state.get("seen"):
            state["seen"] = True
            say("DIALOG MAPPED", type(w).__name__)
    return True


def print_files(files):
    for i in range(files.get_n_items()):
        say("FILE", files.get_item(i).get_path())


def finish():
    say("DONE")
    GLib.timeout_add(300, app.quit)


def filters(chooser):
    text = Gtk.FileFilter()
    text.set_name("Text")
    text.add_pattern("*.txt")
    chooser.add_filter(text)


def on_response(dialog, response):
    accepted = response == Gtk.ResponseType.ACCEPT
    say("RESPONSE", "accept" if accepted else "cancel %d" % response)
    if accepted:
        print_files(dialog.get_files())
    dialog.destroy() if isinstance(dialog, Gtk.Window) else None
    finish()


def run_dialog(window):
    actions = {
        "open": Gtk.FileChooserAction.OPEN,
        "multiple": Gtk.FileChooserAction.OPEN,
        "save": Gtk.FileChooserAction.SAVE,
        "folder": Gtk.FileChooserAction.SELECT_FOLDER,
    }
    dialog = Gtk.FileChooserDialog(title="GTK 4 " + mode, transient_for=window,
                                   action=actions[mode])
    dialog.add_button("_Cancel", Gtk.ResponseType.CANCEL)
    dialog.add_button("_Save" if mode == "save" else "_Open", Gtk.ResponseType.ACCEPT)
    dialog.set_current_folder(Gio.File.new_for_path(folder))
    dialog.set_select_multiple(mode == "multiple")
    if mode == "save":
        dialog.set_current_name("Untitled.txt")
    filters(dialog)
    dialog.connect("response", on_response)
    dialog.present()


def run_native(window):
    native = Gtk.FileChooserNative.new("GTK 4 native", window, Gtk.FileChooserAction.OPEN,
                                       "_Open", "_Cancel")
    native.set_current_folder(Gio.File.new_for_path(folder))
    native.connect("response", on_response)
    state["native"] = native
    native.show()


def run_file_dialog(window):
    dialog = Gtk.FileDialog(title="GTK 4 file dialog", initial_folder=Gio.File.new_for_path(folder))

    def opened(d, result):
        try:
            f = d.open_finish(result)
            say("RESPONSE accept")
            say("FILE", f.get_path())
        except GLib.Error as e:
            say("RESPONSE cancel", e.message)
        finish()

    dialog.open(window, None, opened)


def activate(application):
    window = Gtk.ApplicationWindow(application=application, title="Chooser Test")
    window.present()
    state["window"] = window
    GLib.timeout_add(20, watch_windows)
    starters = {"native": run_native, "filedialog": run_file_dialog}
    GLib.timeout_add(300, lambda: starters.get(mode, run_dialog)(window) and False)


app.connect("activate", activate)
GLib.timeout_add_seconds(15, app.quit)
app.run([])
