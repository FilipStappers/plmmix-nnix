@x
  @<Input the program@>;
  if (silent) return MMIX_silent();
  else {
    @<Run the simulation interactively@>;
    printf("Simulation ended at time %d.\n",ticks.l);
    print_stats();
    return 0;
  }
@y
  @<Input the program@>;
  if (tty_mode) {
    nnix_tty_mode_activate();
    inst_ptr.o=tty_entry;
    if (inst_ptr.o.h&0x80000000) g[rK].o.h&=-2;
    inst_ptr.p=NULL;
    return MMIX_silent();
  }
  if (silent) return MMIX_silent();
  else {
    @<Run the simulation interactively@>;
    printf("Simulation ended at time %d.\n",ticks.l);
    print_stats();
    return 0;
  }
@z

@x
  if (argv[n][1]=='s') silent=true;
  else argc=0; /* unknown option */
@y
  if (argv[n][1]=='s' && argv[n][2]=='\0') silent=true;
  else if (argv[n][1]=='t') {
    tty_mode=true;
    if (argv[n][2]!='\0') {
      tty_entry=read_hex(argv[n]+2);
      tty_entry_set=true;
    } else if (argv[n+1]!=NULL) {
      n++;
      tty_entry=read_hex(argv[n]);
      tty_entry_set=true;
    } else argc=0;
  }
  else argc=0; /* unknown option */
@z

@x
if (argc!=n+2) {
@y
if (silent && tty_mode) argc=0;
if (argc!=n+2 || (tty_mode && !tty_entry_set)) {
@z

@x
  fprintf(stderr,"Usage: %s [-s] configfile progfile\n",argv[0]);
@y
  fprintf(stderr,"Usage: %s [-s] [-t<entry>|-t entry] configfile progfile\n",argv[0]);
@z

@x
bool silent=false;
bool bad_address;
extern octa zero_octa;
extern octa neg_one;
octa seven_octa={0,7};
extern octa incr @,@,@[ARGS((octa y,int delta))@];
  /* unsigned $y+\delta$ ($\delta$ is signed) */
extern void mmix_io_init @,@,@[ARGS((void))@];
extern void MMIX_config @,@,@[ARGS((char*))@];
@y
bool silent=false;
bool tty_mode=false;
bool tty_entry_set=false;
bool bad_address;
extern octa zero_octa;
extern octa neg_one;
octa seven_octa={0,7};
extern octa incr @,@,@[ARGS((octa y,int delta))@];
  /* unsigned $y+\delta$ ($\delta$ is signed) */
extern void mmix_io_init @,@,@[ARGS((void))@];
extern void MMIX_config @,@,@[ARGS((char*))@];
extern void nnix_tty_mode_activate @,@,@[ARGS((void))@];
octa tty_entry;
@z
