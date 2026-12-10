% This file is part of the NNIX distribution.
% mms-mmmix-compat: rewrite PL/MMIX compiler assembly for mmmix loading.

\def\title{MMS-MMMIX-COMPAT}
\def\MMIX{\.{MMIX}}
\def\MMIXAL{\.{MMIXAL}}
\def\Hex#1{\hbox{$^{\scriptscriptstyle\#}$\tt#1}} % hex constant

@* Introduction. The PL/MMIX compiler emits the NNIX kernel with its
addresses in negative virtual form---\Hex{FFFFFFFF8$xxxxxxx$} for
kernel text, \Hex{FFFFFFFF9$xxxxxxx$} for kernel data---and
materializes 64-bit constants such as the trap vector addresses with
the usual four-instruction |SETH|/|ORMH|/|ORML|/|ORL| sequence. The
\.{mmmix} pipeline simulator, whose hex loader places bytes at
physical addresses, reaches the same memory through the
\Hex{80000000$xxxxxxxx$} alias instead. So between the compiler and
\MMIXAL\ the assembly text needs a mechanical rewrite, and this
filter performs it:
$$\.{mms-mmmix-compat < kernel.mms > kernel-mmmix.mms}$$

(The distribution carries this filter as a small \.{CWEB} program of
its own so that rebuilding the kernel needs no tools beyond \.{CWEB},
a C~compiler, and the \MMIX\ suite itself.)

@ Three rewrites happen, and their order matters. First, every literal
address \Hex{FFFFFFFF8$xxxxxxx$} or \Hex{FFFFFFFF9$xxxxxxx$} becomes
\Hex{800000008$xxxxxxx$} or \Hex{800000009$xxxxxxx$}. Second, the
five-line sequence that loads a trap vector register,
$$\vbox{\halign{\.{#}\hfil\cr
SETH\ \ \ \ \$r,\#FFFF\cr
ORMH\ \ \ \ \$r,\#FFFF\cr
ORML\ \ \ \ \$r,\#8000\cr
ORL\ \ \ \ \ \$r,\#0000\cr
PUT\ \ \ \ \ rTT,\$r\cr}}$$
collapses to |GETA| \.{\$r,DynTrapVector} followed by \.{PUT rTT,\$r}
(and the variant ending \.{ORL \$r,\#0004; PUT rT,\$r} collapses to a
|GETA| of \.{ForcedTrapVector}): under \.{mmmix} the handler's
physical address is within |GETA| range of the boot code, and the
four-instruction negative form would name an address the loader never
populated. Third, every {\it remaining\/} four-instruction constant
whose value has the kernel-window shape---|SETH| \Hex{FFFF}, |ORMH|
\Hex{FFFF}, |ORML| \Hex{8$xxx$} or \Hex{9$xxx$}, then any |ORL|---is
rewritten to build the physical alias, |SETH| \Hex{8000} and |ORMH|
\Hex{0000} with the low half unchanged. The trap-vector rewrite must
run first because the kernel-window pattern is a prefix of it.

@ One irritant complicates the pattern matching. The compiler
interleaves source markers of the form \.{!~node-line~$n$} with the
assembly, sometimes as a line of their own ahead of an instruction and
sometimes merged onto the end of one as a comment. The matcher
tolerates both placements at every position: replaced trap-vector
sequences drop their markers (the replacement is new code with no
source line), while the kernel-window rewrite keeps each standalone
marker line ahead of the instruction it announced.

@c
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
@<Preprocessor definitions@>@;
@<Global variables@>@;
@<Subroutines@>@;
@#
int main(void)
{
  size_t i;
  @<Set binary I/O mode when the host demands it@>;
  read_all_lines(stdin);
  for (i=0;i<nlines;i++) rewrite_address_literals(lines[i]);
  @<Scan the lines, rewriting matched sequences@>;
  return 0;
}

@ The rewritten text must reach \MMIXAL\ with plain |'\n'| line
endings even when this program runs on Windows outside a POSIX layer,
where the C library would otherwise expand each newline to \.{CRLF}.
(Cygwin defines neither macro tested here and needs no help.)

@<Set binary I/O mode when the host demands it@>=
#if defined(_WIN32) && !defined(__CYGWIN__)
  _setmode(_fileno(stdin),_O_BINARY);
  _setmode(_fileno(stdout),_O_BINARY);
#endif

@ @<Preprocessor definitions@>=
#if defined(_WIN32) && !defined(__CYGWIN__)
#include <io.h>
#include <fcntl.h>
#endif

@* Line storage. The sequence rewrites need several lines of
lookahead, so the whole input---a couple of megabytes for the full
kernel---is simply read into an array of lines first. Line
terminators are stripped on the way in (tolerating \.{CRLF} input)
and reattached as |'\n'| on the way out; whether the final line ended
with a newline is remembered so the output can preserve the fact.

@<Global variables@>=
char **lines;
size_t nlines, caplines;
int ends_with_newline=1;

@ @<Subroutines@>=
static void *xmalloc(size_t n)
{
  void *p=malloc(n);
  if (!p) {
    fprintf(stderr,"mms-mmmix-compat: out of memory\n");
@.out of memory@>
    exit(1);
  }
  return p;
}
static void push_line(char *s,size_t len)
{
  char *copy;
  if (nlines==caplines) {
    caplines=caplines? caplines*2: 4096;
    lines=realloc(lines,caplines*sizeof(char*));
    if (!lines) {
      fprintf(stderr,"mms-mmmix-compat: out of memory\n");
      exit(1);
    }
  }
  copy=xmalloc(len+1);
  memcpy(copy,s,len);@+ copy[len]='\0';
  lines[nlines++]=copy;
}

@ When |fgets| fills the buffer without reaching a newline the chunk
continues the previous line, so it is appended rather than pushed;
assembly lines are short, but a truncated line silently breaking a
pattern would be a miserable bug to find.

@<Subroutines@>=
static void read_all_lines(FILE *in)
{
  static char buf[1<<16];
  int continuing=0;
  while (fgets(buf,sizeof buf,in)) {
    size_t len=strlen(buf);
    int complete=(len>0 && buf[len-1]=='\n');
    ends_with_newline=complete;
    while (len>0 && (buf[len-1]=='\n'||buf[len-1]=='\r')) len--;
    if (continuing) {
      char *prev=lines[nlines-1];
      size_t plen=strlen(prev);
      char *merged=xmalloc(plen+len+1);
      memcpy(merged,prev,plen);
      memcpy(merged+plen,buf,len);
      merged[plen+len]='\0';
      free(prev);
      lines[nlines-1]=merged;
    }@+else push_line(buf,len);
    continuing=!complete && !feof(in);
  }
}

@* The address-literal rewrite. A negative kernel address is the
ten-character prefix \.{\#FFFFFFFF8} or \.{\#FFFFFFFF9} followed by at
least seven more hexadecimal digits. Both spellings of the physical
alias have the same length, so the replacement is done in place:
\.{FFFFFFFF} becomes \.{80000000} and the ninth digit stays.

@<Subroutines@>=
static int is_hex(int c)
{
  return isxdigit((unsigned char)c);
}
static void rewrite_address_literals(char *s)
{
  char *p=s;
  while ((p=strstr(p,"#FFFFFFFF"))!=NULL) {
    int i,ok=(p[9]=='8'||p[9]=='9');
    for (i=10;ok&&i<17;i++)
      if (!is_hex((unsigned char)p[i])) ok=0;
    if (ok) memcpy(p+1,"80000000",8);
    p+=9;
  }
}

@* Matching instruction sequences. A ``part'' of a sequence is one
expected instruction: an optional standalone marker line, then a line
whose body---after stripping one trailing merged marker---must match.
|take_part| consumes both from the line array; the callers then test
the body.

@<Global variables@>=
typedef struct {
  int marker; /* index of the standalone marker line, or $-1$ */
  int line; /* index of the instruction line */
  char body[1<<12]; /* its comment-stripped text */
} part;

@ @<Subroutines@>=
static int is_marker_line(char *s)
{
  if (strncmp(s,"! node-line ",12)!=0) return 0;
  s+=12;
  if (!isdigit((unsigned char)*s)) return 0;
  while (isdigit((unsigned char)*s)) s++;
  return *s=='\0';
}
static void strip_trailing_marker(char *s,char *body,size_t cap)
{
  size_t len=strlen(s), end=len;
  if (len>0 && isdigit((unsigned char)s[len-1])) {
    size_t d=len;
    while (d>0 && isdigit((unsigned char)s[d-1])) d--;
    if (d>=13 && strncmp(s+d-13," ! node-line ",13)==0) end=d-13;
  }
  if (end>=cap) end=cap-1;
  memcpy(body,s,end);@+ body[end]='\0';
}
static int take_part(size_t i,part *p)
{
  if (i>=nlines) return -1;
  p->marker=-1;
  if (is_marker_line(lines[i])) {
    p->marker=(int)i;@+ i++;
    if (i>=nlines) return -1;
  }
  p->line=(int)i;
  strip_trailing_marker(lines[i],p->body,sizeof p->body);
  return (int)(i+1);
}

@ The instruction bodies come from the compiler with fixed column
layout, so matching is a literal prefix (eight blanks, the mnemonic,
blanks out to the operand column), a register token, and a literal
suffix. The register of the first line of a sequence is captured;
later lines must repeat it exactly.

@<Subroutines@>=
static int is_reg_char(int c)
{
  return isalnum((unsigned char)c)||c=='_';
}
static int match_instr(char *body,const char *prefix,const char *suffix,
  char *reg,size_t regcap)
{
  size_t plen=strlen(prefix), rlen;
  char *r,*e;
  if (strncmp(body,prefix,plen)!=0) return 0;
  r=body+plen;
  if (*r!='$') return 0;
  e=r+1;
  while (is_reg_char((unsigned char)*e)) e++;
  if (e==r+1) return 0;
  rlen=(size_t)(e-r);
  if (strcmp(e,suffix)!=0) return 0;
  if (reg[0]=='\0') {
    if (rlen>=regcap) return 0;
    memcpy(reg,r,rlen);@+ reg[rlen]='\0';
  }@+else if (rlen!=strlen(reg)||strncmp(r,reg,rlen)!=0) return 0;
  return 1;
}
static int match_put(char *body,const char *sreg,const char *reg)
{
  char prefix[64];
  size_t plen;
  sprintf(prefix,"        PUT     %s,",sreg);
  plen=strlen(prefix);
  if (strncmp(body,prefix,plen)!=0) return 0;
  return strcmp(body+plen,reg)==0;
}

@* The trap-vector rewrite. |try_trap_vector| attempts the five-line
sequence at line |i|; the |orl_imm|, |sreg|, and |vector| parameters
select between the \.{rTT}/\.{DynTrapVector} and
\.{rT}/\.{ForcedTrapVector} variants. On a match it prints the
two-line replacement and returns the index just past the sequence;
zero means no match (index zero can never follow a five-line match,
so it is free to serve as the failure value).

@<Subroutines@>=
static size_t try_trap_vector(size_t i,const char *orl_imm,
  const char *sreg,const char *vector,FILE *out)
{
  part p[5];
  char reg[64];
  int j=(int)i,k;
  static const char *prefix[4]={
    "        SETH    ","        ORMH    ","        ORML    ",
    "        ORL     "};
  const char *suffix[4];
  suffix[0]=",#FFFF";@+ suffix[1]=",#FFFF";@+ suffix[2]=",#8000";
  suffix[3]=orl_imm;
  reg[0]='\0';
  for (k=0;k<4;k++) {
    j=take_part((size_t)j,&p[k]);
    if (j<0||!match_instr(p[k].body,prefix[k],suffix[k],reg,sizeof reg))
      return 0;
  }
  j=take_part((size_t)j,&p[4]);
  if (j<0||!match_put(p[4].body,sreg,reg)) return 0;
  fprintf(out,"        GETA    %s,%s\n        PUT     %s,%s\n",
    reg,vector,sreg,reg);
  return (size_t)j;
}

@* The kernel-window rewrite. |try_kernel_window| attempts the
four-line constant at line |i|: |SETH| and |ORMH| of \Hex{FFFF}, an
|ORML| whose four-digit immediate starts with 8 or~9, and an |ORL|
with any four-digit immediate. The rewrite changes only the two high
halves; each standalone marker line rides along in front of its
instruction.

@<Subroutines@>=
static size_t try_kernel_window(size_t i,FILE *out)
{
  part p[4];
  char reg[64];
  char orml_imm[8],orl_imm[8];
  char pre[64];
  size_t plen;
  int j=(int)i,k;
  reg[0]='\0';
  j=take_part((size_t)j,&p[0]);
  if (j<0||!match_instr(p[0].body,"        SETH    ",",#FFFF",reg,sizeof reg))
    return 0;
  j=take_part((size_t)j,&p[1]);
  if (j<0||!match_instr(p[1].body,"        ORMH    ",",#FFFF",reg,sizeof reg))
    return 0;
  j=take_part((size_t)j,&p[2]);
  if (j<0) return 0;
  sprintf(pre,"        ORML    %s,#",reg);
  plen=strlen(pre);
  if (strncmp(p[2].body,pre,plen)!=0) return 0;
  if (p[2].body[plen]!='8'&&p[2].body[plen]!='9') return 0;
  for (k=0;k<4;k++)
    if (!is_hex((unsigned char)p[2].body[plen+k])) return 0;
  if (p[2].body[plen+4]!='\0') return 0;
  memcpy(orml_imm,p[2].body+plen,4);@+ orml_imm[4]='\0';
  j=take_part((size_t)j,&p[3]);
  if (j<0) return 0;
  sprintf(pre,"        ORL     %s,#",reg);
  plen=strlen(pre);
  if (strncmp(p[3].body,pre,plen)!=0) return 0;
  for (k=0;k<4;k++)
    if (!is_hex((unsigned char)p[3].body[plen+k])) return 0;
  if (p[3].body[plen+4]!='\0') return 0;
  memcpy(orl_imm,p[3].body+plen,4);@+ orl_imm[4]='\0';
  if (p[0].marker>=0) fprintf(out,"%s\n",lines[p[0].marker]);
  fprintf(out,"        SETH    %s,#8000\n",reg);
  if (p[1].marker>=0) fprintf(out,"%s\n",lines[p[1].marker]);
  fprintf(out,"        ORMH    %s,#0000\n",reg);
  if (p[2].marker>=0) fprintf(out,"%s\n",lines[p[2].marker]);
  fprintf(out,"        ORML    %s,#%s\n",reg,orml_imm);
  if (p[3].marker>=0) fprintf(out,"%s\n",lines[p[3].marker]);
  fprintf(out,"        ORL     %s,#%s\n",reg,orl_imm);
  return (size_t)j;
}

@* The scan. Each position tries the three sequence rewrites in
precedence order; on a match the scan resumes past the consumed lines,
otherwise the line is copied through unchanged. (The address-literal
rewrite already ran over every line before this loop.)

@<Scan the lines, rewriting matched sequences@>=
i=0;
while (i<nlines) {
  size_t next;
  next=try_trap_vector(i,",#0000","rTT","DynTrapVector",stdout);
  if (!next) next=try_trap_vector(i,",#0004","rT","ForcedTrapVector",stdout);
  if (!next) next=try_kernel_window(i,stdout);
  if (next) {@+ i=next;@+ continue;@+ }
  if (i+1==nlines && !ends_with_newline) fputs(lines[i],stdout);
  else fprintf(stdout,"%s\n",lines[i]);
  i++;
}

@* Index.
