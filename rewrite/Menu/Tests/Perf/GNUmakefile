#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The helper of the performance baseline (rewrite/Menu/PLAN.md, R0.7).

include $(GNUSTEP_MAKEFILES)/common.make

TOOL_NAME = perf-tool
perf-tool_C_FILES = perf-tool.c
perf-tool_TOOL_LIBS = -lX11
ADDITIONAL_CFLAGS += -Wall -Wextra

include $(GNUSTEP_MAKEFILES)/tool.make
