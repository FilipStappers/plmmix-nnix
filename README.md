# PL/MMIX and NNIX

Two literate programs for Donald Knuth's MMIX computer, with their books:

* **PL/MMIX** — a PL/360-style systems language for MMIX in which every
  construct maps one-to-one onto MMIX instructions. Its tools — the
  *tangler*, the *compiler*, and the *weaver* — are themselves written in
  PL/MMIX and run as MMIX programs in Knuth's `mmix` simulator. The
  toolchain is self-hosting.
* **NNIX** — a small Unix-like operating system for MMIX, written in
  PL/MMIX as one continuous literate program: kernel, file system, shell,
  userland tools, and a small windowing system. It boots on Knuth's
  `mmmix` pipeline simulator, extended with disk, terminal, and
  framebuffer devices.

## The books

| Book | File |
|------|------|
| *The PL/MMIX Manual* — the language, its literate tools, and the woven sources of the tangler, compiler, and weaver | [`books/plmmix-manual.pdf`](books/plmmix-manual.pdf) |
| *NNIX* — the operating system, woven from its literate source | [`books/nnix-book.pdf`](books/nnix-book.pdf) |

Each book is typeset from the same `.plw` sources this repository carries.

## Repository layout

```
books/                  the two PDFs
plmmix/                 the PL/MMIX toolchain
  plmmix.sh             tangle + compile + assemble + run a program
  weave.sh              weave a .plw into LaTeX (and optionally PDF)
  rebuild-toolchain.sh  rebuild the three tools from source and check them
  src/                  the tool webs (.plw): tangler, compiler, weaver,
                        their shared library, and their host heap backends
  toolchain/            the tools as MMIX objects: plmmix-tangle.o,
                        plmmix-compiler.o, plmmix-weave.o
  examples/             gcd.plw, tpk.plw (+ tpk.input), debug_directive_demo.plw
nnix/                   the NNIX distribution: boot it, rebuild its kernel
  README.md             details of the NNIX package
  build-sim.sh          build the simulator and host tools from CWEB
  run.sh                boot NNIX
  build-kernel.sh       rebuild the kernel image from the .plw sources
  src/                  kernel modules, userland, standard library, GUI (.plw)
  image/                prebuilt kernel image and disk image
  sim/                  MMIXware CWEB sources with the NNIX device backends
  tools/                two host-side build steps, in CWEB
  toolchain/            the PL/MMIX tangler and compiler objects it uses
```

## Prerequisites

* **MMIXware** — Knuth's `mmix`, `mmixal`, and `mmotype`, on your `PATH`.
  Get the sources from <https://www-cs-faculty.stanford.edu/~knuth/mmix.html>
  and build them with CWEB (`ctangle`) and a C compiler. Every script
  also honours the `MMIX`, `MMIXAL`, and `MMOTYPE` environment variables
  if you prefer not to touch your `PATH`.
* **CWEB** (`ctangle`) and a **C compiler** — to build the NNIX simulator.
* A **POSIX shell**. On Windows use WSL, Cygwin, or MSYS2; the NNIX
  simulator's terminal backend needs `termios`/`select`.
* Optional: **pdflatex** and **makeindex** to typeset woven sources.

Nothing else: no Python, no package manager. All PL/MMIX processing is
done by the PL/MMIX tools themselves, running in `mmix`.

## PL/MMIX quick start

```sh
cd plmmix
./plmmix.sh examples/tpk.plw -fexamples/tpk.input   # Knuth's TPK algorithm
./plmmix.sh examples/gcd.plw; echo "exit status $?" # gcd(1071, 462) = 21
PDF=1 ./weave.sh examples/tpk.plw                   # examples/tpk.pdf
```

`plmmix.sh` runs the pipeline the manual describes under *Running the
tools*; by hand it is

```sh
mmix -fprog.plw toolchain/plmmix-tangle.o   prog.plw > prog.plm  # tangle
mmix -fprog.plm toolchain/plmmix-compiler.o prog.plm > prog.mms  # compile
mmixal -b 200 -o prog.mmo prog.mms                               # assemble
mmix prog.mmo                                                    # run
```

Each tool reads its source on standard input (`mmix -f`), takes the
source's name as its argument for its messages, and writes its result to
standard output. Errors appear as `PLMMIX-ERROR file:line: message` with a
nonzero exit status. Treat any `mmixal` warning as an error; the scripts
do.

### Rebuilding the toolchain

```sh
cd plmmix
./rebuild-toolchain.sh
```

tangles and compiles each tool web in `src/` with the shipped tools and
checks the new objects against `toolchain/`; with the sources unchanged
they are identical (apart from the creation time `mmixal` stamps into
each object). After you change a tool, `INSTALL=1 ./rebuild-toolchain.sh`
puts the new objects in place; run it a second time to let the new
compiler compile itself.

## NNIX quick start

```sh
cd nnix
./build-sim.sh     # build bin/mmmix-nnix and the host tools (once)
./run.sh           # boot NNIX; Ctrl-] quits the simulator
```

The kernel mounts the disk image and starts the shell. Try `about`,
`ls /`, and `edit`; `sync` writes your changes back to the disk image.
The disk also carries the PL/MMIX toolchain, so you can tangle and
compile programs inside NNIX.

After changing anything under `nnix/src/modules/`, rebuild the kernel and
boot it:

```sh
./build-kernel.sh && ./run.sh
```

See [`nnix/README.md`](nnix/README.md) for the full build pipeline, what is
shipped prebuilt, and the simulator's environment variables.

## Licence

The MMIXware sources under `nnix/sim/` are © Donald E. Knuth, modified as
change files; see `nnix/sim/boilerplate.w` for their terms.
