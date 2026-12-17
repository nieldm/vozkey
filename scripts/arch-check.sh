#!/bin/bash
# Dependency Rule for the iOS app: files in a bottom layer (ios-app/layers.txt) must not use
# types declared outside that layer. Known violations live in ios-app/arch-baseline.txt.
# Usage: scripts/arch-check.sh [--update-baseline]
set -euo pipefail
cd "$(dirname "$0")/../ios-app"
files_of() { for p in "$@"; do if [ -d "$p" ]; then find "$p" -name '*.swift'; else echo "$p"; fi; done; }
types_in() { [ $# -eq 0 ] && return; grep -hoE '^(public |private |fileprivate |final )*(struct|class|enum|actor|protocol|typealias) [A-Za-z_][A-Za-z0-9_]*' "$@" | awk '{print $NF}' | sort -u; }

all=$(find VozKey -name '*.swift' | sort)
found=$(mktemp)
grep -vE '^\s*(#|$)' layers.txt | while IFS=: read -r layer paths; do
  # shellcheck disable=SC2086
  mine=$(files_of $paths | sort)
  others=$(comm -23 <(echo "$all") <(echo "$mine"))
  # shellcheck disable=SC2086
  forbidden=$(types_in $others | grep -vxF -f <(types_in $mine) || true)
  [ -z "$forbidden" ] && continue
  for f in $mine; do
    for t in $forbidden; do
      if grep -qw "$t" <(sed -E "s#//.*##" "$f"); then echo "$layer: $f uses $t"; fi
    done
  done
done | sort > "$found"

if [ "${1:-}" = --update-baseline ]; then cp "$found" arch-baseline.txt; echo "Baseline: $(wc -l < arch-baseline.txt | tr -d ' ') known violations"; exit 0; fi
touch arch-baseline.txt
new=$(comm -23 "$found" <(sort arch-baseline.txt))
fixed=$(comm -13 "$found" <(sort arch-baseline.txt))
[ -n "$fixed" ] && printf 'Fixed (remove from arch-baseline.txt):\n%s\n' "$fixed"
[ -n "$new" ] && { printf 'New layer violations:\n%s\n' "$new"; exit 1; }
echo "Layers OK ($(wc -l < "$found" | tr -d ' ') known violations in the baseline)"
