# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Joseph Maloney

include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

# lw-displaywait: LoginWindow runs it on NextBSD to wait for the display by
# IOKit notification before it starts Xorg. A C tool against the system's
# IOKit: it must not see GNUstep's own CoreFoundation and dispatch headers
# or libraries, which share names with the system's but are different
# implementations (as Workspace's gw-diskarb).
CTOOL_NAME = lw-displaywait

lw-displaywait_C_FILES = main.c

# The system headers have to be searched before the GNUstep ones, whose
# dispatch headers would otherwise win. gnustep-config puts the GNUstep
# header directory into CPPFLAGS, ahead of every directory named here, and a
# C tool needs nothing else from it. -nostdlibinc makes clang honor
# -I/usr/include in this position instead of keeping it last as a system
# directory.
CPPFLAGS =
ADDITIONAL_INCLUDE_DIRS = -I/usr/include
ADDITIONAL_CFLAGS = -fblocks -nostdlibinc
lw-displaywait_TOOL_LIBS = -L/usr/lib/system -lIOKit -lCoreFoundation \
	-lsystem_dispatch -lsystem_blocks

lw-displaywait_INSTALL_DIR = $(GNUSTEP_SYSTEM_TOOLS)

include $(GNUSTEP_MAKEFILES)/ctool.make
