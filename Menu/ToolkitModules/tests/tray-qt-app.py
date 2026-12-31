# SPDX-License-Identifier: BSD-2-Clause
"""A Qt program with a tray icon, run with no session bus."""
import importlib
import sys
qt = sys.argv[1]
QtCore = importlib.import_module("PyQt%s.QtCore" % qt)
QtGui = importlib.import_module("PyQt%s.QtGui" % qt)
QtWidgets = importlib.import_module("PyQt%s.QtWidgets" % qt)

app = QtWidgets.QApplication(sys.argv)
app.setQuitOnLastWindowClosed(False)
window = QtWidgets.QMainWindow()
menu = QtWidgets.QMenu()
mute = menu.addAction("Mute")
mute.setCheckable(True)
mute.setChecked(True)
menu.addSeparator()

def chosen():
    print("CHOSEN Quit", flush=True)
    app.quit()

menu.addAction("Quit").triggered.connect(chosen)
picture = QtGui.QPixmap(24, 24)
picture.fill(QtGui.QColor("red"))
tray = QtWidgets.QSystemTrayIcon(QtGui.QIcon(picture), window)
tray.setToolTip("Qt Tray Test")
tray.setContextMenu(menu)
tray.show()
QtCore.QTimer.singleShot(8000, app.quit)
app.exec() if qt == "6" else app.exec_()
