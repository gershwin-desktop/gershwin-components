#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Prints the numbers of two perf.sh results side by side with their ratio,
# such as the baseline and a Menu with a change.
#
#   sh compare.sh BEFORE AFTER
#       BEFORE and AFTER are each a perf.json, a baseline.json (its "mean"
#       is used) or a Menu binary (measured with perf.sh first, BEFORE
#       first).  Ratio is after / before: below 1 is better for every
#       number.
#   sh compare.sh --baseline RUN1.json RUN2.json
#       prints a baseline.json: both runs, their mean and the spread of each
#       number (|a - b| / mean, in percent).

here=$(cd "$(dirname "$0")" && pwd)

usage() {
  echo "usage: $0 BEFORE AFTER | --baseline RUN1.json RUN2.json" >&2
  exit 64
}

# flatten FILE: "path.to.key value" for every number of a JSON file that
# perf.sh or this script wrote (one key per line, or one-line objects).
flatten() {
  awk '
    function name(k,   i, p) {
      p = ""
      for (i = 1; i <= d; i++) { if (stack[i] != "") { p = p stack[i] "." } }
      return p k
    }
    inarray { if ($0 ~ /\]/) { inarray = 0 } next }
    {
      line = $0
      while (length(line) > 0) {
        if (match(line, /^[ ,]*"[^"]*" *: *\{/)) {
          k = substr(line, RSTART, RLENGTH); sub(/^[ ,]*"/, "", k); sub(/".*/, "", k)
          stack[++d] = k; line = substr(line, RSTART + RLENGTH); continue
        }
        if (match(line, /^[ ,]*\{/)) { stack[++d] = ""; line = substr(line, RSTART + RLENGTH); continue }
        if (match(line, /^[ ,]*\}/)) { d--; line = substr(line, RSTART + RLENGTH); continue }
        if (match(line, /^[ ,]*"[^"]*" *: *-?[0-9][0-9.eE+-]*/)) {
          kv = substr(line, RSTART, RLENGTH); line = substr(line, RSTART + RLENGTH)
          k = kv; sub(/^[ ,]*"/, "", k); sub(/".*/, "", k)
          v = kv; sub(/^[^:]*: */, "", v)
          print name(k), v; continue
        }
        if (match(line, /^[ ,]*"[^"]*" *: *(\[[^]]*\]|"[^"]*"|null|true|false)/)) {
          line = substr(line, RSTART + RLENGTH); continue
        }
        if (match(line, /^[ ,]*"[^"]*" *: *\[/)) { inarray = 1; break }
        break
      }
    }' "$1"
}

# numbers FILE: the flat numbers of a perf.json, or the mean of a baseline.
numbers() {
  if grep -q '^  "mean": {' "$1"; then
    flatten "$1" | sed -n 's/^mean\.//p'
  else
    flatten "$1"
  fi
}

# Counts and settings, not measurements.
measured() {
  grep -vE '\.(count|missed_wm) |^(storm_seconds|storm_switches|ticks_per_second) '
}

# result ARG ROLE: a JSON file for ARG, measuring a binary first.
result() {
  if [ -f "$1" ] && [ ! -x "$1" ]; then
    echo "$1"
    return 0
  fi
  if [ ! -x "$1" ]; then
    echo "compare.sh: $1 is neither a JSON file nor an executable" >&2
    exit 64
  fi
  dir=$scratch/$2
  if ! sh "$here/perf.sh" "$1" "$dir" > "$scratch/$2.out" 2>&1; then
    echo "compare.sh: perf.sh did not complete for $1 (see $dir/logs)" >&2
    keep=1
  fi
  echo "$dir/perf.json"
}

cmd_baseline() {
  [ $# -eq 2 ] || usage
  bin=$(sed -n 's/^  "binary": \(".*"\),$/\1/p' "$1")
  d1=$(sed -n 's/^  "date": \(".*"\),$/\1/p' "$1")
  d2=$(sed -n 's/^  "date": \(".*"\),$/\1/p' "$2")
  flatten "$1" > "${TMPDIR:-/tmp}/perf-base.$$.1"
  flatten "$2" > "${TMPDIR:-/tmp}/perf-base.$$.2"
  awk -v bin="$bin" -v d1="$d1" -v d2="$d2" -v f1="${TMPDIR:-/tmp}/perf-base.$$.1" -v f2="${TMPDIR:-/tmp}/perf-base.$$.2" '
    BEGIN {
      while ((getline line < f1) > 0) { split(line, a, " "); n++; key[n] = a[1]; v1[a[1]] = a[2] }
      while ((getline line < f2) > 0) { split(line, a, " "); v2[a[1]] = a[2]; seen2[a[1]] = 1 }
      print "{"
      printf "  \"binary\": %s,\n  \"dates\": [%s, %s],\n", bin, d1, d2
      for (r = 1; r <= 4; r++) {
        label = (r == 1) ? "run1" : (r == 2) ? "run2" : (r == 3) ? "mean" : "spread_pct"
        printf "  \"%s\": {\n", label
        out = 0
        for (i = 1; i <= n; i++) {
          k = key[i]
          if (r == 1) { v = v1[k] }
          else if (!seen2[k]) { continue }
          else if (r == 2) { v = v2[k] }
          else if (r == 3) { v = sprintf("%.1f", (v1[k] + v2[k]) / 2) }
          else {
            m = (v1[k] + v2[k]) / 2
            if (m == 0) { continue }
            d = v1[k] - v2[k]; if (d < 0) { d = -d }
            v = sprintf("%.1f", 100 * d / m)
          }
          printf "%s    \"%s\": %s", (out ? ",\n" : ""), k, v
          out = 1
        }
        printf "\n  }%s\n", (r < 4) ? "," : ""
      }
      print "}"
    }'
  rm -f "${TMPDIR:-/tmp}/perf-base.$$.1" "${TMPDIR:-/tmp}/perf-base.$$.2"
}

cmd_compare() {
  [ $# -eq 2 ] || usage
  scratch=$(mktemp -d "${TMPDIR:-/tmp}/perf-compare.XXXXXX")
  keep=0
  before=$(result "$1" before)
  after=$(result "$2" after)
  numbers "$before" | measured > "$scratch/before.flat"
  numbers "$after" | measured > "$scratch/after.flat"
  awk -v nf="$scratch/after.flat" '
    BEGIN { while ((getline line < nf) > 0) { split(line, a, " "); nv[a[1]] = a[2]; has[a[1]] = 1 }
            printf "%-34s %12s %12s %8s\n", "number", "before", "after", "ratio" }
    { k = $1; o = $2
      n = has[k] ? nv[k] : "-"
      r = (has[k] && o + 0 != 0) ? sprintf("%.2f", n / o) : "-"
      printf "%-34s %12s %12s %8s\n", k, o, n, r }
  ' "$scratch/before.flat"
  if [ "$keep" = 1 ]; then
    echo "compare.sh: results kept in $scratch"
  else
    rm -rf "${scratch:?}"
  fi
}

case "${1:-}" in
  --baseline) shift; cmd_baseline "$@" ;;
  ''|-*) usage ;;
  *) cmd_compare "$@" ;;
esac
