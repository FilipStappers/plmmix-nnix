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
g[rI].o=incr(g[rI].o,-1);
if (g[rI].o.l==0 && g[rI].o.h==0) {
@y
nnix_tty_poll_interrupt();
nnix_input_poll_interrupt();
g[rI].o=incr(g[rI].o,-1);
if (g[rI].o.l==0 && g[rI].o.h==0) {
@z
