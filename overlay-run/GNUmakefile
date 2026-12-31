# overlay-run: a loader without a C library that runs a program with folders
# taken from others, on x86_64. FreeBSD and NextBSD build it for their own
# programs and, as overlay-run-linux, for the programs of their Linux layer.

COMMON = enter.S main.c hooks.c system.c redirect.c elf.c patch.c scan.c
# A patched call must leave the vector registers as the kernel would, which
# code of this loader can only promise by never using them.
CFLAGS = -mgeneral-regs-only -O1 -Wall -Wextra -Werror -ffreestanding -fno-builtin -fno-stack-protector -fPIE
LDFLAGS = -static -nostdlib -Wl,-e,_start
TOOLS_DIR = /System/Library/Tools
# lld and GNU ld name the load address differently
BASE_OPTION = $(if $(findstring LLD,$(shell $(CC) $(1) -Wl,--version 2>/dev/null)),--image-base,-Ttext-segment)

ifeq ($(shell uname -s),Linux)
PROGRAMS = obj/overlay-run
SYSTEM_SRCS = os_linux.c
else
PROGRAMS = obj/overlay-run obj/overlay-run-linux
SYSTEM_SRCS = os_bsd.c
endif

all: $(PROGRAMS)

obj/overlay-run: $(COMMON) $(SYSTEM_SRCS) ehranges.c $(wildcard *.h)
	mkdir -p obj
	$(CC) $(CFLAGS) $(COMMON) $(SYSTEM_SRCS) $(LDFLAGS) -Wl,$(call BASE_OPTION),0x10000000 -o $@

LINUX_TARGET = --target=x86_64-unknown-linux -fuse-ld=lld

obj/overlay-run-linux: $(COMMON) os_linux.c ehranges.c $(wildcard *.h)
	mkdir -p obj
	$(CC) $(LINUX_TARGET) $(CFLAGS) $(COMMON) os_linux.c $(LDFLAGS) -Wl,--image-base,0x10000000 -o $@
	brandelf -t Linux $@

check: all
	mkdir -p obj
	$(CC) -Wall -Wextra -Werror Tests/t_redirect.c redirect.c -o obj/t_redirect
	obj/t_redirect
	$(CC) -Wall -Wextra -Werror Tests/t_ehranges.c ehranges.c -o obj/t_ehranges
	obj/t_ehranges
	$(CC) -Wall -Wextra -Werror -static Tests/t_sidestack.c patch.c -o obj/t_sidestack -Wl,--unresolved-symbols=ignore-all
	obj/t_sidestack
	sh Tests/check.sh obj/overlay-run

install: all
	install -d $(DESTDIR)$(TOOLS_DIR)
	install -m 755 $(PROGRAMS) $(DESTDIR)$(TOOLS_DIR)

clean:
	rm -rf obj
