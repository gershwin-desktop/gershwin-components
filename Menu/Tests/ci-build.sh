#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Builds Menu, its status items and toolkit modules, the scenario tools, the
# stand-in programs, the performance tools and the unit tests the way CI
# does after `make components`, and fails on any compiler warning, so a
# warning is fixed when it comes, not found later among many.

set -e
here=$(cd "$(dirname "$0")" && pwd)
. "${GNUSTEP_MAKEFILES:-/System/Library/Makefiles}/GNUstep.sh"
if command -v gmake > /dev/null 2>&1; then
  make=gmake
else
  make=make
fi
log=$(mktemp "${TMPDIR:-/tmp}/menu-build.XXXXXX")
status=0
# The libraries Menu links from this tree come first: an installed copy
# may predate them (the makefiles prefer the tree's build when it exists).
for dir in ../../Libraries/StatusBar ../../Libraries/BacklightBackend \
    .. AB Clients Perf Unit; do
  [ -f "$here/$dir/GNUmakefile" ] || continue
  echo "== Menu/Tests/$dir"
  jobs=-j4
  if [ "$dir" = Unit ]; then
    # Its tools share object directories (see its GNUmakefile).
    jobs=-j1
  fi
  if ! (cd "$here/$dir" && "$make" $jobs messages=yes) > "$log" 2>&1; then
    cat "$log"
    echo "FAIL: $dir does not build"
    status=1
    continue
  fi
  # Case kept: compilers and make say "warning:"; gnustep-make's
  # resource rule echoes its own "Warning: ... not found" text with
  # messages=yes, which is no warning.
  if grep "warning:" "$log"; then
    echo "FAIL: $dir builds with warnings"
    status=1
  fi
done
rm -f "$log"
exit $status
