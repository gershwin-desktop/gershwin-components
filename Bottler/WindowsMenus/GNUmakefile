#
# The Windows programs that read the menus of other Windows programs.  The
# systems Bottler is built on have no compiler for them, so the built files
# are kept in Built/ and nothing here runs in a normal build.  After a change
# to a source, "gmake windows-helpers" builds them again with mingw-w64 (gcc
# for x86_64 and i686) and notes the checksums of sources and results, which
# ../Tests/Menus/t_WindowsMenuFiles compares.
#
SOURCES = GNUmakefile MenuHelper.c MenuInside.c MenuLimits.h MenuShared.h
BUILT = Built/MenuHelper32.exe Built/MenuHelper64.exe Built/MenuInside32.dll Built/MenuInside64.dll

CC32 = i686-w64-mingw32-gcc
CC64 = x86_64-w64-mingw32-gcc
# No C runtime: the library is a guest in other programs.
WINDOWS_CFLAGS = -Os -std=gnu11 -Wall -Wextra -Werror -ffreestanding -fno-builtin -fno-ident \
	-fno-asynchronous-unwind-tables -fno-stack-protector -mno-stack-arg-probe -Wframe-larger-than=3500 -Wno-unknown-pragmas \
	-D_WIN32_WINNT=0x0601 -DUNICODE
# No time stamps, so the same compiler makes the same files.
WINDOWS_LDFLAGS = -nostdlib -s -Wl,--no-insert-timestamp -Wl,--kill-at -Wl,--build-id=none
WINDOWS_LIBS = -lgdi32 -luser32 -lkernel32 -lntdll

all check install uninstall clean distclean::
	@:

windows-helpers:
	mkdir -p Built
	$(CC32) $(WINDOWS_CFLAGS) -mwindows -o Built/MenuHelper32.exe MenuHelper.c $(WINDOWS_LDFLAGS) -Wl,-e,_start $(WINDOWS_LIBS)
	$(CC64) $(WINDOWS_CFLAGS) -mwindows -o Built/MenuHelper64.exe MenuHelper.c $(WINDOWS_LDFLAGS) -Wl,-e,start $(WINDOWS_LIBS)
	$(CC32) $(WINDOWS_CFLAGS) -shared -o Built/MenuInside32.dll MenuInside.c $(WINDOWS_LDFLAGS) -Wl,-e,_LibraryMain@12 $(WINDOWS_LIBS)
	$(CC64) $(WINDOWS_CFLAGS) -shared -o Built/MenuInside64.dll MenuInside.c $(WINDOWS_LDFLAGS) -Wl,-e,LibraryMain $(WINDOWS_LIBS)
	chmod 644 $(BUILT)
	sha256sum $(SOURCES) $(BUILT) > Checksums

.PHONY: all check install uninstall clean distclean windows-helpers
