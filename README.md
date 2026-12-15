# Stack bounds for MMIX: register-stack page faults without special cases

This branch of [PL/MMIX and NNIX](#about-this-repository) is a proposal for
an old MMIX problem, the page fault taken by the register stack, described on
the MMIX proposals page [*MMIX Page Faults*](https://mmix.cs.hm.edu/proposals/pagefault.html).
It comes with a working implementation:

* a change to Knuth's pipeline simulator `mmmix` (`nnix/sim/mmix-pipe.ch`),
* the NNIX operating system rewritten on top of it (`nnix/src/modules/`),
* tests at both levels: bare-simulator edge tests
  (`nnix/tests/stackbounds/`) and NNIX programs that grow, overflow and
  abuse their register stacks.

The idea in one sentence: **rC holds the bounds of the register stack, and
the processor refuses, precisely and restartably, any instruction that would
take the stack outside them, while leaving room above rO for one trap's
`SAVE`.** A trap handler can then always begin with `SAVE`, as MMIX handlers
want to, and stack growth becomes an ordinary event handled after a normal
kernel entry.

The `main` branch carries NNIX as it was before this change, with the books.
The books on this branch are those of `main`, so their chapters on traps and
processes describe the older design.

## Contents

1. [The problem](#1-the-problem)
2. [The rule](#2-the-rule)
3. [Why the numbers are what they are](#3-why-the-numbers-are-what-they-are)
4. [What happens on a stop](#4-what-happens-on-a-stop)
5. [What an operating system does](#5-what-an-operating-system-does)
6. [The simulator change](#6-the-simulator-change)
7. [NNIX on the stack bounds](#7-nnix-on-the-stack-bounds)
8. [Tests](#8-tests)
9. [Comparison with the other proposals](#9-comparison-with-the-other-proposals)
10. [How the design came about](#10-how-the-design-came-about)
11. [Open questions](#11-open-questions)
12. [Trying it](#12-trying-it)

## 1. The problem

The problem and four earlier proposals are set out on
[*MMIX Page Faults*](https://mmix.cs.hm.edu/proposals/pagefault.html); this section restates it.

MMIX keeps the top of a procedure-call stack in its register ring. When the
ring fills, the oldest registers are *spilled* to memory at rS; when a `POP`
needs them back they are *filled* from below rS. The memory above rS, in
segment 1 of a process's address space, is the register stack proper, and it
grows like any stack: an operating system maps pages there on demand.

The trouble is where the spill happens. Almost any instruction can cause
one: `PUSHJ`, but also a plain `SET $3,5` that turns a marginal register
into a local and pushes the ring over its edge. When that spill reaches an
unmapped page, the trap handler starts on a ring that is full and a stack
whose next page is missing. The first thing every MMIX handler wants to do,
`SAVE`, writes the whole register stack out, onto that missing page. Inside
the handler interrupts are off (rK = 0), so the stores are not trapped: in
`mmmix` they are dropped, and the registers are lost. Even a `PUSHJ` in the
handler can spill. So the handler must repair the fault with no calls and
almost no registers, before it can save anything.

`main`'s NNIX does exactly that: a hand-written repair that runs ahead of the
kernel entry, with no `PUSHJ` and no `SAVE`, using Knuth's *continuation
page* (the page rC names, where a spill that finds its page unwritable is
sent) to catch its own spills. It works, but it is the most delicate code in
the kernel, and every other part of the trap handler must tiptoe around it.

## 2. The rule

rC (special register 8) holds the **stack bounds**:

```
 63                                        13 12            0
┌────────────────────────────────────────────┬───────────────┐
│ u: upper end of the stack, a multiple of   │ n: pages - 1  │
│    8192                                    │               │
└────────────────────────────────────────────┴───────────────┘
```

* the **floor** is `u − 8192·(n + 1)`: the bounds span 1 to 8192 units of
  8192 bytes, so at most 64 MiB, and there is always a floor;
* the **ceiling** is `u − 2160`;
* **the operating system promises** that everything from the floor up to `u`
  is mapped and writable;
* **the processor keeps** the register stack between floor and ceiling:

  ```
  floor  ≤  rS  ≤  rO  ≤  ceiling  =  u − 2160
  ```

* rC = 0 turns the mechanism off, and so does masking the `STACK_OVERFLOW`
  bit (bit 7 of the lower half of rK, the old `rQ` stack-overflow bit).

The checks, made only when the bit is enabled in rK and rC ≠ 0:

| Instruction | Check |
|---|---|
| `PUSHJ`, `PUSHGO` | the new rO is at most the ceiling |
| `SAVE` | its *final* rO is at most the ceiling |
| a fill (in `POP`, and at the end of `UNSAVE`) | the address loaded is not below the floor |
| every load of an `UNSAVE` | the address loaded is not below the floor |
| `UNSAVE`, before anything else | the address in `$Z` lies between floor and ceiling |

Nothing else needs checking:

* **Spills** go to addresses below rO, and rO is already bounded.
* **Other instructions** may cause spills, but none of them moves rO:
  only `PUSHJ`, `PUSHGO`, `SAVE`, `POP` and `UNSAVE` do.

The unit is 8192 bytes whatever page size rV defines. So rC means the same
with or without address translation, and a larger page simply holds several
units.

## 3. Why the numbers are what they are

**2160 bytes.** A trap handler's first `SAVE` writes, above rO:

* the rL local registers,
* rL itself,
* the 256 − G global registers,
* thirteen special registers (rB, rD, rE, rH, rJ, rM, rR, rP, rW, rX, rY,
  rZ, and rA packed with rG).

That is L + 1 + (256 − G) + 13 = 270 + L − G octabytes, and since MMIX
never lets L exceed G, it is at most **270 octabytes = 2160 bytes**. The
bound follows from the architecture alone, not from the size of the register
ring: a ring of 256, 512 or 1024 registers needs the same reserve, because
the registers that are spilled during the `SAVE` lie *below* rO, inside the
bounds, and the rest go above it into those 270 octabytes.

So if the interrupted program had rO at or below the ceiling, the handler's
`SAVE` ends at or below `u`, entirely in memory the system promised. And
the handler's `SAVE` itself is never checked (rK = 0 inside handlers), so it
cannot be stopped either.

**The floor.** The ceiling alone is not enough, because `UNSAVE` can move
the stack anywhere. Its first step sets rO and rS to the address in `$Z`,
before it has loaded anything. A program that `UNSAVE`s a context it made
up, at an address of its choosing, would put the next trap's `SAVE` wherever
it liked. So `UNSAVE` checks `$Z` against both bounds, and each of its loads
against the floor. `POP` is milder: a fill into unmapped memory faults
before rS moves, so only memory that is readable but not writable below the
stack is at risk. But once there is a floor for `UNSAVE`, checking fills
costs nothing.

**The count in the low bits.** Because `u` is a multiple of 8192, rC's low
13 bits are free. A count there gives the floor with no second register;
all 32 special-register numbers are taken. The count is stored less one, so
that an enabled rC is always closed at both ends: an encoding in which 0
meant "no floor" would bring back the `UNSAVE` problem whenever it was used.

**Why rC.** In MMIX as published, rC is the *continuation register*: a
spill to an unwritable page goes to the page it names instead. With the
bounds, a spill can never reach an unwritable page (it lies below rO, which
lies below the ceiling, inside the promised stretch), so the continuation
page is not needed and rC is free for this.

## 4. What happens on a stop

An instruction that would break the rule raises `STACK_OVERFLOW` in rQ, and
the ordinary dynamic-trap machinery takes over, precisely:

* `PUSHJ`, `PUSHGO` and `SAVE` are stopped **before they do anything**. rXX
  holds the instruction with ropcode `RESUME_AGAIN`, rWW the address after
  it, and `RESUME 1` runs it again once the handler has moved the bounds.
* `POP` and `UNSAVE` move the stack one load at a time, and **each load is a
  step of its own**. When a later load is stopped, the earlier ones have
  happened, and they leave a consistent state. The handler sees rO and rS
  where the stopped load left them, still inside the bounds.

So the guarantee is not that every instruction is atomic, but two simpler
properties:

* **Safety**: every state a trap can observe has floor ≤ rS ≤ rO ≤ ceiling,
  so the entry `SAVE` is always safe.
* **Restartability**: the stopped instruction can go on once the cause is
  dealt with.

The opcode in rXX tells the handler which end was reached: only `POP`
(#F8) and `UNSAVE` (#FB) reach the floor; `PUSHJ` (#F2, #F3), `PUSHGO`
(#BE, #BF) and `SAVE` (#FA) reach the ceiling, and so can `UNSAVE`.

## 5. What an operating system does

* **Create** each register stack with bounds covering its first page.
* **Grow** on a stop from `PUSHJ`, `PUSHGO` or `SAVE`: map the page at `u`,
  add `#2001` to rC (`u` up a page, one page more), and resume. This runs
  after a perfectly normal kernel entry: the handler has done its `SAVE`, it
  may call procedures, take locks, allocate frames, even sleep. Before the
  count would pass 8191, move the floor up instead, or refuse to grow.
* **Refuse** a stop from `POP` or `UNSAVE`: the program tried to move its
  stack outside its own bounds. Kill it, or, in a system that supports
  user-level stack switching, give it bounds that cover the new stack.
* **Switch** with the process: keep the bounds per process, put them in rC
  on a context switch, copy them on fork.
* **Establish the rule on every way back to user code.** The resume of an
  interrupted instruction keeps it automatically. But a context the kernel
  builds itself, such as the register frame a signal handler starts on, must
  leave rO at or below the ceiling, or the handler's first instruction can
  be interrupted by a trap whose `SAVE` runs past `u`. Grow the bounds
  first, or defer the delivery.

User code can still switch between coroutine stacks with `SAVE` and
`UNSAVE`, without the kernel, as long as the stacks lie inside the bounds.

A kernel's own handlers run with the bit masked, so nothing is checked
there. That is how a kernel takes a trap near the ceiling, and how it moves
a process to another register stack with its own `UNSAVE`.

## 6. The simulator change

`nnix/sim/mmix-pipe.ch` changes `mmix-pipe.w`, the pipeline of `mmmix`.

**Where the checks sit.** In the dispatcher, where rO and rS (`cool_O`,
`cool_S`) are known for each instruction as it enters the pipeline:

* `PUSHJ` and `PUSHGO` check `(cool_O + hole + 1) << 3`, the hole being X,
  or rL when X is a global register;
* `SAVE`, at its first step, checks `(cool_O + L + 270 − G) << 3`, its final
  rO;
* `UNSAVE`, at its first step, checks `$Z` against both bounds; its later
  load steps check `(cool_O − 1) << 3` against the floor;
* the fill (`decgamma`) checks `(cool_S − 1) << 3` against the floor.

**How a stop is made.** The dispatcher puts an interim instruction in front
of the stopped one: it looks like an `incgamma` (the internal spill), goes
to the load/store unit, is nullified there, and once it is the oldest
instruction in the pipeline it sets `STACK_OVERFLOW` in rQ. The ordinary
dynamic-trap logic then interrupts. The fetch buffer still holds the stopped
instruction, which is what makes `RESUME` repeat it. Commit skips the
interim instruction's store.

**A pitfall worth knowing.** The dispatcher renames register X *before* the
special cases for `PUSHJ` run: a `PUSHJ` whose X is a local register has
already linked its destination into the list of speculative local
registers. The stop must undo that renaming before the same control block
can stand for a memory operation; otherwise the two speculative lists get
tangled and the pipeline deadlocks after the first stop.

The whole change is about 220 lines of the change file, most of them CWEB
prose.

## 7. NNIX on the stack bounds

NNIX gives each process a register stack in segment 1, starting in a
bootstrap page that ends at `#2000000000006000`, with a growth window of 64
pages above it, up to `#2000000000086000`. The pages of the window are
registered as zero-fill, so a page is mapped only when it is first needed.
In NNIX terms:

* **boot and exec** put `RS_BOUNDS_INIT` (the bootstrap page) in rC and in
  the process control block (`PCB_RS_BOUNDS_OFF`); fork copies it, and the
  context switch puts it back in rC;
* **the trap handler** (`02-trap.plw`, *Growing the user register stack*)
  runs after the normal entry. It tests the `STACK_OVERFLOW` bit, kills the
  process on a `POP` or `UNSAVE` stop, and otherwise calls `RsBoundsGrow`.
  That procedure maps the page at `u`, adds it to the bounds in rC and the
  PCB, and answers 0 when the window is exhausted, which kills the runaway
  process with status 139.
* **signal delivery** (`05-process.plw`, `ProcessDeliverSignal`) starts a
  handler on a register frame just above the interrupted program's saved
  window, so the handler's rO is up to about 2 KB higher than the program's.
  It calls `RsBoundsGrow` first when that would pass the ceiling (one page
  is always enough), and leaves the signal pending when no page can be
  added.

Compared with `main`, the call-free repair ahead of the kernel entry is
gone, and with it the continuation page, the scratch save area, and the
`GO`-entered frame allocator it needed. The trap module is about 300 lines
shorter, and the growth is an ordinary procedure call.

## 8. Tests

**Edge tests on the bare simulator**: `nnix/tests/stackbounds/run-stackbounds.py`.
It generates one MMIX program, a small kernel plus a user program of 29
tests, runs it on `mmmix` with register rings of 256, 512 and 1024 entries,
and compares what happens with what each test expects. The kernel maps four
pages of bounds and more pages beyond them, so every stop it sees is a
logical one, not a fault. It grows the bounds after a `PUSHJ`, `PUSHGO` or
`SAVE` stop and ends the test after a `POP` or `UNSAVE` stop. It logs each
stop, and at every trap it checks that its own entry `SAVE` stayed between
floor and `u`. A kernel service moves the user's register stack to an
exact rO, which is what makes the boundary cases exact to the octabyte.

| Test | Expected |
|---|---|
| `SAVE` ending exactly at the ceiling, for (rG, rL) = (32, 0), (32, 32), (40, 40), (64, 10), (128, 64), (128, 128), (250, 0), (250, 100), (250, 249) | no stop |
| the same `SAVE`s one octabyte higher | one stop, then success |
| `PUSHJ` and `PUSHGO` with a local X, `PUSHJ` with a global X (hole = rL), exactly to the ceiling | no stop |
| the same one octabyte higher | one stop, then success |
| `POP` whose hole count, 0, lies at the floor | no stop |
| `POP` whose hole count, 5, needs fills from below the floor | stopped |
| `UNSAVE` with `$Z` one octabyte above the ceiling, in mapped memory | stopped, rO unchanged |
| `UNSAVE` of a real context whose top is exactly at the ceiling | no stop |
| `UNSAVE` of a real 142-octabyte context whose top is 100 octabytes above the floor, with valid data below the floor too | the first loads succeed, a later one is stopped with rO at the floor |

All 29 pass with each ring size, with the same 15 stops, and no trap entry
writes outside the bounds. On the unpatched simulator the stops never come,
and one trap entry there does write outside the bounds.

**NNIX programs** (in `nnix/src/userland/`):

* `rsgrow` recurses 300 to 412 levels deep, a system call at the bottom of
  each, every frame checking its locals after its call: the stack grows
  through several pages and the program never notices.
* `rsoverflow` recurses without end and is killed with status 139 when the
  window is exhausted.
* `rsunsave` saves and unsaves its own registers, which works, then
  `UNSAVE`s a "context" in its code page: the machine stops the `UNSAVE`
  before the stack moves, and the kernel kills the program. On a simulator
  with only the ceiling, the same `UNSAVE` succeeds and the program never
  exits.
* `sigedge` climbs until rO is less than 64 bytes below the ceiling and
  spins there until an alarm's handler runs; the handler checks that it
  starts with rO + 2160 ≤ `u`. Without the signal-delivery growth it does
  not.

The development repository runs these, and the rest of the NNIX test
suite, as part of its smoke tests; the full suite passed (273 tests) before
the last two changes (the signal fix and the count encoding), and the quick
suite and the stack and signal tests after them.

## 9. Comparison with the other proposals

[*MMIX Page Faults*](https://mmix.cs.hm.edu/proposals/pagefault.html) lists four earlier answers. The table puts
them side by side with this proposal and with its own first version (a
limit on rS, see §10); the notes after it give each in a few sentences.

| | Proposal 1 (the page's own) | Proposal 2 (Asmussen) | Proposal 3 (Knuth) | Proposal 4 (Ruckert) | Spill limit (our first version) | **Stack bounds (this branch)** |
|---|---|---|---|---|---|---|
| **Mechanism** | $255 names a physical save area for $0–$31; rO checked by translation whenever it changes | `SAVE`/`UNSAVE` can switch to a kernel stack named by rSS | a faulting spill never interrupts: it goes to a preallocated page (rC), the interrupt comes on the next instruction | page faults are normal events with their own trap registers, even inside the OS | rC limits spills (rS); a spill at the limit traps first | rC holds floor and `u`; rO kept ≤ `u` − 2160, fills and `UNSAVE` kept ≥ floor |
| **New registers** | none | rSS | none (rC reused as continuation register) | rBBB, rWWW, rXXX, rZZZ | none (rC reused) | none (rC reused) |
| **New instruction forms or context format** | none | `SAVE $X,1`, `UNSAVE 1,$Z`; switch flag kept in the saved rA/rG word | none | a page-fault bit in rK | none | none |
| **Restriction on programs** | rL ≤ 224 | none | none | none | none | none |
| **Handler's entry** | has $0–$30 after storing them to the save area; no `SAVE` until it re-enables faults | `SAVE $255,1` onto the kernel stack | starts with the stack page missing: must repair it without `PUSHJ` or `SAVE` | entered at rT with the fault as an event | ordinary `SAVE`, within a reserve kept above the limit | ordinary `SAVE`, always within the bounds |
| **Operating system must** | keep the stack mapped up to rO; run with page faults off, checking user addresses by hand | give each process a large enough kernel stack | keep the continuation page and repair in place before the entry | handle faults anywhere, masking where unwanted | keep the ring's size plus globals and specials mapped above the limit | keep floor to `u` mapped and writable; grow at a stop |
| **Depends on the register-ring size** | no | no | no | no | yes: 493 octabytes above the limit for 256 registers, more for larger rings | no: 270 octabytes, from L ≤ G |
| **`UNSAVE` of a made-up context** | not addressed | not addressed | not addressed | not addressed | not caught | stopped (floor and ceiling) |
| **Stated drawbacks** | page faults disabled in the OS; rL restriction | "pretty complicated"; kernel-stack size | a larger or stricter OS | design unfinished | ring-dependent reserve; user `SAVE` unchecked; `UNSAVE` anywhere | the OS keeps one contiguous stretch per stack (see Proposal 2) |
| **Implemented** | — | in GIMMIX (per the page) | in `mmix-pipe`; `main`'s NNIX | — | NNIX branch, superseded | this branch: `mmmix` + NNIX, with tests |

**Why we prefer stack bounds.**

* **It makes the hard case disappear instead of handling it.** With
  Proposal 3 every handler may start on a missing page, and `main`'s NNIX
  needs its most delicate code, a call-free repair ahead of the entry, for
  that. With the bounds that state cannot arise: the entry `SAVE` always
  fits, and growth is an ordinary procedure called after a normal entry.
  NNIX's trap module became about 300 lines shorter.
* **It adds nothing to the architecture's surface.** There are no new
  registers, no new instruction forms, no change to the saved context, and
  no new restriction on programs. Proposal 2 needs rSS and a `SAVE` switch,
  Proposal 4 four registers, and Proposal 1 a limit on rL.
* **Its one constant follows from the architecture.** 2160 bytes is 270
  octabytes, the largest `SAVE`, which follows from L ≤ G. It does not
  depend on the size of the register ring, unlike the spill limit we tried
  first.
* **It closes the `UNSAVE` hole**, which none of the other proposals
  addresses: a program cannot move its stack outside its bounds.
* **It is small and tested.** About 220 lines of change file in
  `mmix-pipe`, with edge tests to the octabyte under three ring sizes, and a
  full operating system running on it.

The trade-off is the one Proposal 2 avoids. Here the kernel saves onto the
user's stack, so it must keep a contiguous writable stretch for each
register stack. For MMIX, a teaching architecture whose handlers are meant
to begin with `SAVE`, we think that is the right price.

In more detail:

* **Proposal 1** (the page's own): $255 points to a physical save area for
  $0 to $31, rL is restricted to at most 224 so the handler always has
  registers, and the stack must be mapped up to rO, with page faults
  disabled inside the OS. Stack bounds need no restriction on rL and no
  physical save area, and the kernel may take page faults on user memory
  after its entry as usual.
* **Proposal 2** (Nils Asmussen): a kernel-stack register rSS and a switch
  in `SAVE`/`UNSAVE`, so the handler saves onto a stack the kernel owns.
  This decouples the kernel from the user's mappings, which stack bounds do
  not: here the kernel must keep a contiguous writable stretch for each
  process. In exchange, stack bounds add no register, no instruction
  variant, and nothing to the saved-context format.
* **Proposal 3** (Donald E. Knuth): spills never interrupt; a faulting spill
  goes to a preallocated physical page and the interrupt comes on the next
  instruction. This is what `mmix-pipe` implements as the continuation page,
  and what `main`'s NNIX builds on. It works, but the handler still starts
  on a missing page and must repair it without calls; stack bounds remove
  that situation instead of handling it.
* **Proposal 4** (Martin Ruckert): page faults as normal events with their
  own four trap registers, interrupting even inside the OS. Stack bounds
  need no new registers and keep the handler's entry trap-free.

In short, stack bounds trade one promise from the operating system (keep
the bounded stretch mapped) for an entry `SAVE` that can never fault, using
no new registers, no new instructions, no change to the saved-context
format, no restriction on rL, and nothing that depends on the size of the
register ring.

## 10. How the design came about

The first prototype put a *limit* on spills, rS, instead of rO. A review
found three holes in it:

1. the reserve above the limit depended on the size of the register ring;
2. a user `SAVE` was not checked, since its stores are not spills;
3. `UNSAVE` could put the stack anywhere.

Checking rO at the instructions that move it, with the 270-octabyte reserve,
fixes the first two; the floor fixes the third. A second review proposed
storing the count less one, so that there is always a floor, and found the
signal-delivery case of §5 and §7. A test reproduced it before the fix and
passes after it.

## 11. Open questions

1. **Latching when masked.** MMIX latched a masked stack overflow in rQ.
   Here nothing happens when the bit is masked: inside a handler the bounds
   are the handler's business. Should a masked hit still be latched?
2. **Scattered coroutine stacks.** The bounds describe one contiguous
   stretch, so user coroutines must carve their stacks out of it. A system
   with stacks scattered through memory must change rC on every switch,
   which only the kernel can do.
3. **The 64 MiB limit.** 13 bits of 8192-byte units. Scaling by rV's page
   size was considered and rejected, so that rC does not depend on address
   translation.

## 12. Trying it

Everything below runs in `nnix/` and needs what `main` needs: CWEB, a C
compiler, the MMIXware binaries, and a POSIX shell (WSL, Cygwin or MSYS2 on
Windows).

```sh
cd nnix
./build-sim.sh                 # bin/mmmix-nnix, with the stack bounds
./run.sh                       # boot NNIX; Ctrl-] quits
python3 tests/stackbounds/run-stackbounds.py   # the 29 edge tests (needs Python)
```

The edge tests are the one part of the package that needs Python; they use
`bin/mmmix-nnix` and `bin/mmo2hex` from `build-sim.sh`, and `mmixal` and
`mmotype` from your `PATH` (or the `MMIXAL` and `MMOTYPE` variables).

To read the code: the rule and its implementation are in
`nnix/sim/mmix-pipe.ch` (search for *stack bounds*); the kernel side is in
`nnix/src/modules/02-trap.plw`, section *Growing the user register stack*,
and `05-process.plw`, `ProcessDeliverSignal`.

---

# About this repository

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
  tests/stackbounds/    the stack-bounds edge tests (this branch only)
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

Nothing else: no Python, no package manager. (On this branch the
stack-bounds edge tests are the one exception; they need Python 3.) All PL/MMIX processing is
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
