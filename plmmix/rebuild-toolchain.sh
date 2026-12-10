#!/bin/sh
# Rebuild the three PL/MMIX tools from their literate sources with the
# shipped tools, and check that the result is the shipped object.
#
#   ./rebuild-toolchain.sh            rebuild into build/, compare with toolchain/
#   INSTALL=1 ./rebuild-toolchain.sh  ... and copy the new objects into toolchain/
#
# Each tool is built from its web followed by its host heap backend
# (<tool>-heap-host.plw); the web includes the shared library plmmix-lib.plw
# by a path relative to itself, so a copy of the library goes beside the
# joined file. The PL/MMIX toolchain is self-hosting: with unchanged sources
# the rebuilt objects are identical to the shipped ones, apart from the
# creation time mmixal records in each object.
#
# Needs: mmix and mmixal (MMIXware) on PATH -- override with the MMIX and
# MMIXAL environment variables.
set -e
cd "$(dirname "$0")"
MMIX="${MMIX:-mmix}"
MMIXAL="${MMIXAL:-mmixal}"

mkdir -p build
cp src/plmmix-lib.plw build/
status=0
for tool in tangle compiler weave; do
  web="plmmix-$tool"
  echo "== $web"
  cat "src/$web.plw" > "build/$web.plw"
  echo >> "build/$web.plw"
  cat "src/$tool-heap-host.plw" >> "build/$web.plw"
  (
    cd build
    "$MMIX" "-f$web.plw" ../toolchain/plmmix-tangle.o "$web.plw" > "$web.plm"
    "$MMIX" "-f$web.plm" ../toolchain/plmmix-compiler.o "$web.plm" > "$web.mms"
    msgs="$("$MMIXAL" -b 200 -o "$web.o" "$web.mms" 2>&1)" || {
      printf '%s\n' "$msgs" >&2; exit 1; }
    if [ -n "$msgs" ]; then
      printf '%s\n' "$msgs" >&2
      echo "mmixal printed a message; treating it as an error" >&2
      exit 1
    fi
  )
  # mmixal stamps the creation time into bytes 5-8 of the object's preamble;
  # compare everything after it.
  tail -c +9 "build/$web.o" > build/new.tail
  tail -c +9 "toolchain/$web.o" > build/old.tail
  if cmp -s build/new.tail build/old.tail; then
    echo "   build/$web.o is identical to toolchain/$web.o"
  else
    echo "   build/$web.o DIFFERS from toolchain/$web.o"
    status=1
  fi
done

if [ "${INSTALL:-0}" = 1 ]; then
  cp build/plmmix-tangle.o build/plmmix-compiler.o build/plmmix-weave.o toolchain/
  echo "installed the rebuilt objects into toolchain/"
  status=0
fi
exit $status
