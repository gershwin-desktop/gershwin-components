# SPDX-License-Identifier: BSD-2-Clause
# Asks for files the way programs do; tests/smoke.sh compares the answers with
# what tests/mock-file-panel-server.m gives back.  Runs in wish and, through
# tests/tk-filedialog.py, in tkinter.
wm title . "File Dialogs"
label .l -text "File dialog test"
pack .l -padx 40 -pady 20
update
set ::type {Text Files}
proc show {name script} {
  if {[catch {uplevel #0 $script} result]} {
    puts "$name ERROR $result"
  } else {
    puts "$name RESULT [list $result]"
  }
  flush stdout
}
# Without a desktop panel Tk shows its own dialog; it is closed here.
if {[info exists ::env(GAD_TEST_OWN_DIALOG)]} {
  after 1500 {
    puts "OWN DIALOG [winfo exists .__tk_filedialog]"
    set ::tk::Priv(selectFilePath) {}
  }
  show own {tk_getOpenFile}
  exit
}
# while the panel is open the program keeps drawing, the timer keeps running
after 100 {puts TICK; flush stdout}
show open {tk_getOpenFile -parent . -title "Open Text" -initialdir /tmp \
  -filetypes {{{Text Files} {.txt .text}} {{Text Files} .md} {{Images} {.png gif}} {{All Files} *}} \
  -typevariable ::type}
puts "TYPE $::type"
show multiple {tk_getOpenFile -multiple 1 -initialfile /etc/hostname}
show save {tk_getSaveFile -initialfile report -defaultextension txt -confirmoverwrite 0 -title "Save Report"}
show folder {tk_chooseDirectory -initialdir /usr -mustexist 1}
show bad {tk_getOpenFile -nosuchoption 1}
show cancelled {tk_getOpenFile}
exit
