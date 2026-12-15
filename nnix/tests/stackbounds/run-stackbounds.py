#!/usr/bin/env python3
"""Edge tests for the stack bounds in rC, run on the bare simulator.

The program is generated: a small kernel and a user program of numbered
tests, each of which puts the register stack at an exact place and runs one
instruction there. The kernel handles a stop as NNIX does: a stop from
PUSHJ, PUSHGO or SAVE adds a page to the bounds and resumes, a stop from POP
or UNSAVE "kills" the test, which resumes at the test's end. Every stop is
logged with the test number, the stopped opcode, rO and rC; at every trap
the kernel checks that its entry SAVE stayed between floor and u. The
runner compares the log with what each test expects, under register rings
of 256, 512 and 1024 entries.

Usage:  python tests/stackbounds/run-stackbounds.py [--mmmix PATH] [-v]

It runs in the NNIX repository and in the NNIX distribution package. In the
package it uses bin/mmmix-nnix and bin/mmo2hex from ./build-sim.sh, and
mmixal and mmotype from PATH (or the MMIXAL and MMOTYPE variables).
"""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PACKAGE = (ROOT / "image" / "mmmix.cfg").exists()   # the distribution package

BUILD = ROOT / "build" / "stackbounds"
if PACKAGE:
    MMIXAL = Path(os.environ.get("MMIXAL", "mmixal"))
    MMOTYPE = os.environ.get("MMOTYPE", "mmotype")
    DEFAULT_MMMIX = ROOT / "bin" / "mmmix-nnix"
    BASE_CFG = ROOT / "image" / "mmmix.cfg"
else:
    MMIXAL = ROOT / "bin" / "mmixal.exe"
    DEFAULT_MMMIX = ROOT / "build" / "slro" / "mmmix-slro.exe"
    BASE_CFG = ROOT / "tests" / "mmmix.cfg"

SEG1 = 0x2000000000000000
FLOOR = SEG1 + 0x2000                 # bounds: 4 pages, floor to u
U = SEG1 + 0xA000
NPAGES = 4
BOUNDS = U | (NPAGES - 1)
RESERVE = 2160
CEIL = U - RESERVE
DATA = 0x6000                         # results page, user and kernel
K_DONE, K_VIOL, K_LOGN, K_CUR, K_ONKILL, K_URO = 0, 8, 16, 24, 32, 40
K_LOG = 0xC0                          # 4 octas an entry
K_MARK = 0x800                        # one octa a test
MAX_LOG = 40

OP_PUSHJ = {0xF2, 0xF3}
OP_PUSHGO = {0xBE, 0xBF}
OP_SAVE = {0xFA}
OP_UNSAVE = {0xFB}
OP_POP = {0xF8}


def set64(reg: str, val: int) -> list[str]:
    val &= (1 << 64) - 1
    return [f"SETH {reg},#{(val >> 48) & 0xFFFF:x}",
            f"ORMH {reg},#{(val >> 32) & 0xFFFF:x}",
            f"ORML {reg},#{(val >> 16) & 0xFFFF:x}",
            f"ORL  {reg},#{val & 0xFFFF:x}"]


class Test:
    """One test: name, user code lines, and the expected stops."""

    def __init__(self, name, code, stops, check=None):
        self.name, self.code, self.stops, self.check = name, code, stops, check


def setup(g: int, l: int, ro: int) -> list[str]:
    """rG = g, rL = l, and the stack moved so that rO = ro."""
    assert 32 <= g <= 250 and 0 <= l <= g
    code = ["PUT  rL,0", f"SETL $250,{g}", "PUT  rG,$250"]
    if l:
        code.append(f"SETL ${l - 1},0")
    code += set64("$255", ro) + ["TRAP 0,2,0"]
    return code


def tests() -> list[Test]:
    out: list[Test] = []
    # SAVE ending exactly at the ceiling, and one octa past it, for several
    # rG and rL, rL = rG included (the largest SAVE, 270 octas).
    for g, l in [(32, 0), (32, 32), (40, 40), (64, 10), (128, 64),
                 (128, 128), (250, 0), (250, 100), (250, 250)]:
        if l == 250:
            l = 249                    # $249 is the highest local below rG=250
        size = 8 * (l + 270 - g)
        for over in (0, 8):
            ro = CEIL - size + over
            code = setup(g, l, ro) + ["SAVE $255,0", "UNSAVE 0,$255"]
            out.append(Test(f"SAVE g={g} l={l} {'+8' if over else 'exact'}",
                            code, [OP_SAVE] if over else []))
    # PUSHJ and PUSHGO with a local X, and PUSHJ with a global X (the hole
    # is then rL), exactly to the ceiling and one octa past it.
    for kind in ("PUSHJ", "PUSHGO", "PUSHJ-global"):
        for over in (0, 8):
            if kind == "PUSHJ-global":
                l, step, call = 5, 6, ["PUSHJ $250,Callee"]
            elif kind == "PUSHJ":
                l, step, call = 4, 4, ["PUSHJ $3,Callee"]
            else:
                l, step, call = 4, 4, ["GETA $250,Callee", "PUSHGO $3,$250,0"]
            ro = CEIL - 8 * step + over
            ops = OP_PUSHGO if kind == "PUSHGO" else OP_PUSHJ
            out.append(Test(f"{kind} {'+8' if over else 'exact'}",
                            setup(250, l, ro) + call, [ops] if over else []))
    # POP: the hole count lies at the floor. With 0 it pops to the floor
    # and is fine; with 5 it must refill registers from below the floor.
    for x in (0, 5):
        # (written after the move, whose own entry SAVE would cover it)
        code = setup(250, 0, FLOOR + 8)
        code += set64("$251", FLOOR) + [f"SETL $252,{x}", "STOU $252,$251,0"]
        code += ["GETA $250,1F", "PUT  rJ,$250", "POP  0,0", "1H SWYM"]
        out.append(Test(f"POP x={x} at the floor", code,
                        [OP_POP] if x else []))
    # UNSAVE above the ceiling, in memory that is mapped: stopped before
    # anything moves.
    ro = FLOOR + 1024
    code = setup(250, 0, ro) + set64("$251", CEIL + 8) + ["UNSAVE 0,$251"]
    out.append(Test("UNSAVE at ceiling+8", code, [OP_UNSAVE],
                    lambda e: e[2] == ro or f"rO at stop {e[2]:#x}, want {ro:#x}"))
    # A real context copied to end exactly at the ceiling: allowed.
    out.append(Test("UNSAVE at the ceiling", setup(250, 3, FLOOR + 1024)
                    + copy_and_unsave(CEIL), []))
    # A real context of 142 octas (rG=128) whose top lies 100 octas above
    # the floor: the first loads are fine, a later one is stopped.
    top = FLOOR + 800
    out.append(Test("UNSAVE crossing the floor", setup(128, 0, FLOOR + 4096)
                    + copy_and_unsave(top), [OP_UNSAVE],
                    lambda e: (FLOOR - 8 <= e[2] < top) or
                    f"rO at stop {e[2]:#x} not between floor-8 and top"))
    return out


def copy_and_unsave(top: int) -> list[str]:
    """SAVE here, copy the context so that its top octa is at |top|, UNSAVE it."""
    return (["GET  $251,rO", "SAVE $255,0", "ADDU $0,$255,8", "SET  $1,$251",
             "SUBU $2,$0,$1"]
            # $1 = bottom, $2 = size; destination bottom = top + 8 - size
            + set64("$3", top + 8) + ["SUBU $3,$3,$2", "SET  $4,0",
            "2H LDOU $5,$1,$4", "STOU $5,$3,$4", "ADDU $4,$4,8",
            "CMPU $6,$4,$2", "BN   $6,2B"]
            + set64("$7", top) + ["UNSAVE 0,$7"])


KERNEL = r"""
% Generated by tests/stackbounds/run-stackbounds.py: do not edit.
STACK_BIT IS #80
         LOC  #8000000000000100
Main     SETL $0,250
         PUT  rG,$0
{set_kdata}
         % page tables: segment 0 pages 0..7 identity rwx, segment 1 pages
         % 0..15 at physical #100000 rw
{set_root}
         SET  $1,0
1H       SLU  $2,$1,13
         ORL  $2,7
         STOU $2,$0,0
         ADDU $0,$0,8
         ADDU $1,$1,1
         CMPU $3,$1,8
         BN   $3,1B
{set_root1}
         SETL $1,0
         SETL $4,#10
         SLU  $4,$4,16          % #100000
2H       SLU  $2,$1,13
         ADDU $2,$2,$4
         ORL  $2,6
         STOU $2,$0,0
         ADDU $0,$0,8
         ADDU $1,$1,1
         CMPU $3,$1,16
         BN   $3,2B
{set_rv}
         PUT  rV,$0
         GETA $0,DynTrap
         PUT  rTT,$0
         GETA $0,ForcedTrap
         PUT  rT,$0
{set_bounds}
         PUT  rC,$0
         % the first user context: rL=0, globals $250..$255, specials 0
{set_ctx}
         SETL $1,0
         STOU $1,$0,0           % rL = 0
         STOU $1,$0,8           % $250
         STOU $1,$0,16          % $251
         STOU $1,$0,24          % $252
         SETL $1,#{data:x}
         STOU $1,$0,32          % $253 = user data page
         STOU $254,$0,40        % $254 = kernel's view of it
         SETL $1,0
         STOU $1,$0,48          % $255
         SET  $2,56
3H       STOU $1,$0,$2          % twelve special registers
         ADDU $2,$2,8
         CMPU $3,$2,152
         BN   $3,3B
         SETL $1,250
         SLU  $1,$1,56
         STOU $1,$0,152         % rG|rA
         ADDU $5,$0,152
         SETL $1,#2000
         PUT  rWW,$1
         SETH $1,#8000
         PUT  rXX,$1
         SETL $1,0
         PUT  rBB,$1
         UNSAVE 0,$5
         SETMH $255,#FF          % user rK: program bits, stack bounds
         ORL  $255,STACK_BIT
         RESUME 1

% Check that the entry SAVE stayed within the bounds: $255 is its top, the
% user's rO is at K_URO. Uses $20..$26.
CheckSave GET  $20,rC
         SETL $21,#1FFF
         ANDN $22,$20,$21        % u
         ADDU $23,$255,8
         CMPU $23,$23,$22
         BNP  $23,1F
         LDOU $24,$254,{viol}
         ADDU $24,$24,1
         STOU $24,$254,{viol}
1H       AND  $23,$20,$21
         ADDU $23,$23,1
         SLU  $23,$23,13
         SUBU $23,$22,$23        % floor
         LDOU $25,$254,{uro}
         CMPU $26,$25,$23
         BNN  $26,2F
         LDOU $24,$254,{viol}
         ADDU $24,$24,1
         STOU $24,$254,{viol}
2H       POP  0,0

DynTrap  GET  $255,rO
         STOU $255,$254,{uro}
         SAVE $255,0
         PUSHJ $30,CheckSave
         GET  $7,rQ
         GET  $9,rXX
         SRU  $9,$9,24
         AND  $9,$9,#FF
         AND  $8,$7,STACK_BIT
         BNZ  $8,4F
         ORL  $9,#100           % not a stack stop: log it, then kill
         SETL $13,0
         PUT  rQ,$13
         JMP  5F
4H       ANDN $7,$7,STACK_BIT
         PUT  rQ,$7
5H       LDOU $10,$254,{logn}
         CMPU $11,$10,{maxlog}
         BNN  $11,6F
         SLU  $11,$10,5
         ADDU $11,$11,{log}
         ADDU $11,$11,$254
         LDOU $12,$254,{cur}
         STOU $12,$11,0
         STOU $9,$11,8
         LDOU $12,$254,{uro}
         STOU $12,$11,16
         GET  $12,rC
         BNZ  $8,0F
         SET  $12,$7            % a trap of another cause logs rQ instead
0H       STOU $12,$11,24
6H       ADDU $10,$10,1
         STOU $10,$254,{logn}
         CMPU $11,$9,#F8
         BZ   $11,Kill
         CMPU $11,$9,#FB
         BZ   $11,Kill
         CMPU $11,$9,#FF
         BP   $11,Kill
         GET  $12,rC            % grow: u up a page, one page more
         SETL $13,#2001
         ADDU $12,$12,$13
         PUT  rC,$12
         JMP  Leave
Kill     LDOU $12,$254,{onkill}
         PUT  rWW,$12
         SETH $12,#8000
         PUT  rXX,$12
Leave    UNSAVE 0,$255
         SETMH $255,#FF          % user rK: program bits, stack bounds
         ORL  $255,STACK_BIT
         RESUME 1

ForcedTrap GET  $255,rXX
         SRU  $255,$255,8
         AND  $255,$255,#FF
         SUBU $255,$255,1
         BZ   $255,SetBounds
         SUBU $255,$255,1
         BZ   $255,Shift
         SETL $255,1
         STOU $255,$254,{done}
         JMP  @

SetBounds GET  $255,rBB
         PUT  rC,$255
         SETMH $255,#FF          % user rK: program bits, stack bounds
         ORL  $255,STACK_BIT
         RESUME 1

% Move the user's register stack so that rO becomes the value in $255.
Shift    GET  $255,rO
         STOU $255,$254,{uro}
         SAVE $255,0
         PUSHJ $30,CheckSave
         LDOU $0,$254,{uro}
         GET  $1,rBB
         ADDU $2,$255,8
         SUBU $2,$2,$0
         CMPU $3,$1,$0
         BZ   $3,9F
         BN   $3,8F
         SET  $4,$2
7H       SUBU $4,$4,8
         LDOU $5,$0,$4
         STOU $5,$1,$4
         BP   $4,7B
         JMP  9F
8H       SET  $4,0
1H       LDOU $5,$0,$4
         STOU $5,$1,$4
         ADDU $4,$4,8
         CMPU $6,$4,$2
         BN   $6,1B
9H       ADDU $7,$1,$2
         SUBU $7,$7,8
         UNSAVE 0,$7
         SETMH $255,#FF          % user rK: program bits, stack bounds
         ORL  $255,STACK_BIT
         RESUME 1

         LOC  #2000
User     SWYM
"""


def build_program(ts: list[Test]) -> str:
    def lines(ls):
        return "\n".join("         " + x if not re.match(r"^\d?H ", x) else x
                         for x in ls)
    k = KERNEL.format(
        set_kdata=lines(set64("$254", (1 << 63) | DATA)),
        set_root=lines(set64("$0", (1 << 63) | 0x40000)),
        set_root1=lines(set64("$0", (1 << 63) | 0x44000)),
        set_rv=lines(set64("$0", 0x23000D0000040000)),
        set_bounds=lines(set64("$0", BOUNDS)),
        set_ctx=lines(set64("$0", FLOOR + 64)),
        data=DATA, viol=K_VIOL, uro=K_URO, logn=K_LOGN, maxlog=MAX_LOG,
        log=K_LOG, cur=K_CUR, onkill=K_ONKILL, done=K_DONE)
    body = []
    for i, t in enumerate(ts):
        body += [f"% test {i}: {t.name}",
                 f"SETL $250,{i}", f"STOU $250,$253,{K_CUR}",
                 f"GETA $250,T{i}end", f"STOU $250,$253,{K_ONKILL}"]
        body += set64("$255", BOUNDS) + ["TRAP 0,1,0"]
        body += t.code
        body += [f"T{i}end SWYM", "PUT  rL,0", "SETL $250,250", "PUT  rG,$250",
                 f"SETL $253,#{DATA:x}", "SETL $250,1",
                 f"SETL $251,#{DATA + K_MARK + 8 * i:x}", "STOU $250,$251,0"]
    body += ["TRAP 0,3,0", "Callee POP 0,0"]
    out = []
    for x in body:
        if x.startswith("%"):
            out.append(x)
        elif re.match(r"^(\d?H|T\d+end|Callee) ", x):
            lab, rest = x.split(" ", 1)
            out.append(f"{lab:<8} {rest}")
        else:
            out.append("         " + x)
    return k + "\n".join(out) + "\n"


def run(ts, prog_hex: Path, mmmix: Path, ring: int, cycles: int):
    cfg = BUILD / f"ring{ring}.cfg"
    text = BASE_CFG.read_text()
    text = re.sub(r"(?m)^localregs.*\n", "", text) + f"localregs {ring}\n"
    cfg.write_text(text)
    reads = [DATA + K_DONE, DATA + K_VIOL, DATA + K_LOGN]
    reads += [DATA + K_LOG + 8 * j for j in range(4 * MAX_LOG)]
    reads += [DATA + K_MARK + 8 * i for i in range(len(ts))]
    script = ["@8000000000000100", str(cycles)] + [f"m{a:x}" for a in reads] + ["q"]
    res = subprocess.run([str(mmmix), str(cfg), str(prog_hex)],
                         input="\n".join(script) + "\n", capture_output=True,
                         text=True, cwd=ROOT)
    vals = [int(v, 16) for v in re.findall(r"m\[[0-9a-f]+\]=([0-9a-f]{16})",
                                           res.stdout)]
    if len(vals) != len(reads):
        raise SystemExit(f"ring {ring}: mmmix gave {len(vals)} of {len(reads)} "
                         f"reads\n{res.stdout[-2000:]}\n{res.stderr[-2000:]}")
    done, viol, logn = vals[0:3]
    log = [tuple(vals[3 + 4 * j: 7 + 4 * j]) for j in range(min(logn, MAX_LOG))]
    marks = vals[3 + 4 * MAX_LOG:]
    fails = []
    if done != 1:
        fails.append("the program did not reach its end")
    if viol:
        fails.append(f"{viol} trap entries wrote outside the bounds")
    if logn > MAX_LOG:
        fails.append(f"{logn} stops, more than the log holds")
    for i, t in enumerate(ts):
        got = [e for e in log if e[0] == i]
        why = None
        if marks[i] != 1:
            why = "never finished"
        elif len(got) != len(t.stops):
            why = f"{len(got)} stops, want {len(t.stops)}: " + ", ".join(
                f"op {e[1]:#x} rO {e[2]:#x}" for e in got)
        else:
            for e, ops in zip(got, t.stops):
                if e[1] not in ops:
                    why = f"stopped op {e[1]:#x}, want {sorted(ops)}"
                elif t.check and (c := t.check(e)) is not True:
                    why = c
        if why:
            fails.append(f"test {i} ({t.name}): {why}")
    return fails, log


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--mmmix", type=Path, default=DEFAULT_MMMIX)
    ap.add_argument("--cycles", type=int, default=400000)
    ap.add_argument("--rings", default="256,512,1024")
    ap.add_argument("-v", "--verbose", action="store_true")
    a = ap.parse_args()
    BUILD.mkdir(parents=True, exist_ok=True)
    ts = tests()
    mms = BUILD / "stackbounds.mms"
    mms.write_text(build_program(ts))
    mmo = BUILD / "stackbounds.mmo"
    r = subprocess.run([str(MMIXAL), "-b", "200", "-o", str(mmo), str(mms)],
                       capture_output=True, text=True, cwd=ROOT)
    if r.returncode:
        print(r.stdout, r.stderr)
        return 1
    hexf = BUILD / "stackbounds.hex"
    if PACKAGE:
        typed = subprocess.run([MMOTYPE, str(mmo)], capture_output=True,
                               text=True, cwd=ROOT)
        r = subprocess.run([str(ROOT / "bin" / "mmo2hex")], input=typed.stdout,
                           capture_output=True, text=True, cwd=ROOT)
    else:
        r = subprocess.run([sys.executable, str(ROOT / "tests" / "mmo2hex.py"),
                            str(mmo)], capture_output=True, text=True, cwd=ROOT)
    if r.returncode:
        print(r.stdout, r.stderr)
        return 1
    hexf.write_text(r.stdout)
    bad = 0
    for ring in (int(x) for x in a.rings.split(",")):
        fails, log = run(ts, hexf, a.mmmix, ring, a.cycles)
        if a.verbose:
            for e in log:
                print(f"  ring {ring}: test {e[0]} ({ts[e[0]].name if e[0] < len(ts) else '?'})"
                      f" op {e[1]:#x} rO {e[2]:#x} rC {e[3]:#x}")
        if fails:
            bad += 1
            print(f"ring {ring}: {len(fails)} failures")
            for f in fails:
                print("  " + f)
        else:
            print(f"ring {ring}: all {len(ts)} tests pass, {len(log)} stops")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
