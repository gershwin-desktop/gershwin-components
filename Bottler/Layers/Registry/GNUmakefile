# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause

CC ?= cc

all: obj/registry-layers

obj/registry-layers: main.c registry.c registry.h GNUmakefile
	mkdir -p $(@D)
	$(CC) -Wall -Wextra -Werror -std=gnu99 -O2 -g -o $@ main.c registry.c

clean:
	rm -rf obj

.PHONY: all clean
