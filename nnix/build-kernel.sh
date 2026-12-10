#!/bin/sh
# Rebuild the NNIX kernel image (image/nnix.hex) from the PL/MMIX literate
# source in src/, using the golden PL/MMIX toolchain objects in toolchain/
# running under Knuth's mmix simulator.
#
# Needs: mmix, mmixal, and mmotype (MMIXware) on PATH -- override with the
# MMIX/MMIXAL/MMOTYPE environment variables -- plus bin/mmo2hex and
# bin/mms-mmmix-compat, which ./build-sim.sh builds.
set -e
cd "$(dirname "$0")"
MMIX="${MMIX:-mmix}"
MMIXAL="${MMIXAL:-mmixal}"
MMOTYPE="${MMOTYPE:-mmotype}"

for t in bin/mmo2hex bin/mms-mmmix-compat; do
  if [ ! -x "$t" ]; then
    echo "build-kernel: $t missing -- run ./build-sim.sh first" >&2
    exit 1
  fi
done

mkdir -p build

# 1. Concatenate the kernel modules in manifest order into one literate file.
: > build/nnix-kernel.plw
while IFS= read -r f; do
  case "$f" in ''|'#'*) continue;; esac
  cat "src/$f" >> build/nnix-kernel.plw
done < src/kernel-modules.txt

# 2. Literate source -> PL/MMIX program (golden tangle, run under mmix).
"$MMIX" -fbuild/nnix-kernel.plw toolchain/plmmix-tangle.o \
  build/nnix-kernel.plw > build/nnix-kernel.plm

# 3. PL/MMIX program -> MMIXAL assembly (golden compiler, run under mmix).
"$MMIX" -fbuild/nnix-kernel.plm toolchain/plmmix-compiler.o \
  build/nnix-kernel.plm > build/nnix-kernel.mms

# 4. Rewrite kernel-window addresses into their physical aliases for mmmix.
bin/mms-mmmix-compat < build/nnix-kernel.mms > build/nnix-kernel-mmmix.mms

# 5. Assemble.
"$MMIXAL" -b 200 -o build/nnix-kernel.mmo build/nnix-kernel-mmmix.mms

# 6. Object listing -> mmmix hex memory image.
"$MMOTYPE" build/nnix-kernel.mmo | bin/mmo2hex > image/nnix.hex

# 7. Record the boot entry: the physical alias of the kernel's Main symbol.
main=$("$MMOTYPE" build/nnix-kernel.mmo \
  | sed -n 's/^ *Main *= *#\([0-9a-fA-F]*\).*/\1/p' | head -n 1)
if [ -z "$main" ]; then
  echo "build-kernel: Main symbol not found in kernel object" >&2
  exit 1
fi
low=$(printf '%s' "$main" | tail -c 8)
printf '80000000%s\n' "$low" > image/boot-entry.txt

echo "Kernel image rebuilt: image/nnix.hex (boot entry $(cat image/boot-entry.txt))"
