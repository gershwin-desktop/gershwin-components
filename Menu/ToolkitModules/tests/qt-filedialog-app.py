# SPDX-License-Identifier: BSD-2-Clause
# Qt 5 or 6 (first argument) program that opens one kind of file dialog (second
# argument) and prints what it got back; FOLDER is the folder to start in.
import os
import sys
Q, CASE, FOLDER = sys.argv[1], sys.argv[2], sys.argv[3]
if Q == "5":
    from PyQt5.QtWidgets import QApplication, QFileDialog, QMainWindow
    from PyQt5.QtCore import QTimer
else:
    from PyQt6.QtWidgets import QApplication, QFileDialog, QMainWindow
    from PyQt6.QtCore import QTimer
app = QApplication(sys.argv)
FILTERS = "Text files (*.txt *.text);;Images (*.png *.jpg);;All files (*)"


def say(*words):
    print(*words, flush=True)


def look_for_qt_dialog():
    # Qt's own dialog is a widget of the program; the panel is not.
    w = app.activeModalWidget()
    say("QT DIALOG", "SHOWN" if isinstance(w, QFileDialog) and w.isVisible() else "NONE")
    if w is not None:
        w.reject()


keep = []  # the dialogs, which Python would otherwise delete when run() returns


def run():
    if CASE == "open":
        say("RESULT", *QFileDialog.getOpenFileName(None, "Pick One", FOLDER, FILTERS,
                                                   "Images (*.png *.jpg)"))
    elif CASE == "multi":
        files, chosen = QFileDialog.getOpenFileNames(None, "Pick Some", FOLDER, FILTERS)
        say("RESULT", len(files), *files)
    elif CASE == "save":
        say("RESULT", *QFileDialog.getSaveFileName(window, "Save It",
                                                   os.path.join(FOLDER, "report.txt"),
                                                   FILTERS))
    elif CASE == "folder":
        say("RESULT", QFileDialog.getExistingDirectory(None, "Pick a Folder", FOLDER))
    elif CASE == "cancel":
        say("RESULT", *QFileDialog.getOpenFileName(None, "Cancel Me", FOLDER))
    elif CASE == "fallback":
        QTimer.singleShot(1500, look_for_qt_dialog)
        say("RESULT", *QFileDialog.getOpenFileName(None, "No Server", FOLDER))
    elif CASE == "nonmodal":
        dialog = QFileDialog(window, "Not Modal", FOLDER)
        dialog.setAcceptMode(QFileDialog.AcceptMode.AcceptSave)
        dialog.setLabelText(QFileDialog.DialogLabel.Accept, "Export")
        dialog.setOption(QFileDialog.Option.DontConfirmOverwrite, True)
        keep.append(dialog)
        # quit after the dialog has closed, not from inside its signal
        dialog.fileSelected.connect(lambda f: (say("RESULT", f), QTimer.singleShot(0, app.quit)))
        dialog.rejected.connect(lambda: (say("RESULT rejected"), QTimer.singleShot(0, app.quit)))
        dialog.open()
        say("OPEN RETURNED")
        return
    elif CASE == "close":
        dialog = QFileDialog(None, "Closed by the Program", FOLDER)
        keep.append(dialog)
        dialog.rejected.connect(lambda: say("RESULT rejected"))
        dialog.open()
        QTimer.singleShot(1000, dialog.reject)
        QTimer.singleShot(3000, app.quit)
        return
    app.quit()


window = QMainWindow()
window.setWindowTitle("File Dialog Test")
window.show()
if CASE == "early":
    # before the program has run its event loop even once
    say("RESULT", *QFileDialog.getOpenFileName(None, "Early", FOLDER))
    sys.exit(0)
QTimer.singleShot(300, run)
QTimer.singleShot(int(sys.argv[4]) * 1000 if len(sys.argv) > 4 else 15000, app.quit)
app.exec() if Q == "6" else app.exec_()
