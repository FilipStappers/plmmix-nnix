#!/bin/sh
# Boot NNIX interactively: the kernel image from image/nnix.hex, the
# filesystem from image/nnix-disk.img, your terminal as the console.
# Press Ctrl-] to quit the simulator.
#
# Needs bin/mmmix-nnix -- run ./build-sim.sh first.
set -e
cd "$(dirname "$0")"
if [ ! -x bin/mmmix-nnix ]; then
  echo "run: bin/mmmix-nnix missing -- run ./build-sim.sh first" >&2
  exit 1
fi
# The disk ships compressed; the first boot unpacks it. From then on the
# unpacked image is the live disk, and `sync` inside NNIX writes to it.
if [ ! -f image/nnix-disk.img ]; then
  gzip -dc image/nnix-disk.img.gz > image/nnix-disk.img
fi
entry=$(cat image/boot-entry.txt)
NNIX_MMMIX_DISK="image/nnix-disk.img"
export NNIX_MMMIX_DISK
exec bin/mmmix-nnix "-t$entry" image/mmmix.cfg image/nnix.hex
