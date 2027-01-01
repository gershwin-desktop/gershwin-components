# sudo drops GNUSTEP_MAKEFILES and the PATH to the GNUstep tools.
ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := $(shell /System/Library/Tools/gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := /System/Library/Makefiles
endif
export GNUSTEP_MAKEFILES
include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

THEME_INSTALL_DIR = $(DESTDIR)$(GNUSTEP_SYSTEM_LIBRARY)/Icons/Gershwin
THEME_BUILD_DIR = obj/Gershwin

# The BSDs keep libXcursor outside the compiler's default paths.
XCURSOR_CFLAGS := $(shell pkg-config --cflags xcursor)
XCURSOR_LIBS := $(shell pkg-config --libs xcursor)

include $(GNUSTEP_MAKEFILES)/aggregate.make

# The generator is a build helper only and is not installed.
obj/makecursors: makecursors.c
	@mkdir -p obj
	$(CC) -std=c99 -D_DEFAULT_SOURCE -O2 -Wall -Wextra $(XCURSOR_CFLAGS) -o $@ makecursors.c $(XCURSOR_LIBS) -lm

$(THEME_BUILD_DIR)/index.theme: obj/makecursors index.theme
	@mkdir -p $(THEME_BUILD_DIR)
	obj/makecursors $(THEME_BUILD_DIR)/cursors
	cp index.theme $@

after-all:: $(THEME_BUILD_DIR)/index.theme

after-install::
	$(MKDIRS) $(THEME_INSTALL_DIR)
	cp -R $(THEME_BUILD_DIR)/. $(THEME_INSTALL_DIR)/

after-uninstall::
	rm -rf $(THEME_INSTALL_DIR)

after-clean::
	rm -rf obj
