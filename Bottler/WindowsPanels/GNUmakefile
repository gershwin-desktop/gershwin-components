#
# BottlerPanel asks the desktop for an open or save panel for a Windows
# program.  PanelInside.c is the library in the place of comdlg32.dll that
# starts it; the systems Bottler is built on have no compiler for it, so only
# "gmake windows-library" builds it, with mingw-w64.
#
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

TOOL_NAME = BottlerPanel
BottlerPanel_OBJC_FILES = main.m BTPanelExchange.m BTMenuTitle.m
ADDITIONAL_OBJCFLAGS += -Wall -Wextra

vpath %.m ../Launcher

include $(GNUSTEP_MAKEFILES)/tool.make

CC64 = x86_64-w64-mingw32-gcc
# No C runtime: the library is a guest in other programs.
WINDOWS_CFLAGS = -Os -std=gnu11 -Wall -Wextra -Werror -ffreestanding -fno-builtin -fno-ident \
	-fno-asynchronous-unwind-tables -fno-stack-protector -mno-stack-arg-probe -Wframe-larger-than=3500 -Wno-unknown-pragmas \
	-D_WIN32_WINNT=0x0601 -DUNICODE
WINDOWS_LDFLAGS = -nostdlib -s -Wl,--no-insert-timestamp -Wl,--kill-at -Wl,--build-id=none

windows-library:
	mkdir -p obj
	$(CC64) $(WINDOWS_CFLAGS) -shared -o obj/comdlg32.dll PanelInside.c PanelAsk.c PanelItemDialog.c PanelInside.def \
		$(WINDOWS_LDFLAGS) -Wl,-e,LibraryMain -lole32 -lshell32 -luser32 -lkernel32

.PHONY: windows-library
