@x
@* Memory-mapped input and output. This module supplies procedures for reading
@^I/O@>
@^input/output@>
@^memory-mapped input/output@>
from and writing to \MMIX\ memory addresses that exceed 48 bits. Such addresses
are used by the operating system for input and output, so they require special
treatment. At present only dummy versions of these routines are implemented.
Users who need nontrivial versions of |spec_read| and/or |spec_write| should
prepare their own and link them with the rest of the simulator.

Many I/O devices communicate via bytes or wydes or tetras instead of
octabytes. So these prototype routines have a |size| parameter, to
distinguish between the various kinds of quantities that \MMIX\ wants to
read from and write to the memory-mapped addresses.

@p
#include <stdio.h>
#include "mmix-pipe.h" /* header file for all modules */
extern octa read_hex(); /* found in the main program module */
static char buf[20];
static char *kind[]={"byte","wyde","tetra","octa"};
extern octa shift_left @,@,@[ARGS((octa y,int s))@];
  /* $y\LL s$, $0\le s\le64$ */
extern octa shift_right @,@,@[ARGS((octa y,int s,int u))@];
  /* $y\GG s$, signed if |!u| */
@y
@* Memory-mapped input and output: the NNIX device layer. This module is the
@^I/O@>
@^input/output@>
@^memory-mapped input/output@>
seam between NNIX and the host that runs the simulator. Knuth's stock version of
this file ships only dummy |spec_read| and |spec_write|, with a standing
invitation: ``Users who need nontrivial versions of |spec_read| and/or
|spec_write| should prepare their own and link them with the rest of the
simulator.'' This change file takes up that invitation. It replaces the dummies
with four emulated devices, each answering at a fixed \MMIX\ memory address
above 48 bits: a serial TTY, a block disk, a framebuffer, and an
input-event queue. Every device the kernel drives through its hardware
abstraction layer lands here, on the far side of the memory bus.

The devices share one convention. Each occupies a small block of registers in a
high physical aperture, plus (for the disk and framebuffer) a data window in the
same aperture; each answers a fixed probe magic so the kernel can tell an
NNIX-aware simulator from the stock one at boot; and each keeps its host-side
state --- an open file, a terminal in raw mode, a ring of pending events --- in
static variables private to this file. |spec_read| and |spec_write| at the end
are pure dispatchers: they classify the address, hand off to the owning device,
and otherwise fall through to Knuth's original interactive behaviour.

Many I/O devices communicate via bytes or wydes or tetras instead of
octabytes. So these routines keep the |size| parameter of the originals, to
distinguish the various widths that \MMIX\ reads from and writes to a
memory-mapped address.

@ The host headers below go well beyond the stock module's \.{<stdio.h>}: the
devices open and seek host files (\.{<stdlib.h>}, \.{<string.h>}), put the terminal
into raw mode and restore it on any fatal signal (\.{<termios.h>}, \.{<signal.h>}),
and poll standard input without blocking (\.{<sys/select.h>}, \.{<unistd.h>}). One
wrinkle: \.{<unistd.h>} declares a |sync| function whose name collides with
\MMIX's own |sync| identifier from \.{mmix-pipe.h}, so we rename the libc one out
of the way across the single include that needs it. |new_Q| is the pipeline's
pending-interrupt word; the TTY and input devices raise their interrupt bits
in it directly.

@p
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <signal.h>
#include <sys/select.h>
#include <termios.h>
#include <stdarg.h>
#define sync nnix_host_sync
#include <unistd.h>
#undef sync
#include "mmix-pipe.h" /* header file for all modules */
extern octa read_hex(); /* found in the main program module */
extern octa new_Q;
static char buf[20];
static char *kind[]={"byte","wyde","tetra","octa"};
extern octa shift_left @,@,@[ARGS((octa y,int s))@];
  /* $y\LL s$, $0\le s\le64$ */
extern octa shift_right @,@,@[ARGS((octa y,int s,int u))@];
  /* $y\GG s$, signed if |!u| */

@ Every device lives in one 4\thinspace GB physical aperture, selected by the
high half of the address (|NNIX_DISK_MMIO_H| for the real physical page, and
|NNIX_DISK_MMIO_VIRT_H| for the kernel-window alias of the same page). The low
half then selects a register or a byte within a data window. The names below lay
out that map: the TTY registers and their status and control bits first, then
the disk registers, its command and status codes, and its staging window.

The staging window widened with the move to a real-OS block size. The kernel now
stages one 4096-byte block at a time (it was 512), so |NNIX_DISK_BUF_SIZE|
follows in lockstep; the window still runs from |NNIX_DISK_BUF_BASE| upward
without colliding with any register, and the TTY registers sit in a disjoint
part of the aperture. The disk's own host-side state --- the open image file,
the block count, the staging buffer, the latched block number --- and the TTY's
input buffer, raw-mode bookkeeping, and saved terminal settings all live in the
statics that close the section.

@p
#define NNIX_DISK_MMIO_H 0x00010000
#define NNIX_DISK_MMIO_VIRT_H 0x80010000U
#define NNIX_TTY_REG_STATUS 0x00UL
#define NNIX_TTY_REG_DATA 0x08UL
#define NNIX_TTY_REG_CONTROL 0x10UL
#define NNIX_TTY_REG_PROBE 0x18UL

#define NNIX_TTY_STATUS_RX_READY 1
#define NNIX_TTY_STATUS_TX_READY 2
#define NNIX_TTY_STATUS_RX_CLOSED 4
#define NNIX_TTY_CONTROL_RX_INTERRUPT 1
#define NNIX_TTY_PROBE_MAGIC_H 0x4E4E4958U
#define NNIX_TTY_PROBE_MAGIC_L 0x54545930U
#define NNIX_TTY_EXIT_CHAR 0x1d
#define NNIX_TTY_INTERRUPT_BIT (1<<8)
#define NNIX_TTY_INPUT_POLL_CYCLES 2048
#define NNIX_TTY_OUTPUT_CAP 2048
#define NNIX_TTY_OUTPUT_IDLE_CYCLES 2048
#define NNIX_DISK_REG_BLOCK 0x20UL
#define NNIX_DISK_REG_STATUS 0x28UL
#define NNIX_DISK_REG_CMD 0x30UL
#define NNIX_DISK_REG_PROBE 0x38UL
#define NNIX_DISK_BUF_BASE 0x100UL
#define NNIX_DISK_BUF_SIZE 4096UL

#define NNIX_DISK_CMD_READ 1
#define NNIX_DISK_CMD_WRITE 2
#define NNIX_DISK_CMD_FLUSH 3
#define NNIX_DISK_PROBE_MAGIC_H 0x4E4E4958U
#define NNIX_DISK_PROBE_MAGIC_L 0x4449534B
#define NNIX_DISK_STATUS_READY 0
#define NNIX_DISK_STATUS_NO_IMAGE 1
#define NNIX_DISK_STATUS_BAD_IMAGE 2
#define NNIX_DISK_STATUS_RANGE 3
#define NNIX_DISK_STATUS_IO 4
#define NNIX_DISK_STATUS_BAD_CMD 5
#define NNIX_DISK_STATUS_BAD_REG 6
static FILE *nnix_disk_file;
static int nnix_disk_checked;
static int nnix_disk_status;
static unsigned long nnix_disk_blocks;
static octa nnix_disk_block={0,0};
static unsigned char nnix_disk_buf[NNIX_DISK_BUF_SIZE];
static octa nnix_tty_control={0,0};
static unsigned char *nnix_tty_input_buf;
static unsigned long nnix_tty_input_len;
static unsigned long nnix_tty_input_pos;
static int nnix_tty_input_checked;
static int nnix_tty_mode_enabled;
static int nnix_tty_raw_active;
static unsigned int nnix_tty_input_countdown;
static unsigned char nnix_tty_output[NNIX_TTY_OUTPUT_CAP];
static unsigned int nnix_tty_output_len;
static unsigned int nnix_tty_output_idle;
static int nnix_tty_debug_checked;
static int nnix_tty_debug_enabled;
static unsigned long nnix_tty_debug_write_count;
static struct termios nnix_tty_saved_termios;

@ A tiny logging facility, gated on the |NNIX_MMMIX_TTY_DEBUG| environment
variable and checked once. When enabled it traces TTY register traffic to
standard error; when not, |nnix_tty_debugf| costs a single predictable branch.
Keeping it here, rather than scattered |fprintf|s, means the device code below
reads as intent rather than instrumentation.

@p
static int nnix_tty_debug_on(void)
{
  char *flag;

  if (nnix_tty_debug_checked) return nnix_tty_debug_enabled;
  nnix_tty_debug_checked=1;
  flag=getenv("NNIX_MMMIX_TTY_DEBUG");
  nnix_tty_debug_enabled=(flag && *flag && strcmp(flag,"0")!=0);
  return nnix_tty_debug_enabled;
}

static void nnix_tty_debugf(const char *fmt, ...)
{
  va_list args;

  if (!nnix_tty_debug_on()) return;
  va_start(args,fmt);
  fprintf(stderr,"[nnix-tty] ");
  vfprintf(stderr,fmt,args);
  fprintf(stderr,"\n");
  fflush(stderr);
  va_end(args);
}

@ Address classification is the one predicate every device shares. A device
answers an address when its high half names the aperture (physical or its
kernel-window alias) and its low half equals the register offset; the disk and
framebuffer extend this to a range test for their data windows.
|nnix_mmio_matches| captures the common register case, and |nnix_tty_is_mmio|
uses it to recognise the four TTY registers.

@p
static int nnix_mmio_matches(addr,reg)
  octa addr;
  unsigned long reg;
{
  if ((unsigned int)addr.h!=NNIX_DISK_MMIO_H && (unsigned int)addr.h!=NNIX_DISK_MMIO_VIRT_H) return 0;
  return (unsigned long)addr.l==reg;
}

static int nnix_tty_is_mmio(addr)
  octa addr;
{
  return nnix_mmio_matches(addr,NNIX_TTY_REG_STATUS) ||
    nnix_mmio_matches(addr,NNIX_TTY_REG_DATA) ||
    nnix_mmio_matches(addr,NNIX_TTY_REG_CONTROL) ||
    nnix_mmio_matches(addr,NNIX_TTY_REG_PROBE);
}

@ Cooked terminals would swallow or transform the bytes NNIX's own line
discipline handles itself, so we turn off host echo, canonical editing and
signal generation and let reads return immediately. The host maps Enter to
line feed on input and adds a carriage return to line feeds on output, so
each new line starts at the left margin. The saved |termios|
is restored on normal exit (|atexit|) and on the fatal signals a terminal
program is expected to honour, so a crashing or interrupted session never
leaves the user's shell wedged in raw mode.

@p
static void nnix_tty_flush_output(void)
{
  if (!nnix_tty_output_len) return;
  fwrite(nnix_tty_output,1,nnix_tty_output_len,stdout);
  fflush(stdout);
  nnix_tty_output_len=0;
}

static void nnix_tty_restore_mode(void)
{
  if (nnix_tty_raw_active) {
    tcsetattr(STDIN_FILENO,TCSANOW,&nnix_tty_saved_termios);
    nnix_tty_raw_active=0;
  }
}

static void nnix_tty_signal_handler(sig)
  int sig;
{
  nnix_tty_restore_mode();
  _exit(128+sig);
}

void nnix_tty_mode_activate(void)
{
  struct termios raw;

  nnix_tty_mode_enabled=1;
  nnix_tty_debugf("activate isatty=%d",isatty(STDIN_FILENO));
  if (!isatty(STDIN_FILENO)) return;
  if (tcgetattr(STDIN_FILENO,&nnix_tty_saved_termios)!=0) return;
  raw=nnix_tty_saved_termios;
  /* Mintty sends CR for Enter; NNIX's cooked console ends lines on LF. */
  raw.c_iflag&= ~(BRKINT|IGNCR|INLCR|INPCK|ISTRIP|IXON);
  raw.c_iflag|= ICRNL;
  raw.c_oflag&= ~(OCRNL|ONOCR|ONLRET);
  raw.c_oflag|= OPOST|ONLCR;
  raw.c_cflag|= CS8;
  raw.c_lflag&= ~(ECHO|ICANON|IEXTEN|ISIG);
  raw.c_cc[VMIN]=0;
  raw.c_cc[VTIME]=0;
  if (tcsetattr(STDIN_FILENO,TCSANOW,&raw)!=0) return;
  nnix_tty_raw_active=1;
  atexit(nnix_tty_restore_mode);
  atexit(nnix_tty_flush_output);
  signal(SIGINT,nnix_tty_signal_handler);
  signal(SIGTERM,nnix_tty_signal_handler);
  signal(SIGHUP,nnix_tty_signal_handler);
}

@ Input reaches the emulated TTY from one of two host sources: keystrokes
read live from standard input in raw mode, or a canned script named by
|NNIX_MMMIX_TTY_INPUT| for reproducible smoke runs. Either way the bytes land in
a small growable buffer that |nnix_tty_compact_input| keeps from creeping
forward indefinitely as bytes are consumed. |nnix_tty_rx_ready| does the live
drain: it pulls whatever standard input has without blocking, treating the
configured exit character as a request to quit cleanly (restoring the terminal
first). |nnix_tty_poll_interrupt| is called each tick. It checks the host
keyboard at intervals and raises the receive interrupt immediately for
bytes already queued. Direct reads of the device still check the keyboard.

@p
static void nnix_tty_compact_input(void)
{
  if (nnix_tty_input_pos==0) return;
  if (nnix_tty_input_pos>=nnix_tty_input_len) {
    free(nnix_tty_input_buf);
    nnix_tty_input_buf=NULL;
    nnix_tty_input_len=0;
    nnix_tty_input_pos=0;
    return;
  }
  memmove(nnix_tty_input_buf,nnix_tty_input_buf+nnix_tty_input_pos,
    (size_t)(nnix_tty_input_len-nnix_tty_input_pos));
  nnix_tty_input_len-=nnix_tty_input_pos;
  nnix_tty_input_pos=0;
}

static int nnix_tty_append_byte(ch)
  unsigned char ch;
{
  unsigned char *new_buf;

  nnix_tty_compact_input();
  if (nnix_tty_input_buf)
    new_buf=(unsigned char*)realloc(nnix_tty_input_buf,(size_t)(nnix_tty_input_len+1));
  else new_buf=(unsigned char*)malloc(1);
  if (!new_buf) return 0;
  nnix_tty_input_buf=new_buf;
  nnix_tty_input_buf[nnix_tty_input_len++]=ch;
  return 1;
}

static void nnix_tty_attach_input(void)
{
  char *path;
  FILE *input_file;
  long file_size;

  if (nnix_tty_input_checked) return;
  nnix_tty_input_checked=1;
  path=getenv("NNIX_MMMIX_TTY_INPUT");
  if (path && *path) nnix_tty_debugf("attach input file %s",path);
  if (!path || !*path) return;
  input_file=fopen(path,"rb");
  if (!input_file) return;
  if (fseek(input_file,0L,SEEK_END)!=0) {
    fclose(input_file);
    return;
  }
  file_size=ftell(input_file);
  if (file_size<=0) {
    fclose(input_file);
    return;
  }
  rewind(input_file);
  nnix_tty_input_buf=(unsigned char*)malloc((size_t)file_size);
  if (!nnix_tty_input_buf) {
    fclose(input_file);
    return;
  }
  if (fread(nnix_tty_input_buf,1,(size_t)file_size,input_file)!=(size_t)file_size) {
    free(nnix_tty_input_buf);
    nnix_tty_input_buf=NULL;
    fclose(input_file);
    return;
  }
  fclose(input_file);
  nnix_tty_input_len=(unsigned long)file_size;
  nnix_tty_debugf("loaded %lu tty input bytes from file",nnix_tty_input_len);
}

static int nnix_tty_rx_ready(void)
{
  int ready;
  fd_set readfds;
  struct timeval timeout;
  unsigned char ch;

  nnix_tty_attach_input();
  if (nnix_tty_mode_enabled) {
    while (1) {
      FD_ZERO(&readfds);
      FD_SET(STDIN_FILENO,&readfds);
      timeout.tv_sec=0;
      timeout.tv_usec=0;
      ready=select(STDIN_FILENO+1,&readfds,NULL,NULL,&timeout);
      if (ready<=0 || !FD_ISSET(STDIN_FILENO,&readfds)) break;
      ready=read(STDIN_FILENO,&ch,1);
      if (ready!=1) break;
      if (ch==NNIX_TTY_EXIT_CHAR) {
        nnix_tty_debugf("saw exit character");
        nnix_tty_flush_output();
        nnix_tty_restore_mode();
        exit(0);
      }
      nnix_tty_debugf("host input byte %02x",(unsigned int)ch);
      /* Terminals such as Mintty may send DEL for the Backspace key. */
      if (ch==0x7f) ch='\b';
      nnix_tty_append_byte(ch);
    }
  }
  return nnix_tty_input_pos<nnix_tty_input_len;
}

void nnix_tty_poll_interrupt(void)
{
  if (nnix_tty_output_len && --nnix_tty_output_idle==0) nnix_tty_flush_output();
  if (!(nnix_tty_control.l&NNIX_TTY_CONTROL_RX_INTERRUPT)) return;
  if (nnix_tty_input_countdown) nnix_tty_input_countdown--;
  else {
    nnix_tty_rx_ready();
    if (nnix_tty_mode_enabled) nnix_tty_input_countdown=NNIX_TTY_INPUT_POLL_CYCLES-1;
  }
  if (nnix_tty_input_pos>=nnix_tty_input_len) return;
  g[rQ].o.l|=NNIX_TTY_INTERRUPT_BIT;
  new_Q.l|=NNIX_TTY_INTERRUPT_BIT;
}

@ These four helpers are what a register read or write on the TTY actually
does: report status (transmit always ready, receive ready when a byte waits,
receive closed when no byte waits and none ever can, because there is no live
keyboard and the canned script is used up), answer the probe magic, transmit a byte to standard output, and hand the guest
the next input byte. They return and accept |octa| values so |spec_read| and
|spec_write| can stay uniform across devices.

@p
static octa nnix_tty_status_octa(void)
{
  octa val;

  val.h=0, val.l=NNIX_TTY_STATUS_TX_READY;
  if (nnix_tty_rx_ready()) val.l|=NNIX_TTY_STATUS_RX_READY;
  else if (!nnix_tty_mode_enabled) val.l|=NNIX_TTY_STATUS_RX_CLOSED;
  return val;
}

static octa nnix_tty_probe_octa(void)
{
  octa val;

  val.h=NNIX_TTY_PROBE_MAGIC_H, val.l=NNIX_TTY_PROBE_MAGIC_L;
  return val;
}

static void nnix_tty_write_byte(val)
  octa val;
{
  if (nnix_tty_debug_on() && nnix_tty_debug_write_count<128) {
    nnix_tty_debugf("write byte %02x",(unsigned int)(val.l&0xff));
    nnix_tty_debug_write_count++;
  }
  if (nnix_tty_raw_active) {
    /* Keep a burst together, but flush even if the guest is idle at a prompt. */
    nnix_tty_output[nnix_tty_output_len++]=(unsigned char)val.l;
    nnix_tty_output_idle=NNIX_TTY_OUTPUT_IDLE_CYCLES;
    if (nnix_tty_output_len==sizeof(nnix_tty_output)) nnix_tty_flush_output();
  } else {
    putchar((int)(val.l&0xff));
    fflush(stdout);
  }
}

static octa nnix_tty_read_byte_octa(void)
{
  octa val;

  val.h=val.l=0;
  if (!nnix_tty_rx_ready()) return val;
  val.l=(unsigned int)nnix_tty_input_buf[nnix_tty_input_pos++];
  nnix_tty_debugf("read byte %02x",(unsigned int)val.l);
  return val;
}

@ The disk is a block device backed by a host image file named in
|NNIX_MMMIX_DISK|. It attaches lazily on first use: the image is opened
read/write, its size validated as a whole number of blocks, and a status code
latched that the guest can read back. From then on the guest drives it through
the command register --- read, write, or flush --- against the block number it
latched earlier, with every failure funnelled into a status code rather than a
host-visible error. The status speaks of the last command only: whether the
disk is attached is a matter of the image file being open, not of the status,
and a successful seek resets the status to ready, so a command the disk
refused does not make the next one fail too.

@p
static void nnix_disk_set_status(code)
  int code;
{
  nnix_disk_status=code;
}

static int nnix_disk_attach(void)
{
  char *path;
  long file_size;

  if (nnix_disk_checked) return nnix_disk_file!=NULL;
  nnix_disk_checked=1;
  path=getenv("NNIX_MMMIX_DISK");
  if (!path || !*path) {
    nnix_disk_set_status(NNIX_DISK_STATUS_NO_IMAGE);
    return 0;
  }
  nnix_disk_file=fopen(path,"r+b");
  if (!nnix_disk_file) {
    nnix_disk_set_status(NNIX_DISK_STATUS_NO_IMAGE);
    return 0;
  }
  if (fseek(nnix_disk_file,0L,SEEK_END)!=0) {
    fclose(nnix_disk_file), nnix_disk_file=NULL;
    nnix_disk_set_status(NNIX_DISK_STATUS_IO);
    return 0;
  }
  file_size=ftell(nnix_disk_file);
  if (file_size<0 || (file_size%NNIX_DISK_BUF_SIZE)!=0) {
    fclose(nnix_disk_file), nnix_disk_file=NULL;
    nnix_disk_set_status(NNIX_DISK_STATUS_BAD_IMAGE);
    return 0;
  }
  rewind(nnix_disk_file);
  nnix_disk_blocks=(unsigned long)(file_size/NNIX_DISK_BUF_SIZE);
  nnix_disk_set_status(NNIX_DISK_STATUS_READY);
  return 1;
}

static int nnix_disk_is_mmio(addr)
  octa addr;
{
  unsigned long low;

  if ((unsigned int)addr.h!=NNIX_DISK_MMIO_H && (unsigned int)addr.h!=NNIX_DISK_MMIO_VIRT_H) return 0;
  low=(unsigned long)addr.l;
  if (low==NNIX_DISK_REG_BLOCK || low==NNIX_DISK_REG_STATUS || low==NNIX_DISK_REG_CMD ||
      low==NNIX_DISK_REG_PROBE)
    return 1;
  return low>=NNIX_DISK_BUF_BASE && low<NNIX_DISK_BUF_BASE+NNIX_DISK_BUF_SIZE;
}

static int nnix_disk_block_ok(void)
{
  if (!nnix_disk_attach()) return 0;
  if (nnix_disk_block.h!=0 || nnix_disk_block.l<0) {
    nnix_disk_set_status(NNIX_DISK_STATUS_RANGE);
    return 0;
  }
  if ((unsigned long)nnix_disk_block.l>=nnix_disk_blocks) {
    nnix_disk_set_status(NNIX_DISK_STATUS_RANGE);
    return 0;
  }
  return 1;
}

static void nnix_disk_seek_block(void)
{
  if (fseek(nnix_disk_file,(long)((unsigned long)nnix_disk_block.l*NNIX_DISK_BUF_SIZE),SEEK_SET)!=0)
    nnix_disk_set_status(NNIX_DISK_STATUS_IO);
  else nnix_disk_set_status(NNIX_DISK_STATUS_READY);
}

static void nnix_disk_do_command(cmd)
  int cmd;
{
  if (!nnix_disk_attach()) return;
  if (cmd==NNIX_DISK_CMD_FLUSH) {
    if (fflush(nnix_disk_file)!=0) nnix_disk_set_status(NNIX_DISK_STATUS_IO);
    else nnix_disk_set_status(NNIX_DISK_STATUS_READY);
    return;
  }
  if (!nnix_disk_block_ok()) return;
  nnix_disk_seek_block();
  if (nnix_disk_status!=NNIX_DISK_STATUS_READY) return;
  if (cmd==NNIX_DISK_CMD_READ) {
    if (fread(nnix_disk_buf,1,NNIX_DISK_BUF_SIZE,nnix_disk_file)!=NNIX_DISK_BUF_SIZE)
      nnix_disk_set_status(NNIX_DISK_STATUS_IO);
    else nnix_disk_set_status(NNIX_DISK_STATUS_READY);
    return;
  }
  if (cmd==NNIX_DISK_CMD_WRITE) {
    if (fwrite(nnix_disk_buf,1,NNIX_DISK_BUF_SIZE,nnix_disk_file)!=NNIX_DISK_BUF_SIZE)
      nnix_disk_set_status(NNIX_DISK_STATUS_IO);
    else if (fflush(nnix_disk_file)!=0)
      nnix_disk_set_status(NNIX_DISK_STATUS_IO);
    else nnix_disk_set_status(NNIX_DISK_STATUS_READY);
    return;
  }
  nnix_disk_set_status(NNIX_DISK_STATUS_BAD_CMD);
}

@ \MMIX\ is big-endian, so the staging window presents its bytes in big-endian
order regardless of the host. These four routines are the codec: they pack and
unpack a byte, wyde, tetra, or octa at a window offset, most-significant byte
first, and report the disk's latched status and probe magic. The probe answers
zero when no image is attached, so a guest that probes an imageless disk sees
``no device'' rather than a false positive.

@p
static octa nnix_disk_load(offset,size)
  unsigned long offset;
  int size;
{
  octa val;

  val.h=val.l=0;
  switch (size) {
  case 0: val.l=(unsigned int)nnix_disk_buf[offset];@+break;
  case 1:
    val.l=((unsigned int)nnix_disk_buf[offset]<<8)+nnix_disk_buf[offset+1];
    @+break;
  case 2:
    val.l=((unsigned int)nnix_disk_buf[offset]<<24)+((unsigned int)nnix_disk_buf[offset+1]<<16)+
      ((unsigned int)nnix_disk_buf[offset+2]<<8)+nnix_disk_buf[offset+3];
    @+break;
  case 3:
    val.h=((unsigned int)nnix_disk_buf[offset]<<24)+((unsigned int)nnix_disk_buf[offset+1]<<16)+
      ((unsigned int)nnix_disk_buf[offset+2]<<8)+nnix_disk_buf[offset+3];
    val.l=((unsigned int)nnix_disk_buf[offset+4]<<24)+((unsigned int)nnix_disk_buf[offset+5]<<16)+
      ((unsigned int)nnix_disk_buf[offset+6]<<8)+nnix_disk_buf[offset+7];
    @+break;
  }
  return val;
}

static void nnix_disk_store(offset,size,val)
  unsigned long offset;
  int size;
  octa val;
{
  switch (size) {
  case 0:
    nnix_disk_buf[offset]=(unsigned char)(val.l&0xff);
    @+break;
  case 1:
    nnix_disk_buf[offset]=(unsigned char)((val.l>>8)&0xff);
    nnix_disk_buf[offset+1]=(unsigned char)(val.l&0xff);
    @+break;
  case 2:
    nnix_disk_buf[offset]=(unsigned char)((val.l>>24)&0xff);
    nnix_disk_buf[offset+1]=(unsigned char)((val.l>>16)&0xff);
    nnix_disk_buf[offset+2]=(unsigned char)((val.l>>8)&0xff);
    nnix_disk_buf[offset+3]=(unsigned char)(val.l&0xff);
    @+break;
  case 3:
    nnix_disk_buf[offset]=(unsigned char)((val.h>>24)&0xff);
    nnix_disk_buf[offset+1]=(unsigned char)((val.h>>16)&0xff);
    nnix_disk_buf[offset+2]=(unsigned char)((val.h>>8)&0xff);
    nnix_disk_buf[offset+3]=(unsigned char)(val.h&0xff);
    nnix_disk_buf[offset+4]=(unsigned char)((val.l>>24)&0xff);
    nnix_disk_buf[offset+5]=(unsigned char)((val.l>>16)&0xff);
    nnix_disk_buf[offset+6]=(unsigned char)((val.l>>8)&0xff);
    nnix_disk_buf[offset+7]=(unsigned char)(val.l&0xff);
    @+break;
  }
}

static octa nnix_disk_status_octa(void)
{
  octa val;

  val.h=0, val.l=(unsigned int)nnix_disk_status;
  return val;
}

static octa nnix_disk_probe_octa(void)
{
  octa val;

  if (!nnix_disk_attach()) {
    val.h=val.l=0;
    return val;
  }
  val.h=NNIX_DISK_PROBE_MAGIC_H, val.l=NNIX_DISK_PROBE_MAGIC_L;
  return val;
}

@ The framebuffer is the first of two devices added for the graphical tier. It
occupies its own registers and a one-megabyte pixel aperture in the shared MMIO
region, and mirrors the disk's attach-on-demand, status-code style. Its mode
--- width, height, bits per pixel --- defaults to a modest 8-bit surface and is
reconfigurable through the registers before a frame is presented.

@p
#define NNIX_FB_REG_PROBE 0x2000UL
#define NNIX_FB_REG_STATUS 0x2008UL
#define NNIX_FB_REG_CMD 0x2010UL
#define NNIX_FB_REG_WIDTH 0x2018UL
#define NNIX_FB_REG_HEIGHT 0x2020UL
#define NNIX_FB_REG_BPP 0x2028UL
#define NNIX_FB_REG_SEQ 0x2030UL
#define NNIX_FB_PIX_BASE 0x100000UL
#define NNIX_FB_PIX_SIZE 0x100000UL /* 1 MB */
#define NNIX_FB_CMD_PRESENT 1
#define NNIX_FB_CMD_SETMODE 2
#define NNIX_FB_PROBE_MAGIC_H 0x4E4E4958U
#define NNIX_FB_PROBE_MAGIC_L 0x46423030U
#define NNIX_FB_STATUS_READY 0
#define NNIX_FB_STATUS_NO_OUTPUT 1
#define NNIX_FB_STATUS_BAD_MODE 2
#define NNIX_FB_STATUS_IO 4
#define NNIX_FB_STATUS_BAD_CMD 5
#define NNIX_FB_STATUS_BAD_REG 6
#define NNIX_FB_DEFAULT_WIDTH 640UL
#define NNIX_FB_DEFAULT_HEIGHT 400UL
#define NNIX_FB_DEFAULT_BPP 8UL

static int nnix_fb_status;
static unsigned long nnix_fb_width=NNIX_FB_DEFAULT_WIDTH;
static unsigned long nnix_fb_height=NNIX_FB_DEFAULT_HEIGHT;
static unsigned long nnix_fb_bpp=NNIX_FB_DEFAULT_BPP;
static unsigned long nnix_fb_seq;
static unsigned char nnix_fb_pixels[NNIX_FB_PIX_SIZE];
static int nnix_fb_path_checked;
static char *nnix_fb_path;

@ Framebuffer operations parallel the disk's: attach on demand against the path
in |NNIX_MMMIX_FB|, classify register versus pixel addresses, answer probe and
status, and pack or unpack pixels big-endian in the same codec style as the
disk window. Presenting a frame validates the mode, then writes the pixel
surface --- prefixed by a small header carrying the mode and a monotonically
increasing sequence number --- to a temporary file and renames it into place, so
a reader on the host never observes a half-written frame.

@p
static void nnix_fb_set_status(code)
  int code;
{
  nnix_fb_status=code;
}

static int nnix_fb_attach(void)
{
  if (nnix_fb_path_checked) return nnix_fb_path!=NULL;
  nnix_fb_path_checked=1;
  nnix_fb_path=getenv("NNIX_MMMIX_FB");
  if (!nnix_fb_path || !*nnix_fb_path) {
    nnix_fb_set_status(NNIX_FB_STATUS_NO_OUTPUT);
    return 0;
  }
  return 1;
}

static int nnix_fb_reg_is_mmio(addr)
  octa addr;
{
  return nnix_mmio_matches(addr,NNIX_FB_REG_PROBE) ||
    nnix_mmio_matches(addr,NNIX_FB_REG_STATUS) ||
    nnix_mmio_matches(addr,NNIX_FB_REG_CMD) ||
    nnix_mmio_matches(addr,NNIX_FB_REG_WIDTH) ||
    nnix_mmio_matches(addr,NNIX_FB_REG_HEIGHT) ||
    nnix_mmio_matches(addr,NNIX_FB_REG_BPP) ||
    nnix_mmio_matches(addr,NNIX_FB_REG_SEQ);
}

static int nnix_fb_pixels_is_mmio(addr)
  octa addr;
{
  unsigned long low;

  if ((unsigned int)addr.h!=NNIX_DISK_MMIO_H && (unsigned int)addr.h!=NNIX_DISK_MMIO_VIRT_H) return 0;
  low=(unsigned long)addr.l;
  return low>=NNIX_FB_PIX_BASE && low<NNIX_FB_PIX_BASE+NNIX_FB_PIX_SIZE;
}

static int nnix_fb_is_mmio(addr)
  octa addr;
{
  return nnix_fb_reg_is_mmio(addr) || nnix_fb_pixels_is_mmio(addr);
}

static octa nnix_fb_probe_octa(void)
{
  octa val;

  val.h=NNIX_FB_PROBE_MAGIC_H, val.l=NNIX_FB_PROBE_MAGIC_L;
  return val;
}

static octa nnix_fb_status_octa(void)
{
  octa val;

  val.h=0, val.l=(unsigned int)nnix_fb_status;
  return val;
}

static octa nnix_fb_pixel_load(offset,size)
  unsigned long offset;
  int size;
{
  octa val;

  val.h=val.l=0;
  switch (size) {
  case 0: val.l=(unsigned int)nnix_fb_pixels[offset];@+break;
  case 1:
    val.l=((unsigned int)nnix_fb_pixels[offset]<<8)+nnix_fb_pixels[offset+1];
    @+break;
  case 2:
    val.l=((unsigned int)nnix_fb_pixels[offset]<<24)+((unsigned int)nnix_fb_pixels[offset+1]<<16)+
      ((unsigned int)nnix_fb_pixels[offset+2]<<8)+nnix_fb_pixels[offset+3];
    @+break;
  case 3:
    val.h=((unsigned int)nnix_fb_pixels[offset]<<24)+((unsigned int)nnix_fb_pixels[offset+1]<<16)+
      ((unsigned int)nnix_fb_pixels[offset+2]<<8)+nnix_fb_pixels[offset+3];
    val.l=((unsigned int)nnix_fb_pixels[offset+4]<<24)+((unsigned int)nnix_fb_pixels[offset+5]<<16)+
      ((unsigned int)nnix_fb_pixels[offset+6]<<8)+nnix_fb_pixels[offset+7];
    @+break;
  }
  return val;
}

static void nnix_fb_pixel_store(offset,size,val)
  unsigned long offset;
  int size;
  octa val;
{
  switch (size) {
  case 0:
    nnix_fb_pixels[offset]=(unsigned char)(val.l&0xff);
    @+break;
  case 1:
    nnix_fb_pixels[offset]=(unsigned char)((val.l>>8)&0xff);
    nnix_fb_pixels[offset+1]=(unsigned char)(val.l&0xff);
    @+break;
  case 2:
    nnix_fb_pixels[offset]=(unsigned char)((val.l>>24)&0xff);
    nnix_fb_pixels[offset+1]=(unsigned char)((val.l>>16)&0xff);
    nnix_fb_pixels[offset+2]=(unsigned char)((val.l>>8)&0xff);
    nnix_fb_pixels[offset+3]=(unsigned char)(val.l&0xff);
    @+break;
  case 3:
    nnix_fb_pixels[offset]=(unsigned char)((val.h>>24)&0xff);
    nnix_fb_pixels[offset+1]=(unsigned char)((val.h>>16)&0xff);
    nnix_fb_pixels[offset+2]=(unsigned char)((val.h>>8)&0xff);
    nnix_fb_pixels[offset+3]=(unsigned char)(val.h&0xff);
    nnix_fb_pixels[offset+4]=(unsigned char)((val.l>>24)&0xff);
    nnix_fb_pixels[offset+5]=(unsigned char)((val.l>>16)&0xff);
    nnix_fb_pixels[offset+6]=(unsigned char)((val.l>>8)&0xff);
    nnix_fb_pixels[offset+7]=(unsigned char)(val.l&0xff);
    @+break;
  }
}

static void nnix_fb_do_setmode(void)
{
  if (nnix_fb_width==0 || nnix_fb_height==0 || nnix_fb_bpp!=8 ||
      nnix_fb_width*nnix_fb_height>NNIX_FB_PIX_SIZE) {
    nnix_fb_set_status(NNIX_FB_STATUS_BAD_MODE);
    return;
  }
  nnix_fb_set_status(NNIX_FB_STATUS_READY);
}

static void nnix_fb_present(void)
{
  char tmp_path[4096];
  FILE *f;
  unsigned char header[32];
  unsigned long pixel_count;

  if (!nnix_fb_attach()) return;
  pixel_count=nnix_fb_width*nnix_fb_height;
  if (pixel_count>NNIX_FB_PIX_SIZE) {
    nnix_fb_set_status(NNIX_FB_STATUS_BAD_MODE);
    return;
  }
  if (strlen(nnix_fb_path)+5>sizeof(tmp_path)) {
    nnix_fb_set_status(NNIX_FB_STATUS_IO);
    return;
  }
  sprintf(tmp_path,"%s.tmp",nnix_fb_path);
  f=fopen(tmp_path,"wb");
  if (!f) {
    nnix_fb_set_status(NNIX_FB_STATUS_IO);
    return;
  }
  nnix_fb_seq++;
  memset(header,0,sizeof(header));
  memcpy(header,"NNIXFRM0",8);
  header[8]=(unsigned char)(nnix_fb_width&0xff);
  header[9]=(unsigned char)((nnix_fb_width>>8)&0xff);
  header[10]=(unsigned char)((nnix_fb_width>>16)&0xff);
  header[11]=(unsigned char)((nnix_fb_width>>24)&0xff);
  header[12]=(unsigned char)(nnix_fb_height&0xff);
  header[13]=(unsigned char)((nnix_fb_height>>8)&0xff);
  header[14]=(unsigned char)((nnix_fb_height>>16)&0xff);
  header[15]=(unsigned char)((nnix_fb_height>>24)&0xff);
  header[16]=(unsigned char)(nnix_fb_bpp&0xff);
  header[17]=(unsigned char)((nnix_fb_bpp>>8)&0xff);
  header[18]=(unsigned char)((nnix_fb_bpp>>16)&0xff);
  header[19]=(unsigned char)((nnix_fb_bpp>>24)&0xff);
  header[20]=(unsigned char)(nnix_fb_seq&0xff);
  header[21]=(unsigned char)((nnix_fb_seq>>8)&0xff);
  header[22]=(unsigned char)((nnix_fb_seq>>16)&0xff);
  header[23]=(unsigned char)((nnix_fb_seq>>24)&0xff);
  if (fwrite(header,1,sizeof(header),f)!=sizeof(header) ||
      fwrite(nnix_fb_pixels,1,(size_t)pixel_count,f)!=pixel_count) {
    fclose(f);
    nnix_fb_set_status(NNIX_FB_STATUS_IO);
    return;
  }
  if (fclose(f)!=0) {
    nnix_fb_set_status(NNIX_FB_STATUS_IO);
    return;
  }
  if (rename(tmp_path,nnix_fb_path)!=0) {
    nnix_fb_set_status(NNIX_FB_STATUS_IO);
    return;
  }
  nnix_fb_set_status(NNIX_FB_STATUS_READY);
}

static void nnix_fb_do_command(cmd)
  int cmd;
{
  if (cmd==NNIX_FB_CMD_PRESENT) {
    nnix_fb_present();
    return;
  }
  if (cmd==NNIX_FB_CMD_SETMODE) {
    nnix_fb_do_setmode();
    return;
  }
  nnix_fb_set_status(NNIX_FB_STATUS_BAD_CMD);
}

@ The input-event device is the framebuffer's companion: it delivers keyboard
and pointer events to the graphical stack. Each event is one |octa| packing a
type, code, and value, popped from a host-side ring that is refilled from the
append-only file named in |NNIX_MMMIX_INPUT|. Its interrupt delivery mirrors the
TTY's |rQ|-bit convention exactly, using the next free low-half bit: |rQ|'s
lower half carries external interrupts, bit~8 is already NNIX's TTY bit, and
bits 8--15 otherwise hold |rA|'s floating-point exception codes rather than
|rQ| ones (see \.{mmix-pipe.w}'s |rQ|/|rA| bit-code section), so bit~9 is free.

@p
#define NNIX_INPUT_REG_PROBE 0x3000UL
#define NNIX_INPUT_REG_STATUS 0x3008UL
#define NNIX_INPUT_REG_CONTROL 0x3010UL
#define NNIX_INPUT_REG_EVENT 0x3018UL
#define NNIX_INPUT_PROBE_MAGIC_H 0x4E4E4958U
#define NNIX_INPUT_PROBE_MAGIC_L 0x494E5054U
#define NNIX_INPUT_CONTROL_INTERRUPT 1
#define NNIX_INPUT_INTERRUPT_BIT (1<<9)
#define NNIX_INPUT_QUEUE_CAP 256

static octa nnix_input_control={0,0};
static octa nnix_input_queue[NNIX_INPUT_QUEUE_CAP];
static unsigned long nnix_input_head;
static unsigned long nnix_input_tail;
static unsigned long nnix_input_count;
static char *nnix_input_path;
static int nnix_input_path_checked;
static long nnix_input_read_offset;
static unsigned long nnix_input_after_frame;
static int nnix_input_frame_released;
static unsigned long nnix_input_poll_interval=1;
static unsigned long nnix_input_poll_countdown;

@ The input device's operations: classify its registers, answer probe and
status, and push and pop events through the ring. The status word's bit 0
says an event is queued; bit 1 says none is and none ever can be, because no
event file is attached. The ring drops the oldest event
when it overflows rather than blocking the host. |nnix_input_poll_file| tails
the event file from where it last read, so events appended while the guest runs
are picked up incrementally; |nnix_input_poll_interrupt| is the per-tick hook
that raises the device's |rQ| bit when the guest has armed it and events are
waiting.
For deterministic GUI fixtures, |NNIX_MMMIX_INPUT_AFTER_FRAME| optionally
holds file input until the framebuffer sequence reaches the given decimal
number, then loads that finite fixture once. This is a presentation barrier,
not a cycle delay; ordinary input files keep their live tailing behavior
when the setting is absent.

@p
static int nnix_input_is_mmio(addr)
  octa addr;
{
  return nnix_mmio_matches(addr,NNIX_INPUT_REG_PROBE) ||
    nnix_mmio_matches(addr,NNIX_INPUT_REG_STATUS) ||
    nnix_mmio_matches(addr,NNIX_INPUT_REG_CONTROL) ||
    nnix_mmio_matches(addr,NNIX_INPUT_REG_EVENT);
}

static octa nnix_input_probe_octa(void)
{
  octa val;

  val.h=NNIX_INPUT_PROBE_MAGIC_H, val.l=NNIX_INPUT_PROBE_MAGIC_L;
  return val;
}

static octa nnix_input_status_octa(void)
{
  octa val;
  char *path;

  val.h=0, val.l=(nnix_input_count>0)?1:0;
  path=getenv("NNIX_MMMIX_INPUT");
  if (!nnix_input_count && (!path || !*path)) val.l|=2;
  return val;
}

static void nnix_input_push_event(ev)
  octa ev;
{
  unsigned long slot;

  if (nnix_input_count>=NNIX_INPUT_QUEUE_CAP) {
    nnix_input_tail=(nnix_input_tail+1)%NNIX_INPUT_QUEUE_CAP;
    nnix_input_count--;
  }
  slot=nnix_input_head;
  nnix_input_queue[slot]=ev;
  nnix_input_head=(nnix_input_head+1)%NNIX_INPUT_QUEUE_CAP;
  nnix_input_count++;
}

static octa nnix_input_pop_event(void)
{
  octa val;
  unsigned long slot;

  val.h=val.l=0;
  if (nnix_input_count==0) return val;
  slot=nnix_input_tail;
  val=nnix_input_queue[slot];
  nnix_input_tail=(nnix_input_tail+1)%NNIX_INPUT_QUEUE_CAP;
  nnix_input_count--;
  return val;
}

static void nnix_input_attach(void)
{
  char *path;

  if (nnix_input_path_checked) return;
  nnix_input_path_checked=1;
  path=getenv("NNIX_MMMIX_INPUT");
  if (path && *path) nnix_input_path=path;
  path=getenv("NNIX_MMMIX_INPUT_AFTER_FRAME");
  if (path && *path) nnix_input_after_frame=strtoul(path,NULL,10);
  path=getenv("NNIX_MMMIX_INPUT_POLL_INTERVAL");
  if (path && *path && !nnix_input_after_frame) {
    char *end;
    unsigned long interval=strtoul(path,&end,10);
    if (*path>='0' && *path<='9' && !*end && interval)
      nnix_input_poll_interval=interval;
  }
}

static void nnix_input_poll_file(void)
{
  FILE *f;
  unsigned char rec[8];
  octa ev;
  long size;

  nnix_input_attach();
  if (!nnix_input_path) return;
  if (nnix_input_frame_released) return;
  if (nnix_fb_seq<nnix_input_after_frame) return;
  f=fopen(nnix_input_path,"rb");
  if (!f) return;
  if (fseek(f,0L,SEEK_END)!=0) {
    fclose(f);
    return;
  }
  size=ftell(f);
  if (size<nnix_input_read_offset) nnix_input_read_offset=0;
  if (fseek(f,nnix_input_read_offset,SEEK_SET)!=0) {
    fclose(f);
    return;
  }
  while (fread(rec,1,8,f)==8) {
    ev.h=((unsigned int)rec[0]<<24)+((unsigned int)rec[1]<<16)+((unsigned int)rec[2]<<8)+rec[3];
    ev.l=((unsigned int)rec[4]<<24)+((unsigned int)rec[5]<<16)+((unsigned int)rec[6]<<8)+rec[7];
    nnix_input_push_event(ev);
    nnix_input_read_offset+=8;
  }
  fclose(f);
  if (nnix_input_after_frame) nnix_input_frame_released=1;
}

void nnix_input_poll_interrupt(void)
{
  /* The live viewer can batch host file checks. Queued interrupts and
     explicit device reads still take effect as before. */
  if (nnix_input_poll_countdown) nnix_input_poll_countdown--;
  else {
    nnix_input_poll_file();
    nnix_input_poll_countdown=nnix_input_poll_interval-1;
  }
  if (!(nnix_input_control.l&NNIX_INPUT_CONTROL_INTERRUPT)) return;
  if (nnix_input_count==0) return;
  g[rQ].o.l|=NNIX_INPUT_INTERRUPT_BIT;
  new_Q.l|=NNIX_INPUT_INTERRUPT_BIT;
}
@z
@x
@ If the |interactive_read_bit| of the |verbose| control is set,
the user is supposed to supply values dynamically. Otherwise
zero is read.

@p
octa spec_read @,@,@[ARGS((octa,int))@];@+@t}\6{@>
octa spec_read(addr,size)
  octa addr;
  int size;
{
  octa val;
  size&=0x3, addr.l&=-(1<<size);
  if (verbose&interactive_read_bit) {
    printf("** Read %s from loc %08x%08x: ",kind[size],addr.h,addr.l);
    fgets(buf,20,stdin);
    val=read_hex(buf);
  } else val.l=val.h=0;
  switch (size) {
case 0: val.l&=0xff;
case 1: val.l&=0xffff;
case 2: val.h=0;
case 3: break;
}
  if (verbose&show_spec_bit) {
    printf("   (spec_read ");
    switch (size) {
  case 0: printf("%02x",val.l);@+break;
  case 1: printf("%04x",val.l);@+break;
  case 2: printf("%08x",val.l);@+break;
  case 3: printf("%08x%08x",val.h,val.l);@+break;
    }
    printf(" from %08x%08x at time %d)\n",addr.h,addr.l,ticks.l);
  }
  return shift_left(val,(8-(1<<size)-(addr.l&7))<<3);
}
@y
@ Now the dispatchers. |spec_read| replaces the stock version, which only ever
prompted interactively or returned zero. It classifies the address against each
device in turn --- TTY, disk, framebuffer, input --- and serves the read from
that device's registers or data window, shifting the result into place for the
requested width exactly as the original did. An address that matches no device
falls through to Knuth's original behaviour: prompt when the interactive read
bit is set, otherwise return zero. So the stock semantics survive intact for any
address the NNIX devices do not claim.

@p
octa spec_read @,@,@[ARGS((octa,int))@];@+@t}\6{@>
octa spec_read(addr,size)
  octa addr;
  int size;
{
  octa val;
  unsigned long low;
  unsigned long offset;

  size&=0x3, addr.l&=-(1<<size);
  if (nnix_tty_is_mmio(addr)) {
    if ((unsigned long)addr.l==NNIX_TTY_REG_STATUS)
      val=nnix_tty_status_octa();
    else if ((unsigned long)addr.l==NNIX_TTY_REG_DATA)
      val=nnix_tty_read_byte_octa();
    else if ((unsigned long)addr.l==NNIX_TTY_REG_CONTROL)
      val=nnix_tty_control;
    else
      val=nnix_tty_probe_octa();
    if (nnix_tty_debug_on())
      nnix_tty_debugf("mmio read reg=%02lx -> %08x%08x",
        (unsigned long)addr.l,val.h,val.l);
    return shift_left(val,(8-(1<<size)-(addr.l&7))<<3);
  }
  if (nnix_disk_is_mmio(addr)) {
    low=(unsigned long)addr.l;
    if (low==NNIX_DISK_REG_BLOCK)
      val=nnix_disk_block;
    else if (low==NNIX_DISK_REG_STATUS) {
      nnix_disk_attach();
      val=nnix_disk_status_octa();
    } else if (low==NNIX_DISK_REG_CMD)
      val.h=val.l=0;
    else if (low==NNIX_DISK_REG_PROBE)
      val=nnix_disk_probe_octa();
    else {
      offset=low-NNIX_DISK_BUF_BASE;
      if (offset+(1UL<<size)>NNIX_DISK_BUF_SIZE) {
        nnix_disk_set_status(NNIX_DISK_STATUS_BAD_REG);
        val.h=val.l=0;
      } else val=nnix_disk_load(offset,size);
    }
    return shift_left(val,(8-(1<<size)-(addr.l&7))<<3);
  }
  if (nnix_fb_is_mmio(addr)) {
    low=(unsigned long)addr.l;
    if (low==NNIX_FB_REG_PROBE)
      val=nnix_fb_probe_octa();
    else if (low==NNIX_FB_REG_STATUS) {
      nnix_fb_attach();
      val=nnix_fb_status_octa();
    } else if (low==NNIX_FB_REG_CMD)
      val.h=val.l=0;
    else if (low==NNIX_FB_REG_WIDTH) {
      val.h=0, val.l=(unsigned int)nnix_fb_width;
    } else if (low==NNIX_FB_REG_HEIGHT) {
      val.h=0, val.l=(unsigned int)nnix_fb_height;
    } else if (low==NNIX_FB_REG_BPP) {
      val.h=0, val.l=(unsigned int)nnix_fb_bpp;
    } else if (low==NNIX_FB_REG_SEQ) {
      val.h=0, val.l=(unsigned int)nnix_fb_seq;
    } else {
      offset=low-NNIX_FB_PIX_BASE;
      if (offset+(1UL<<size)>NNIX_FB_PIX_SIZE) {
        nnix_fb_set_status(NNIX_FB_STATUS_BAD_REG);
        val.h=val.l=0;
      } else val=nnix_fb_pixel_load(offset,size);
    }
    return shift_left(val,(8-(1<<size)-(addr.l&7))<<3);
  }
  if (nnix_input_is_mmio(addr)) {
    low=(unsigned long)addr.l;
    if (low==NNIX_INPUT_REG_PROBE)
      val=nnix_input_probe_octa();
    else if (low==NNIX_INPUT_REG_STATUS) {
      nnix_input_poll_file();
      val=nnix_input_status_octa();
    } else if (low==NNIX_INPUT_REG_CONTROL)
      val=nnix_input_control;
    else
      val=nnix_input_pop_event();
    return shift_left(val,(8-(1<<size)-(addr.l&7))<<3);
  }
  if (verbose&interactive_read_bit) {
    printf("** Read %s from loc %08x%08x: ",kind[size],addr.h,addr.l);
    fgets(buf,20,stdin);
    val=read_hex(buf);
  } else val.l=val.h=0;
  switch (size) {
case 0: val.l&=0xff;
case 1: val.l&=0xffff;
case 2: val.h=0;
case 3: break;
}
  if (verbose&show_spec_bit) {
    printf("   (spec_read ");
    switch (size) {
  case 0: printf("%02x",val.l);@+break;
  case 1: printf("%04x",val.l);@+break;
  case 2: printf("%08x",val.l);@+break;
  case 3: printf("%08x%08x",val.h,val.l);@+break;
    }
    printf(" from %08x%08x at time %d)\n",addr.h,addr.l,ticks.l);
  }
  return shift_left(val,(8-(1<<size)-(addr.l&7))<<3);
}
@z
@x
@ The default |spec_write| just reports its arguments, without actually
writing anything.

@p
void spec_write @,@,@[ARGS((octa,octa,int))@];@+@t}\6{@>
void spec_write(addr,val,size)
  octa addr,val;
  int size;
{
  if (verbose&show_spec_bit) {
    size&=0x3, addr.l&=-(1<<size);
    val=shift_right(val,(8-(1<<size)-(addr.l&7))<<3,1);
    printf("   (spec_write ");
    switch (size) {
  case 0: printf("%02x",val.l);@+break;
  case 1: printf("%04x",val.l);@+break;
  case 2: printf("%08x",val.l);@+break;
  case 3: printf("%08x%08x",val.h,val.l);@+break;
    }
    printf(" to %08x%08x at time %d)\n",addr.h,addr.l,ticks.l);
  }
}
@y
@ |spec_write| is the mirror image: it classifies the address the same way and
routes the write to the owning device --- a transmitted byte or control word for
the TTY, a latched block or command for the disk, a mode change or frame
present for the framebuffer, an armed interrupt for the input device --- and
otherwise falls through to the stock trace-only behaviour. Between them, these
two functions are the whole memory-mapped contract the rest of NNIX sees.

@p
void spec_write @,@,@[ARGS((octa,octa,int))@];@+@t}\6{@>
void spec_write(addr,val,size)
  octa addr,val;
  int size;
{
  unsigned long low;
  unsigned long offset;

  size&=0x3, addr.l&=-(1<<size);
  val=shift_right(val,(8-(1<<size)-(addr.l&7))<<3,1);
  if (nnix_tty_is_mmio(addr)) {
    low=(unsigned long)addr.l;
    if (low==NNIX_TTY_REG_DATA)
      nnix_tty_write_byte(val);
    else if (low==NNIX_TTY_REG_CONTROL)
      nnix_tty_control=val;
    if (nnix_tty_debug_on())
      nnix_tty_debugf("mmio write reg=%02lx val=%08x%08x",low,val.h,val.l);
    return;
  }
  if (nnix_disk_is_mmio(addr)) {
    low=(unsigned long)addr.l;
    if (low==NNIX_DISK_REG_BLOCK)
      nnix_disk_block=val;
    else if (low==NNIX_DISK_REG_STATUS)
      nnix_disk_set_status((int)val.l);
    else if (low==NNIX_DISK_REG_CMD)
      nnix_disk_do_command((int)val.l);
    else if (low==NNIX_DISK_REG_PROBE)
      nnix_disk_set_status(NNIX_DISK_STATUS_BAD_REG);
    else {
      offset=low-NNIX_DISK_BUF_BASE;
      if (offset+(1UL<<size)>NNIX_DISK_BUF_SIZE)
        nnix_disk_set_status(NNIX_DISK_STATUS_BAD_REG);
      else nnix_disk_store(offset,size,val);
    }
    return;
  }
  if (nnix_fb_is_mmio(addr)) {
    low=(unsigned long)addr.l;
    if (low==NNIX_FB_REG_PROBE)
      nnix_fb_set_status(NNIX_FB_STATUS_BAD_REG);
    else if (low==NNIX_FB_REG_STATUS)
      nnix_fb_set_status((int)val.l);
    else if (low==NNIX_FB_REG_CMD)
      nnix_fb_do_command((int)val.l);
    else if (low==NNIX_FB_REG_WIDTH)
      nnix_fb_width=(unsigned long)val.l;
    else if (low==NNIX_FB_REG_HEIGHT)
      nnix_fb_height=(unsigned long)val.l;
    else if (low==NNIX_FB_REG_BPP)
      nnix_fb_bpp=(unsigned long)val.l;
    else if (low==NNIX_FB_REG_SEQ)
      nnix_fb_set_status(NNIX_FB_STATUS_BAD_REG);
    else {
      offset=low-NNIX_FB_PIX_BASE;
      if (offset+(1UL<<size)>NNIX_FB_PIX_SIZE)
        nnix_fb_set_status(NNIX_FB_STATUS_BAD_REG);
      else nnix_fb_pixel_store(offset,size,val);
    }
    return;
  }
  if (nnix_input_is_mmio(addr)) {
    low=(unsigned long)addr.l;
    if (low==NNIX_INPUT_REG_CONTROL)
      nnix_input_control=val;
    return;
  }
  if (verbose&show_spec_bit) {
    printf("   (spec_write ");
    switch (size) {
  case 0: printf("%02x",val.l);@+break;
  case 1: printf("%04x",val.l);@+break;
  case 2: printf("%08x",val.l);@+break;
  case 3: printf("%08x%08x",val.h,val.l);@+break;
    }
    printf(" to %08x%08x at time %d)\n",addr.h,addr.l,ticks.l);
  }
}
@z
