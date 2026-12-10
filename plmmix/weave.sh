#!/bin/sh
# Weave a literate PL/MMIX source into a typeset document.
#
#   ./weave.sh prog.plw          -> prog.tex (a complete LaTeX document)
#   PDF=1 ./weave.sh prog.plw    -> also prog.pdf, via pdflatex + makeindex
#
# Needs: mmix (MMIXware) on PATH -- override with the MMIX environment
# variable; for PDF=1 also pdflatex and makeindex (any TeX Live or MiKTeX).
set -e
here="$(cd "$(dirname "$0")" && pwd)"
MMIX="${MMIX:-mmix}"

if [ $# -ne 1 ]; then
  echo "usage: $0 prog.plw" >&2
  exit 2
fi
src="$1"
dir="$(dirname "$src")"
stem="$(basename "$src" .plw)"

"$MMIX" "-f$src" "$here/toolchain/plmmix-weave.o" "$src" > "$dir/$stem.tex"
echo "woven $dir/$stem.tex"

if [ "${PDF:-0}" = 1 ]; then
  cd "$dir"
  pdflatex -interaction=nonstopmode "$stem.tex" > /dev/null
  makeindex -q "$stem" 2> /dev/null || true
  pdflatex -interaction=nonstopmode "$stem.tex" > /dev/null
  pdflatex -interaction=nonstopmode "$stem.tex" > /dev/null
  echo "typeset $dir/$stem.pdf"
fi
