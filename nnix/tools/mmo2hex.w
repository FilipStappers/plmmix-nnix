% This file is part of the NNIX distribution.
% mmo2hex: convert an mmotype listing into the mmmix hex image format.

\def\title{MMO2HEX}
\def\MMIX{\.{MMIX}}
\def\MMIXAL{\.{MMIXAL}}
\def\Hex#1{\hbox{$^{\scriptscriptstyle\#}$\tt#1}} % hex constant

@* Introduction. The \.{mmmix} pipeline simulator does not load
\.{mmo} object files; it initializes its memory from a plain-text
``hex'' format defined in \.{mmmix.w}: an address line of twelve
hexadecimal digits followed by a colon, then any number of data lines
each holding one octabyte as sixteen hexadecimal digits preceded by a
blank. This program produces that format for the NNIX kernel. Rather
than parse the binary \.{mmo} format a second time, it reads the
human-readable listing that Knuth's \.{mmotype} utility already
produces, so the intended pipeline is
$$\.{mmotype kernel.mmo | mmo2hex > kernel.hex}$$
and the only input this program ever sees is ordinary text on standard
input.

(The distribution carries this step as a small \.{CWEB} program of its
own so that rebuilding the kernel needs no tools beyond \.{CWEB}, a
C~compiler, and the \MMIX\ suite itself.)

@ Two quirks of the kernel object make this more than a change of
radix. First, the physical address usually comes from clearing the
sign bit of the virtual address (the kernel text segment lives at
\Hex{8000000000000000} and above), but the object also carries
kernel-data initializers under negative virtual addresses like
\Hex{FFFFFFFF9001A000}; at run time \.{mmmix} reaches those bytes
through the low 32-bit physical alias (here \Hex{9001A000}), so the
converter must preserve that mapping instead of discarding the
initializer. Second, \MMIXAL\ emits a forward reference as {\it two\/}
records for the same address: the original tetrabyte, whose opcode and
X~byte are already correct, and a later ``fixup'' whose value is only
the relative displacement that belongs in the instruction's offset
field. The two must be merged, not overwritten.

@ We assume a compiler with the 64-bit |unsigned long long| type of
C99, which every compiler new enough to build the rest of the
distribution provides; this spares us the two-tetra |octa| structure
that the MMIXware sources carry for the sake of ancient compilers.

@s octa int
@s tetra int

@c
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
@<Preprocessor definitions@>@;
typedef unsigned long long octa;
typedef unsigned int tetra;
@<Global variables@>@;
@<Subroutines@>@;
@#
int main(void)
{
  @<Set binary output mode when the host demands it@>;
  @<Read the listing on standard input into the tetra table@>;
  if (tet_count==0) {
    fprintf(stderr,"ERROR: no data parsed from mmotype output\n");
@.ERROR: no data...@>
    return 1;
  }
  @<Pair tetras into octabytes at physical addresses@>;
  @<Fill the kernel data segment with zero octabytes@>;
  @<Output the hex image@>;
  return 0;
}

@ The output must reach \.{mmmix} with plain |'\n'| line endings even
when this program runs on Windows outside a POSIX layer, where the C
library would otherwise expand each newline to \.{CRLF}. (Cygwin
defines neither macro tested here and needs no help.)

@<Set binary output mode when the host demands it@>=
#if defined(_WIN32) && !defined(__CYGWIN__)
  _setmode(_fileno(stdout),_O_BINARY);
#endif

@ @<Preprocessor definitions@>=
#if defined(_WIN32) && !defined(__CYGWIN__)
#include <io.h>
#include <fcntl.h>
#endif

@* The address table. Everything this program does is a manipulation
of one map from 64-bit addresses to values: first virtual tetra
addresses to tetrabytes as the listing is read, then physical octabyte
addresses to octabytes as they are paired for output. A modest
open-addressing hash table with multiplicative hashing serves both
uses; it grows by doubling when it is 70~percent full, so neither the
size of the kernel nor the zero-fill of the data segment needs to be
known in advance.

@<Global variables@>=
typedef struct {
  octa key; /* the address */
  octa val; /* tetra or octabyte stored there */
  int used;
} entry;
typedef struct {
  entry *e;
  size_t cap; /* allocated slots, always a power of two */
  size_t n; /* slots in use */
} map;
map tets; /* virtual tetra address to tetrabyte */
map octs; /* physical octabyte address to octabyte */
size_t tet_count; /* |tets.n| after input, kept for the error check */

@ @<Subroutines@>=
static void *xmalloc(size_t n)
{
  void *p=malloc(n);
  if (!p) {
    fprintf(stderr,"mmo2hex: out of memory\n");
@.out of memory@>
    exit(1);
  }
  return p;
}
static void map_init(map *m,size_t cap)
{
  m->cap=cap;@+ m->n=0;
  m->e=xmalloc(cap*sizeof(entry));
  memset(m->e,0,cap*sizeof(entry));
}

@ Multiplication by a golden-ratio constant scatters the mostly
sequential addresses; linear probing then finds the key's slot or the
empty slot where it belongs.

@<Subroutines@>=
static size_t map_slot(map *m,octa key)
{
  size_t i=(size_t)((key*0x9E3779B97F4A7C15ULL)&(m->cap-1));
  while (m->e[i].used && m->e[i].key!=key) i=(i+1)&(m->cap-1);
  return i;
}

@ Insertion reports whether the key was already present and hands back
the old value, because a repeated address in the listing is precisely
the fixup case that needs merging.

@<Subroutines@>=
static void map_grow(map *m);
static int map_put(map *m,octa key,octa val,octa *old)
{
  size_t i;
  if (m->n*10>=m->cap*7) map_grow(m);
  i=map_slot(m,key);
  if (m->e[i].used) {
    if (old) *old=m->e[i].val;
    m->e[i].val=val;
    return 1;
  }
  m->e[i].used=1;@+ m->e[i].key=key;@+ m->e[i].val=val;
  m->n++;
  return 0;
}
static int map_get(map *m,octa key,octa *val)
{
  size_t i=map_slot(m,key);
  if (!m->e[i].used) return 0;
  if (val) *val=m->e[i].val;
  return 1;
}
static void map_grow(map *m)
{
  map bigger;
  size_t i;
  map_init(&bigger,m->cap*2);
  for (i=0;i<m->cap;i++)
    if (m->e[i].used) map_put(&bigger,m->e[i].key,m->e[i].val,NULL);
  free(m->e);
  *m=bigger;
}

@* Reading the listing. A memory record in \.{mmotype}'s listing is a
line whose interesting part, after leading blanks, has the shape
$$\hbox{\tt 0000000080001000: e3010000\ \ (SETL \$1,\#0000)}$$
that is, sixteen {\it lowercase\/} hexadecimal digits, a colon,
whitespace, and eight hexadecimal digits ended by a non-identifier
character. Every other line---the preamble, symbol table, instruction
commentary---fails this test and is ignored.

@<Subroutines@>=
static int is_lohex(int c)
{
  return (c>='0'&&c<='9')||(c>='a'&&c<='f');
}
static int hexval(int c)
{
  if (c>='0'&&c<='9') return c-'0';
  if (c>='a'&&c<='f') return c-'a'+10;
  if (c>='A'&&c<='F') return c-'A'+10;
  return -1;
}
static int parse_record(char *s,octa *addr,tetra *data)
{
  int i,v;
  octa a=0;
  tetra d=0;
  for (i=0;i<16;i++) {
    if (!is_lohex((unsigned char)s[i])) return 0;
    a=(a<<4)|(octa)hexval(s[i]);
  }
  if (s[16]!=':') return 0;
  s+=17;
  if (!isspace((unsigned char)*s)) return 0;
  while (isspace((unsigned char)*s)) s++;
  for (i=0;i<8;i++) {
    v=hexval((unsigned char)s[i]);
    if (v<0) return 0;
    d=(d<<4)|(tetra)v;
  }
  if (isalnum((unsigned char)s[8])||s[8]=='_') return 0;
  *addr=a;@+ *data=d;
  return 1;
}

@ \MMIXAL\ records the exact, possibly unaligned, current location
when a data run begins mid-tetra (a |BYTE| string starting at an odd
address, say), and \.{mmotype} prints that unaligned address verbatim.
The data that follows is nevertheless a full four-byte tetra that the
loader places at the tetra {\it containing\/} the address, so the
table is keyed by the aligned address. When a key repeats, the second
record is a fixup: we keep the high two bytes (opcode and X~register)
of the original and patch in the low two bytes of the fixup---except
for |JMP| and |JMPB| (opcodes \Hex{F0} and \Hex{F1}), whose relative
address occupies three bytes, leaving only the opcode to keep.

@<Read the listing on standard input into the tetra table@>=
{
  static char buf[1<<16];
  octa addr;
  tetra data;
  map_init(&tets,1<<16);
  while (fgets(buf,sizeof buf,stdin)) {
    char *s=buf;
    while (isspace((unsigned char)*s)) s++;
    if (parse_record(s,&addr,&data)) {
      octa virt=addr&~(octa)3, old;
      if (map_get(&tets,virt,&old)) {
        tetra orig=(tetra)old, merged;
        if ((orig>>24)==0xF0||(orig>>24)==0xF1)
          merged=(orig&0xFF000000u)|(data&0x00FFFFFFu);
        else merged=(orig&0xFFFF0000u)|(data&0x0000FFFFu);
        map_put(&tets,virt,merged,NULL);
      }@+else map_put(&tets,virt,data,NULL);
    }
  }
  tet_count=tets.n;
}

@* From virtual tetras to physical octabytes. A kernel virtual address
maps to the 48-bit physical address that \.{mmmix} will actually
touch: the negative addresses \Hex{FFFFFFFF$xxxxxxxx$} alias their low
32~bits, other negative-segment addresses just lose the sign bit, and
anything else (user-space data baked into the image) passes through
unchanged. A result whose bits 48--63 are nonzero would land in
\.{mmmix}'s memory-mapped I/O space, so such records are skipped with
a warning on standard error rather than silently corrupted.

@d SIGN_BIT 0x8000000000000000ULL

@<Subroutines@>=
static int virt_to_phys(octa virt,octa *phys_out)
{
  octa phys;
  if ((virt>>32)==0xFFFFFFFFULL) phys=virt&0xFFFFFFFFULL;
  else if (virt&SIGN_BIT) phys=virt-SIGN_BIT;
  else phys=virt;
  if (((phys>>32)&0xFFFFFFFFULL)&0xFFFF0000ULL) return 0;
  *phys_out=phys;
  return 1;
}

@ Output wants octabytes, so consecutive tetras at |va| and |va+4| are
paired, high half first; a tetra with no partner is padded with a zero
low half. A tetra whose physical address is not octabyte-aligned can
only be the low half of a pair we already emitted (or an orphan the
loader would place identically), so it is skipped here. The walk is in
sorted address order, which also fixes which record wins if two
virtual regions alias the same physical octabyte.

@<Subroutines@>=
static int cmp_octa(const void *a,const void *b)
{
  octa x=*(const octa*)a, y=*(const octa*)b;
  return x<y? -1: x>y? 1: 0;
}

@ @<Pair tetras into octabytes at physical addresses@>=
{
  octa *keys=xmalloc(tets.n*sizeof(octa));
  size_t nkeys=0,i;
  for (i=0;i<tets.cap;i++)
    if (tets.e[i].used) keys[nkeys++]=tets.e[i].key;
  qsort(keys,nkeys,sizeof(octa),cmp_octa);
  map_init(&octs,1<<16);
  i=0;
  while (i<nkeys) {
    octa va=keys[i],phys,hi,lo=0;
    if (!virt_to_phys(va,&phys)) {
      fprintf(stderr,
        "%% WARNING: skipped virtual %016llx (physical out of mmmix range)\n",
        va);
@.WARNING: skipped...@>
      i++;@+ continue;
    }
    if (phys&7) {@+ i++;@+ continue;@+ }
    map_get(&tets,va,&hi);
    if (i+1<nkeys && keys[i+1]==va+4) {
      map_get(&tets,keys[i+1],&lo);
      i+=2;
    }@+else i++;
    map_put(&octs,phys,(hi<<32)|(lo&0xFFFFFFFFULL),NULL);
  }
  free(keys);
}

@ Direct-entry \.{mmmix} checks jump into the kernel after boot, so
zero-initialized kernel data must still exist as addressable memory
even though \MMIXAL\ omits untouched BSS-like regions from the object
file. Whenever the image touches the kernel data segment at all, the
whole 64K window is filled out with explicit zero octabytes.

@d KERNEL_DATA_PHYS_START 0x0000000090000000ULL
@d KERNEL_DATA_PHYS_END   0x0000000090010000ULL

@<Fill the kernel data segment with zero octabytes@>=
{
  size_t i;
  int have_kernel_data=0;
  octa phys;
  for (i=0;i<octs.cap;i++)
    if (octs.e[i].used && octs.e[i].key>=KERNEL_DATA_PHYS_START
         && octs.e[i].key<KERNEL_DATA_PHYS_END) {
      have_kernel_data=1;@+ break;
    }
  if (have_kernel_data)
    for (phys=KERNEL_DATA_PHYS_START;phys<KERNEL_DATA_PHYS_END;phys+=8)
      if (!map_get(&octs,phys,NULL)) map_put(&octs,phys,0,NULL);
}

@* Output. The octabytes stream out in address order. A fresh address
line (the upper sixteen bits of the 48-bit physical address as four
hex digits, then the lower thirty-two as eight) appears whenever the
address breaks the run of consecutive octabytes; within a run each
line is one octabyte after a single blank.

@<Output the hex image@>=
{
  octa *keys=xmalloc(octs.n*sizeof(octa));
  size_t nkeys=0,i,k;
  octa prev_phys=0;
  int have_prev=0;
  for (i=0;i<octs.cap;i++)
    if (octs.e[i].used) keys[nkeys++]=octs.e[i].key;
  qsort(keys,nkeys,sizeof(octa),cmp_octa);
  for (k=0;k<nkeys;k++) {
    octa phys=keys[k],o;
    map_get(&octs,phys,&o);
    if (!have_prev || phys!=prev_phys+8)
      printf("%04x%08x:\n",(unsigned)((phys>>32)&0xFFFF),
        (unsigned)(phys&0xFFFFFFFFULL));
    printf(" %08x%08x\n",(unsigned)((o>>32)&0xFFFFFFFFULL),
      (unsigned)(o&0xFFFFFFFFULL));
    prev_phys=phys;@+ have_prev=1;
  }
  free(keys);
}

@* Index.
