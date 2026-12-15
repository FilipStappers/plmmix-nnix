@x
 bool stack_alert; /* is there potential for stack overflow? */
@y
 bool stack_alert; /* is there potential for stack overflow? */
 bool limit_hit; /* would this instruction leave the stack bounds in~rC? */
@z

@x
#define rC 8  /* continuation register */
@y
#define rC 8  /* stack bounds register */
@z

@x
#define STACK_OVERFLOW (1<<7) /* data has been stored on the rC page */
@y
#define STACK_OVERFLOW (1<<7) /* the register stack would leave its bounds */
@z

@x
  if (cool->op==SAVE) @<Get ready for the next step of \.{SAVE}@>@;
@y
  if (cool->limit_hit) ; /* the stopped instruction will come again */
  else if (cool->op==SAVE) @<Get ready for the next step of \.{SAVE}@>@;
@z

@x
Extern specnode g[256]; /* global registers and special registers */
Extern specnode *l; /* the ring of local registers */
Extern int lring_size; /* the number of on-chip local registers
         (must be a power of~2) */
Extern int max_rename_regs, max_mem_slots; /* capacity of reorder buffer */
Extern int rename_regs, mem_slots; /* currently unused capacity */
@y
Extern specnode g[256]; /* global registers and special registers */
Extern specnode *l; /* the ring of local registers */
Extern int lring_size; /* the number of on-chip local registers
         (must be a power of~2) */
Extern int max_rename_regs, max_mem_slots; /* capacity of reorder buffer */
Extern int rename_regs, mem_slots; /* currently unused capacity */
Extern void nnix_tty_poll_interrupt @,@,@[ARGS((void))@];
Extern void nnix_input_poll_interrupt @,@,@[ARGS((void))@];
@z

@x
cool->interim=cool->stack_alert=false;
@y
cool->interim=cool->stack_alert=cool->limit_hit=false;
@z

@x
  cool->stack_alert=!(cool->y.o.h&sign_bit);
  goto dispatch_done;
}
@y
  goto dispatch_done;
}

@ The {\it stack bounds\/} register~rC names the stretch of memory where the
register stack may live. (This replaces the continuation page that rC used to
name.) Its low 13 bits hold a count~$n$, the rest an address~$u$ that is a
multiple of 8192; when rC is nonzero, the stack is meant to lie between the
{\it floor\/} $u-8192(n+1)$ and~$u$, and the operating system promises that
all of that stretch is mapped and writable. So the stretch is from 1 to 8192
units of 8192 bytes, whatever the size of a page; a zero~rC turns the checks
off.

The register stack must never come so close to~$u$ that a trap could not be
taken. Above rO a \.{SAVE} writes rL local registers, rL itself, the
$256-\rm G$ global registers and thirteen special registers, at most 270
octabytes since $\rm L\le G$; so the {\it ceiling\/} for rO is $u-2160$,
whatever the size of the register ring. Only \.{PUSHJ}, \.{PUSHGO} and
\.{SAVE} advance rO, and \.{SAVE} is checked against its final value of~rO.
A spill never needs a check, because the registers it writes lie below~rO.

At the other end, rS goes down only when a fill or an \.{UNSAVE} loads a
register from memory, and each such load is checked against the floor, so
that rS cannot leave the stretch from below either. An \.{UNSAVE} moves the
whole stack at once, to the address in~\$Z, so that address is checked
against both bounds before anything else happens. With the stack kept
between floor and ceiling, a trap's \.{SAVE} writes only to memory the
operating system has promised.

No step that would break these rules is carried out, provided
|STACK_OVERFLOW| is enabled in~rK. A \.{PUSHJ}, \.{PUSHGO} or \.{SAVE} is
stopped before it does anything; a \.{POP} or \.{UNSAVE} may already have
loaded some registers when a later load is stopped, but each load is a step
of its own, and what is done is consistent. The dispatcher puts an
interim instruction in front of the step, which sets the bit in~rQ in the
load/store unit and is then nullified, so a dynamic trap follows and
|RESUME| repeats the original instruction. When |STACK_OVERFLOW| is masked,
as inside a trap handler, nothing is checked; that is how an operating
system moves to another register stack, or takes a trap near the ceiling.

@d STACK_RESERVE 2160 /* bytes a trap's \.{SAVE} may write above rO */
@d stack_checked ((g[rK].o.l&STACK_OVERFLOW) && (g[rC].o.h||g[rC].o.l))
@d below(x,y) ((x).h<(y).h || ((x).h==(y).h && (x).l<(y).l))

@<Stop if address |a| passes the stack ceiling@>=
if (stack_checked && !(a.h&sign_bit)) {@+octa t;
  t.h=g[rC].o.h, t.l=g[rC].o.l&-0x2000;
  t=incr(t,-STACK_RESERVE);
  if (below(t,a)) @<Insert an instruction to stop at the stack bounds@>;
}

@ @<Stop if address |a| is below the stack floor@>=
if (stack_checked && !(a.h&sign_bit)) {@+octa t;
  t.h=g[rC].o.h, t.l=g[rC].o.l&-0x2000;
  t=incr(t,-(int)(((g[rC].o.l&0x1fff)+1)<<13));
  if (below(a,t)) @<Insert an instruction to stop at the stack bounds@>;
}

@ The interim instruction goes to the load/store unit like an |incgamma|, but
it carries |limit_hit|, stores nothing and leaves rS alone. The dispatcher
may already have renamed register~X onto |cool->x|, as it does for the
\.{PUSHJ} of a local register; that renaming must go before |cool->x|
can stand for memory.

@<Insert an instruction to stop at the stack bounds@>=
{
  if (cool->ren_x) spec_rem(&cool->x), cool->ren_x=false;
  cool->need_b=cool->need_ra=false;
  cool->i=incgamma;
  cool->b=zero_spec;
  cool->y.p=NULL, cool->y.o=shift_left(cool_S,3);
  cool->z=zero_spec;
  cool->mem_x=true, spec_install(&mem,&cool->x);
  op=STOU; /* this instruction needs to be handled by load/store unit */
  cool->interim=true;
  cool->limit_hit=true;
  goto dispatch_done;
}
@z

@x
@<Insert an instruction to decrease gamma@>=
{
@y
@<Insert an instruction to decrease gamma@>=
{
  {@+octa a;
    a=shift_left(incr(cool_S,-1),3);
    @<Stop if address |a| is below the stack floor@>;
  }
@z

@x
case pushgo: inst_ptr.p=&cool->go;
case pushj: {@+register unsigned int x=cool->xx;
@y
case pushgo:@+{@+octa a;
  a=shift_left(incr(cool_O,(cool->xx>=cool_G? cool_L: cool->xx)+1),3);
  @<Stop if address |a| passes the stack ceiling@>;
}
  inst_ptr.p=&cool->go;
case pushj: {@+register unsigned int x=cool->xx;
  {@+octa a;
    a=shift_left(incr(cool_O,(x>=cool_G? cool_L: x)+1),3);
    @<Stop if address |a| passes the stack ceiling@>;
  }
@z

@x
if (data->interrupt&0xffff) @<Handle interrupt at end of execution stage@>;
@y
if ((data->interrupt&0xffff) || data->limit_hit)
  @<Handle interrupt at end of execution stage@>;
@z

@x
    if (hot->ren_x) rename_regs++,hot->x.up->o=hot->x.o,spec_rem(&(hot->x));
@y
    @<Hand |hot|'s results to stores still waiting for them@>;
    if (hot->ren_x) rename_regs++,hot->x.up->o=hot->x.o,spec_rem(&(hot->x));
@z

@x
@ A load or store instruction is ``nullified'' if it is about to be captured
@y
@ A store may enter the pipeline before the value it stores is known, so its
|b| operand can still point into the control block of the instruction that
computes the value. Such a store picks the value up only when its coroutine
next runs, and a store that has missed in the DT-cache sleeps until the
translation arrives, which takes far longer than a load takes to finish and
commit. The block that |b.p| points to is then free, and the next instruction
to be issued takes it over: the store would pick up that instruction's result
instead, or would wait for ever if that instruction is the one the full
reorder buffer is keeping from issuing. So a committing instruction hands its
results to every store that still points at it.

@<Hand |hot|'s results to stores still waiting for them@>=
{
  register control *waiter;
  for (waiter=hot;waiter!=cool;
       waiter=(waiter==reorder_bot? reorder_top: waiter-1))
    if ((char*)waiter->b.p>=(char*)hot && (char*)waiter->b.p<(char*)(hot+1) &&
        waiter->b.p->known)
      waiter->b.o=waiter->b.p->o, waiter->b.p=NULL;
}

@ A load or store instruction is ``nullified'' if it is about to be captured
@z

@x
  if (hot->interrupt&(F_BIT+0xff)) goto done_with_write;
@y
  if ((hot->interrupt&(F_BIT+0xff)) || hot->limit_hit) goto done_with_write;
@z

@x
@<Check the protection bits and get the physical address@>=
if (data->stack_alert) {
  if (data->z.o.l&(PW_BIT>>PROT_OFFSET)) data->stack_alert=false;
  else data->z.o=g[rC].o; /* use the continuation page for stack overflow */
}
@y
@<Check the protection bits and get the physical address@>=
if (data->limit_hit) goto fin_ex; /* stopped at the stack ceiling */
@z

@x
  if ((data->interrupt&0xff) && is_load_store(data->i)) goto state_5;
@y
  if (((data->interrupt&0xff) || data->limit_hit) && is_load_store(data->i))
    goto state_5;
@z

@x
  if (data->interrupt&0xff) {
    g[rQ].o.h |= data->interrupt&0xff;
@y
  if (data->limit_hit) g[rQ].o.l |= STACK_OVERFLOW, new_Q.l |= STACK_OVERFLOW;
  if (data->interrupt&0xff) {
    g[rQ].o.h |= data->interrupt&0xff;
@z

@x
g[rI].o=incr(g[rI].o,-1);
if (g[rI].o.l==0 && g[rI].o.h==0) {
@y
nnix_tty_poll_interrupt();
nnix_input_poll_interrupt();
g[rI].o=incr(g[rI].o,-1);
if (g[rI].o.l==0 && g[rI].o.h==0) {
@z


@x
 case 0:@+ if (cool->z.p) goto stall;
  @<Set up the first phase of unsaving@>;@+break;
 case 1: case 2: @<Generate an instruction to unsave |g[yy]|@>;@+break;
@y
 case 0:@+ if (cool->z.p) goto stall;
  {@+octa a;
    a=cool->z.o, a.l&=-8;
    @<Stop if address |a| passes the stack ceiling@>;
    @<Stop if address |a| is below the stack floor@>;
  }
  @<Set up the first phase of unsaving@>;@+break;
 case 1: case 2:@+{@+octa a;
    a=shift_left(incr(cool_O,-1),3);
    @<Stop if address |a| is below the stack floor@>;
  }
  @<Generate an instruction to unsave |g[yy]|@>;@+break;
@z

@x
 if (cool->interrupt&B_BIT) cool->i=noop;
 else if (((cool_S.l-cool_O.l-cool_L-1)&lring_mask)==0)
      @<Insert an instruction to advance gamma@>@;
 else {
   cool->interim=true;
   cool->i=sav;
@y
 if (cool->interrupt&B_BIT) cool->i=noop;
 else if (((cool_S.l-cool_O.l-cool_L-1)&lring_mask)==0)
      @<Insert an instruction to advance gamma@>@;
 else {
   if (cool->zz==0) {@+octa a;
     a=shift_left(incr(cool_O,cool_L+270-cool_G),3);
     @<Stop if address |a| passes the stack ceiling@>;
   }
   cool->interim=true;
   cool->i=sav;
@z
