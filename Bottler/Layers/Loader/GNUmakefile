# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The loader is a Linux program without a C library on every system: elsewhere
# the Linux layer runs it.

ARCH ?= $(patsubst amd64,x86_64,$(patsubst arm64,aarch64,$(shell uname -m)))
CC ?= cc
ifneq ($(shell uname -s),Linux)
CC = clang --target=$(ARCH)-linux-gnu -fuse-ld=lld
endif
# lld and GNU ld name the load address differently
BASE_OPTION = $(if $(findstring LLD,$(shell $(CC) -Wl,--version 2>/dev/null)),--image-base,-Ttext-segment)
CFLAGS_ALL = -Wall -Wextra -Werror -std=gnu99 -O1 -g -ffreestanding -nostdlib -static \
	-fno-stack-protector -fno-pie -no-pie -fno-builtin
ifneq ($(findstring clang,$(CC)),)
# It links statically and calls -no-pie, which says the same, unused.
CFLAGS_ALL += -Wno-unused-command-line-argument
endif
ifeq ($(ARCH),x86_64)
TOOLS = obj/$(ARCH)/list-sites
# Above the addresses Wine keeps for itself.
LINK = -Wl,$(BASE_OPTION)=0x70000000 -Wl,-e,_start
# The jump code saves no vector registers, and the programs count on the
# kernel keeping them.
CFLAGS_ALL += -mgeneral-regs-only
else
LINK = -Wl,$(BASE_OPTION)=0x10000000 -Wl,-e,_start
CFLAGS_ALL += -march=armv8-a -mno-outline-atomics
endif
COMMON = $(ARCH)/enter.S main.c layers.c mapping.c system.c elf.c stack.c
HEADERS = $(wildcard *.h $(ARCH)/*.h) $(ARCH)/ehranges.c GNUmakefile

all: obj/loader $(TOOLS)

obj/loader: obj/$(ARCH)/loader
	cp $< $@

obj/$(ARCH)/loader: $(COMMON) $(ARCH)/patch.c $(ARCH)/scan.c $(HEADERS)
	mkdir -p $(@D)
	$(CC) $(CFLAGS_ALL) $(LINK) -o $@ $(filter %.c %.S,$(filter-out %/ehranges.c,$^))
ifneq ($(shell uname -s),Linux)
	# The kernel of the BSDs runs it as a Linux program only when marked so.
	brandelf -t Linux $@
endif

# Runs where the folder tree is made, with the C library there.
obj/$(ARCH)/list-sites: list-sites.c $(ARCH)/scan.c $(HEADERS)
	mkdir -p $(@D)
	$(CC) -Wall -Wextra -Werror -std=gnu99 -O2 -o $@ list-sites.c $(ARCH)/scan.c

clean:
	rm -rf obj

.PHONY: all clean
