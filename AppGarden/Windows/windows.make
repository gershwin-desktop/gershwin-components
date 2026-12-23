#
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Everything the Windows programs add to AppGarden. "windows_programs=no"
# leaves this file out and with it all that is in this folder.

include Windows/bottler.make

AppGarden_OBJC_FILES += \
  Windows/AGWindowsApp.m \
  Windows/AGWindowsCatalog.m \
  Windows/AGWindowsIcons.m \
  $(AG_BOTTLER_FILES)
ADDITIONAL_GUI_LIBS += $(AG_BOTTLER_LIBS)
ADDITIONAL_OBJCFLAGS += -IWindows -DAG_WINDOWS_PROGRAMS

AppGarden_RESOURCE_FILES += ../Windows/Resources/windows.tiff \
  ../Windows/Resources/windowsmark.tiff \
  ../Windows/Resources/WindowsIcons.plist
AG_ICONS += Windows/Resources/windows.svg Windows/Resources/windowsmark.svg

# gnustep-make takes localized files from one folder only, which is Resources.
# This is the first rule make reads, and not the one it is started for.
.DEFAULT_GOAL := all
after-AppGarden-all::
	for language in $(AppGarden_LANGUAGES); do \
	  $(INSTALL_DATA) Windows/Resources/$$language.lproj/Windows.strings \
	    AppGarden.app/Resources/$$language.lproj/ || exit 1; \
	done
