# overlay-run: a loader without a C library that runs a program with one folder
# taken from another. It rewrites system calls of the FreeBSD ABI on x86_64.

SRCS = enter.S main.c hooks.c system.c redirect.c elf.c patch.c scan.c
# A patched call must leave the vector registers as the kernel would, which
# code of this loader can only promise by never using them.
CFLAGS = -mgeneral-regs-only -O1 -Wall -Wextra -Werror -ffreestanding -fno-builtin -fno-stack-protector -fPIE
LDFLAGS = -static -nostdlib -Wl,--image-base=0x10000000 -Wl,-e,_start
TOOLS_DIR = /System/Library/Tools

all: obj/overlay-run

obj/overlay-run: $(SRCS) $(wildcard *.h)
	mkdir -p obj
	$(CC) $(CFLAGS) $(SRCS) $(LDFLAGS) -o $@

check: all
	mkdir -p obj
	$(CC) -Wall -Wextra -Werror Tests/t_redirect.c redirect.c -o obj/t_redirect
	obj/t_redirect
	sh Tests/check.sh obj/overlay-run

install: all
	install -d $(DESTDIR)$(TOOLS_DIR)
	install -m 755 obj/overlay-run $(DESTDIR)$(TOOLS_DIR)/overlay-run

clean:
	rm -rf obj
