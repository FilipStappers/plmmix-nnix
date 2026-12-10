#!/bin/sh
# Build the NNIX pipeline simulator (bin/mmmix-nnix) and the two host-side
# build tools (bin/mmo2hex, bin/mms-mmmix-compat) from their CWEB sources.
#
# Needs: ctangle (from CWEB) and a C compiler on PATH. POSIX only -- the
# simulator's terminal and device backends use termios/select, so on Windows
# run this inside WSL, Cygwin, or MSYS2.
set -e
cd "$(dirname "$0")"
CC="${CC:-cc}"
CFLAGS="${CFLAGS:--O2}"

mkdir -p bin

cd sim
ctangle abstime.w
"$CC" $CFLAGS -o abstime abstime.c
./abstime > abstime.h
for w in mmix-arith mmix-io mmix-pipe mmix-config mmix-mem; do
  if [ -r "$w.ch" ]; then ctangle "$w.w" "$w.ch"; else ctangle "$w.w"; fi
  "$CC" $CFLAGS -c "$w.c" -o "$w.o"
done
ctangle mmmix.w mmmix.ch
"$CC" $CFLAGS -o ../bin/mmmix-nnix mmmix.c \
  mmix-arith.o mmix-pipe.o mmix-config.o mmix-mem.o mmix-io.o
cd ..

cd tools
ctangle mmo2hex.w
"$CC" $CFLAGS -o ../bin/mmo2hex mmo2hex.c
ctangle mms-mmmix-compat.w
"$CC" $CFLAGS -o ../bin/mms-mmmix-compat mms-mmmix-compat.c
cd ..

echo "Built: bin/mmmix-nnix bin/mmo2hex bin/mms-mmmix-compat"
echo "Next:  ./run.sh boots NNIX; ./build-kernel.sh rebuilds image/nnix.hex"
