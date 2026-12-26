# sudo drops GNUSTEP_MAKEFILES and the PATH to the GNUstep tools.
ifeq ($(GNUSTEP_MAKEFILES),)
 export PATH := $(PATH):/System/Library/Tools
 GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null || /System/Library/Tools/gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
ifeq ($(GNUSTEP_MAKEFILES),)
 GNUSTEP_MAKEFILES := /System/Library/Makefiles
endif
export GNUSTEP_MAKEFILES
include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

# Plain C: the supervisor has no use for a Foundation runtime (see the
# comment in gershwin-session.c).
TOOL_NAME = gershwin-session
gershwin-session_C_FILES = gershwin-session.c SessionOOM.c SessionWM.c SessionWelcome.c
# Setup Assistant, started once at the first login of an account
ADDITIONAL_CPPFLAGS += \
  -DGS_SESSION_WELCOME_APP=\"$(GNUSTEP_SYSTEM_APPS)/Utilities/SetupAssistant.app/SetupAssistant\"
# xcb rather than Xlib: the supervisor lives as long as the session and
# only asks the display one thing, at its start
gershwin-session_TOOL_LIBS = $(shell pkg-config --libs xcb 2>/dev/null || echo -lxcb)
ADDITIONAL_CPPFLAGS += $(shell pkg-config --cflags xcb 2>/dev/null)

ADDITIONAL_CFLAGS = -Wall -Wextra

# On NextBSD the session's apps are LaunchAgents of the per-user launchd
# (see SessionLaunchd.h); every other system keeps supervising them itself.
# Both workspace applications get one, as the user picks which runs.
SESSION_AGENTS = WindowManager Workspace WorkspaceNext Menu gs-crashd networkmidid
SESSION_AGENT_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/LaunchAgents
ifeq ($(shell uname -s),NextBSD)
gershwin-session_C_FILES += SessionAgent.c SessionLaunchd.c
ADDITIONAL_CPPFLAGS += -DGS_SESSION_LAUNCHD=1 \
  -DGS_SESSION_AGENT_DIR=\"$(SESSION_AGENT_DIR)\"
# liblaunch lives in /usr/lib/system, which the linker does not search
gershwin-session_TOOL_LIBS += -L/usr/lib/system -llaunch
endif

# gnustep-make links the Foundation libraries into every tool; this program
# uses none of them, and --as-needed keeps them from being loaded at all.
ADDITIONAL_LDFLAGS += -Wl,--as-needed

# Install into /System/Library/Tools so every user session can find it on
# the standard tool PATH.
TOOL_INSTALL_DIR = $(GNUSTEP_SYSTEM_TOOLS)

include $(GNUSTEP_MAKEFILES)/tool.make

ifeq ($(shell uname -s),NextBSD)
after-install::
	$(MKDIRS) $(DESTDIR)$(SESSION_AGENT_DIR)
	for app in $(SESSION_AGENTS); do \
	  sed -e "s|@NAME@|$$app|g" -e "s|@TOOLS@|$(GNUSTEP_SYSTEM_TOOLS)|g" \
	    LaunchAgents/LaunchAgent.plist.in \
	    > $(DESTDIR)$(SESSION_AGENT_DIR)/io.github.gershwin-desktop.$$app.plist; \
	  chmod 644 $(DESTDIR)$(SESSION_AGENT_DIR)/io.github.gershwin-desktop.$$app.plist; \
	done

after-uninstall::
	for app in $(SESSION_AGENTS); do \
	  rm -f $(DESTDIR)$(SESSION_AGENT_DIR)/io.github.gershwin-desktop.$$app.plist; \
	done
endif
