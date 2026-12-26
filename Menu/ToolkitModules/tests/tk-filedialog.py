# SPDX-License-Identifier: BSD-2-Clause
# The file dialogs of tkinter, which are Tk's; see tests/tk-filedialog.tcl.
import tkinter
from tkinter import filedialog

root = tkinter.Tk()
root.title("File Dialogs")
tkinter.Label(root, text="File dialog test").pack(padx=40, pady=20)
root.update()
print("open RESULT", repr(filedialog.askopenfilename(parent=root, title="Open Text", initialdir="/tmp",
      filetypes=[("Text Files", "*.txt"), ("All Files", "*")])), flush=True)
print("multiple RESULT", repr(filedialog.askopenfilenames(parent=root)), flush=True)
print("save RESULT", repr(filedialog.asksaveasfilename(parent=root, initialfile="report",
      defaultextension=".txt")), flush=True)
print("folder RESULT", repr(filedialog.askdirectory(parent=root, mustexist=True)), flush=True)
