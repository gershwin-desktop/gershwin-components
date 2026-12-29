#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The helper of the performance suite (perf.sh): times, the bar's mapping,
# focus switches and process samples.

include $(GNUSTEP_MAKEFILES)/common.make

TOOL_NAME = perf-tool
perf-tool_C_FILES = perf-tool.c
perf-tool_TOOL_LIBS = -lX11
ADDITIONAL_CFLAGS += -Wall -Wextra

include $(GNUSTEP_MAKEFILES)/tool.make
