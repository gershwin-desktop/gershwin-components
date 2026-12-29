#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Source lines of Menu: .m, .h and .c files, without blank lines and
# comments, tests and tools left out, so a change's growth in code is seen
# apart from its tests (ARCHITECTURE.md section 8).
#
#   sh loc.sh DIR            total, then the status items, the toolkit
#                            modules and the rest
#   sh loc.sh -f DIR         one line per file

perfile=0
if [ "$1" = "-f" ]; then
  perfile=1
  shift
fi
dir=${1:-.}
[ -d "$dir" ] || { echo "loc.sh: $dir is no directory" >&2; exit 64; }

# count FILE...: code lines.  A line counts when anything but a comment or
# white space is left on it.  Strings holding comment markers are rare in
# this code and would only move a count by a line.
count() {
  awk '
    FNR == 1 { incomment = 0 }
    {
      line = $0
      out = ""
      while (length(line) > 0) {
        if (incomment) {
          i = index(line, "*/")
          if (i == 0) { line = ""; break }
          line = substr(line, i + 2)
          incomment = 0
        } else {
          b = index(line, "/*")
          s = index(line, "//")
          if (s > 0 && (b == 0 || s < b)) { out = out substr(line, 1, s - 1); line = ""; break }
          if (b == 0) { out = out line; line = ""; break }
          out = out substr(line, 1, b - 1)
          line = substr(line, b + 2)
          incomment = 1
        }
      }
      gsub(/[ \t\r]/, "", out)
      if (out != "") { n[FILENAME]++; total++ }
    }
    END {
      if (perfile) { for (f in n) printf "%7d %s\n", n[f], f }
      printf "%d\n", total + 0
    }' perfile="$perfile" "$@"
}

files() {
  find "$@" -type f \( -name '*.m' -o -name '*.h' -o -name '*.c' \) \
    -not -path '*/Tests/*' -not -path '*/tests/*' -not -path '*/obj/*' \
    -not -path '*/Tools/*' 2> /dev/null | sort
}

if [ "$perfile" = 1 ]; then
  # shellcheck disable=SC2046
  count $(files "$dir") | sort -n
  exit 0
fi

all=$(files "$dir")
[ -n "$all" ] || { echo "total 0"; exit 0; }
# shellcheck disable=SC2086
total=$(count $all | tail -1)
items=0
modules=0
if [ -d "$dir/StatusItems" ]; then
  # shellcheck disable=SC2046
  items=$(count $(files "$dir/StatusItems") | tail -1)
fi
if [ -d "$dir/ToolkitModules" ]; then
  modules=$(count $(files "$dir/ToolkitModules") | tail -1)
fi
echo "total $total"
echo "status-items $items"
echo "toolkit-modules $modules"
echo "core $((total - items - modules))"
