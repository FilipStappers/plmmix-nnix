#!/bin/sh
# Tangle, compile, assemble, and run a PL/MMIX program.
#
#   ./plmmix.sh prog.plw [mmix options...]   literate source
#   ./plmmix.sh prog.plm [mmix options...]   plain source (skips the tangle)
#
# The intermediate files land next to the source: prog.plm, prog.mms,
# prog.mmo. Anything after the source name is passed to mmix before the
# object, e.g. ./plmmix.sh examples/tpk.plw -fexamples/tpk.input
#
# Set RUN=0 to stop after assembling.
#
# Needs: mmix and mmixal (MMIXware) on PATH -- override with the MMIX and
# MMIXAL environment variables.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
MMIX="${MMIX:-mmix}"
MMIXAL="${MMIXAL:-mmixal}"
RUN="${RUN:-1}"

if [ $# -lt 1 ]; then
  echo "usage: $0 prog.plw|prog.plm [mmix options...]" >&2
  exit 2
fi
src="$1"; shift
dir="$(dirname "$src")"
base="$(basename "$src")"
stem="${base%.*}"

case "$base" in
  *.plw)
    # Step 1: tangle the literate source into a plain one.
    "$MMIX" "-f$src" "$here/toolchain/plmmix-tangle.o" "$src" \
      > "$dir/$stem.plm"
    plm="$dir/$stem.plm" ;;
  *.plm) plm="$src" ;;
  *) echo "$0: expected a .plw or .plm file, got $src" >&2; exit 2 ;;
esac

# Step 2: compile to MMIXAL assembly.
"$MMIX" "-f$plm" "$here/toolchain/plmmix-compiler.o" "$plm" \
  > "$dir/$stem.mms"

# Step 3: assemble. The generated lines can be longer than mmixal's default
# line buffer, hence -b 200; any mmixal message means the object is not what
# the compiler wrote, so it counts as a failure.
msgs="$(cd "$dir" && "$MMIXAL" -b 200 -o "$stem.mmo" "$stem.mms" 2>&1)" || {
  printf '%s\n' "$msgs" >&2; exit 1; }
if [ -n "$msgs" ]; then
  printf '%s\n' "$msgs" >&2
  echo "$0: mmixal printed a message; treating it as an error" >&2
  exit 1
fi

[ "$RUN" = 0 ] && { echo "built $dir/$stem.mmo"; exit 0; }

# Step 4: run.
exec "$MMIX" "$@" "$dir/$stem.mmo"
