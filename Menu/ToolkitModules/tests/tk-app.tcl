# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A Tk program for the end to end test: wish tk-app.tcl seconds.  It knows
# nothing of Menu.app; what it prints is checked by smoke.sh.

proc say {text} {puts $text; flush stdout}

menu .bar
. configure -menu .bar
# with the dashed line on top, which is no item for Menu.app
menu .bar.file -tearoff 1
.bar add cascade -label File -menu .bar.file -underline 0
.bar.file add command -label Open... -accelerator Ctrl+O -command {say "ACTIVATED Open"}
bind . <Control-o> {say "ACTIVATED Open"}
.bar.file add cascade -label Recent -menu .bar.file.recent
.bar.file add separator
.bar.file add command -label Save -accelerator Ctrl-S -state disabled -command {say "ACTIVATED Save"}
.bar.file add command -label Dialog... -command {
  toplevel .dialog
  button .dialog.ok -text OK -command {destroy .dialog}
  pack .dialog.ok
  after 1500 {destroy .dialog}
  tkwait window .dialog
  say "DIALOG DONE"
}

# Filled when it opens, and a submenu in it as well.
set opened 0
menu .bar.file.recent -tearoff 0 -postcommand {
  incr opened
  .bar.file.recent delete 0 end
  .bar.file.recent add command -label "Recent $opened" -command [list say "ACTIVATED Recent $opened"]
  .bar.file.recent add cascade -label Older -menu .bar.file.recent.older
}
menu .bar.file.recent.older -tearoff 0 -postcommand {
  .bar.file.recent.older delete 0 end
  .bar.file.recent.older add command -label "Older $opened"
}

menu .bar.view -tearoff 0 -postcommand {
  .bar.view entryconfigure Late -state normal
}
.bar add cascade -label View -menu .bar.view
set wrap 1
set size(font) large
.bar.view add checkbutton -label Wrap -variable wrap -command {say "WRAP $wrap"}
.bar.view add checkbutton -label Ruler -variable ruler -onvalue yes -offvalue no
.bar.view add separator
.bar.view add radiobutton -label Small -variable size(font) -value small -command {say "SIZE $size(font)"}
.bar.view add radiobutton -label Large -variable size(font) -value large
.bar.view add command -label Late -state disabled -command {say "ACTIVATED Late"}
.bar.view add command -label Fails -command {error "on purpose"}

# Filled when the entry that opens it is selected.
menu .bar.tools -tearoff 0
.bar add cascade -label Tools -menu .bar.tools
menu .bar.tools.more -tearoff 0
.bar.tools add cascade -label More -menu .bar.tools.more
bind .bar.tools <<MenuSelect>> {
  if {[.bar.tools index active] == 0} {
    .bar.tools.more delete 0 end
    .bar.tools.more add command -label "From select"
  }
}

proc bgerror {message} {say "BGERROR $message"}

text .t -width 40 -height 8 -undo 1
bind .t <Alt-Key-b> {say "ALT B"}
.bar.file add command -label Bold -accelerator Ctrl+B -command {say "ACTIVATED Bold"}
pack .t -fill both -expand 1
focus .t

proc bar_height {} {expr {[winfo exists .#bar] ? [winfo height .#bar] : -1}}
after 2500 {say "BAR HEIGHT [bar_height] MENU [. cget -menu]"}
# The program changes things itself.
after 3000 {
  .bar.file entryconfigure Save -state normal
  set ruler yes
  .bar.view add command -label Appeared
}
after 3500 {
  toplevel .second
  menu .second.bar
  menu .second.bar.only -tearoff 0
  .second.bar add cascade -label Second -menu .second.bar.only
  .second.bar.only add command -label "In second"
  .second configure -menu .second.bar
}
after 5000 {destroy .second}
after [expr {[lindex $argv 0] * 1000}] exit
