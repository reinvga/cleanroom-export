#!/usr/bin/env python3
"""tests.py - emulator tests for the Trio64V2 VBIOS and the DOS tools (needs python3 and unicorn).

    python3 src/emu/tests.py --rom 764PM50.BIN [--build build] [-k name] [-v]   (--chip 764p, the default)
    make emu-test ROM=764PM50.BIN
    make emu-test ROM=775M50.BIN CHIP=775

The ROM image is not in the repository; pass the 64 KB image of the card. The tools run with /V;
their output (NAME.LOG) and debug files (NAME.DBG, VGALOG.BIN) are kept in src/emu/logs (--logs).
Run against a stock BIOS with --stock: the tests tagged patch run there too and describe it. The tools are taken from
--build (run make first). Each test prints PASS, FAIL (with the reason) or SKIP; the exit code is 1
when a test failed. The emulator models the VGA/S3 registers, the card's video memory (1, 2 or 4 MB)
behind the banked A0000 window, and a virtual clock that drives the PIT, the BIOS tick and the
retrace bit (see vgaemu.py). It has no linear frame buffer (INT 15h AH=87h) and no real bus speed,
so the LFB lines and the banked write throughput stay with the hardware runs.

Tests
  post             the ROM initialises and hooks INT 10h into C000
  vga_registers    every VGA mode in validate/vgaref.inc: the registers VGATEST establishes (MISC, FEAT,
                   CR00-18, vgamask) and the AH=1Bh state block equal the IBM reference
  vga_palettes     default DAC after each mode set: 256-colour table (13h), CGA (04h-06h, 0Dh, 0Eh),
                   EGA (all others)
  harness        the result checks of validate, validate_bench and vbeshow (validate_failures,
                   bench_ext_only, vbeshow_extra) on synthetic transcripts in the tools' output
                   format, no ROM run: the cases of #365 fail with the checks before 23 November
                   2026, the others pass
  validate       VALIDATE on every ROM and chip (a stock BIOS, a clean ROM, ours): the ROM checksum
                   line is there and no version line (the identification string is the ROM's own,
                   spec A ROM-8), every check from a public source passes: no FAIL line, with or
                   without a bit mask (also a FAIL alone after its detail lines), and exit code 0,
                   except the 4F02h clear test on a BIOS that clears with the graphics engine, which
                   the model does not run: only engine commands written during that test excuse it
                   (ge_sampler), and exit code 1 only when it is the one FAIL of the summary
  vbeshow           VBESHOW 101 runs; with /V the output is the same and VBESHOW.DBG is well formed; the
                   monitor note is in the /H and /? help of VBESHOW and VALIDATE, shown once
                   before the VBESHOW /I list, and VALIDATE and VBESHOW (a mode, /A) print it on
                   stderr with a key prompt, where Esc cancels (/S prints nothing); /R /S runs through
                   every mode of the 4F00h list (up to its 200 entries, also those 4F01h refuses or marks
                   unsupported), its results list has one line per listing of a mode, with a
                   parsed timing or the reason the mode was skipped, and none for a mode the list
                   does not have, and every measured line (Hz, kHz,
                   lines total) must match the model's frame() for that mode; /O writes its
                   overrides after the mode set (CR54=1F, SR18=40 in the register dump), '+' sets
                   bits and keeps the others (CR31+04 = CR31 without /O, bit 2 set), '-' clears them
                   (SR15-FF = 00h), and '+' on an AR register is refused (exit code 1)
  vgashow           VGASHOW lists the standard modes 00h-13h and runs them (/A, /R) with measured
                   refresh and line frequency; "VGASHOW 13" prints the result line (mode, resolution,
                   Hz, kHz, lines) and draws the same info centred on the screen (text modes on the
                   text screen, graphics modes as a black box with white 8x16 text); /V log
                   VGASHOW.DBG with D:TEST mode, D:INF info-box lines, D:REG and D:FRM records; all
                   PASS on the current ROMs (mono modes 07h/0Fh measured at 3B4h/3BAh)
  validate_vga     VALIDATE's VGA, Mode X and VGA BIOS function parts (built with nasm from the source
                   with the rest cut out): every test passes (registers, BIOS data, refresh, planar
                   memory, palettes, AH=01h-1Ch, AH=13h, CGA scroll, graphics XOR, AX=1120h-1124h, the
                   video save pointer table), only the known 8x14 font warnings (mode 10h, AX=1130h
                   BH=2, AX=1122h); with /V the output is the same and VALIDATE.DBG is well formed,
                   with the DDC wiring probe's records (CR55, CR5C, DAC index left as found)
  validate_prtsc   VALIDATE's AH=12h BL=20h line on a BIOS that implements the call (a fixture on its
                   INT 10h entry sets INT 05h into the video BIOS segment): PASS with /V, with /S and
                   with /S under a resident INT 10h hook in RAM, the same output (#381: with /V the
                   line compared INT 05h with VALIDATE's own hook; #417: with the INT 10h segment of
                   a resident program, as on the test machine)
  validate_dac_retry VALIDATE's DAC checks with one DAC access corrupted by the model (vgaemu dac_fault):
                   AX=101Bh entry 39h read wrong once WARN 02, its write lost once WARN 04 (right after
                   the call again), lost every time FAIL 0001 ("again same"); mode 13h entry 68h lost
                   once WARN 04; no other line reports a DAC entry, /V has the D:DAC records
  validate_vbe     VALIDATE's extra VBE function tests alone (4F00 capabilities vs 4F08, 4F04 per state mask,
                   invalid subfunctions and undefined functions refused, 4F0A table layout, 4F10 DPMS
                   states and SR0D sync control, 4F14 S3 OEM functions with the refresh rates measured):
                   each of the nine labels exactly once, and each result may be PASS or INFO on any ROM
  validate_bench  VALIDATE's bench observation section alone (#200 A2, B3, B4, D3, D6) with every switch on (/U, /N 1, /B):
                   the SR18 bit 6 palette load stress, the retention check, the 4F07 display start near
                   the end of memory and the planar 102h pages past 256 KB/plane all PASS, and cleanup
                   still finds the mode 03 baseline with CR31 bit 2 restored; that line may be WARN 01
                   when it lists S3 extension registers only (CR30 and up, SR9 and up) and the list
                   is not cut ('+more', also at column one after 24 entries), a standard register
                   leftover stays an error
  validate_override VALIDATE /O (#412) on the bench section and the VESA modes (cut with the rest left
                   out): /O CR54=A7 /O CR31+04 /O SR15-80 /V /S prints the override line, puts the
                   INT 10h vector back at the end, applies the overrides only after a successful
                   VESA mode set (4F02h, BX 100h or more) or an S3 mode set (AH=00h, AL above 13h),
                   once per outermost call (not inside a nested mode set), and leaves CR54 = A7h,
                   CR31 bit 2 set and SR15 bit 7 clear after them; on the Trio64V2 at least one
                   AH=00h S3 mode set among them
  validate_nochip  chipfind on PCI device 8811h (T64-ID-1, VP-ID-1), through VALIDATE's chip ID and MCLK
                   lines: CR2E 10h/11h with CR2F 00h give the Trio32/Trio64 and a judged MCLK; CR2F 55h
                   and CR2E 12h are not classified: chip n/a, the POST MCLK line INFO with the limit
                   n/a, the phase-2 MCLK test a SKIP and no result (no chip limit is judged); classified:
                   one phase-2 MCLK result and no SKIP. SKIP on a model that
                   is no 8811h chip (the Trio64V2, the Trio64UV+)
  validate_pass2   VALIDATE's pass 2 alone, each VGA and Mode X line exactly once, with 4F02h a no-op
                   (every line names the refused call and fails with bit 80h), with 4F01h a no-op
                   (every line says no VESA mode was offered, pass 2 makes no 4F02h call and no line
                   fails with bit 80h), with 0111h reported without windowed access (D6, its lines
                   fall back to 0101h) and with a refusal of the second mode set of the mode 13h DAC
                   check (that line fails with bit 80h)
  vgalog           VGALOG installs, writes the file header with the chip and ROM block (CR2D-CR30, CR36,
                   ROM size, SR10/SR11, the ROM version) and logs 32 bytes per call, returns the BIOS
                   results with the caller's interrupt flag; second install refused, /H, /U closes the
                   file and unhooks; /M and /T files carry the same block
  vgalog_mem       VGALOG /M keeps the calls in memory (the text/pixel calls AH=02h,03h,08h,09h,0Ah,0Ch,
                   0Dh,0Eh,13h skipped but counted, nested BIOS calls with their depth,
                   registers in and out, SR10/SR11 and CR58-5A/6D after), /D writes them in call order
                   plus a VGALOGC1 part with the nine counts at the end,
                   the S3 locks are put back, /U unhooks, /D afterwards is refused; /D commits the file
                   and resets the disk before it says it is written; a program's mode 07h and 03h
                   (M7.COM) loaded where /D runs next are logged
  vgalog_xl        VGALOG /M /XL installs with a 128 KB ring (4096 slots): the message says 4096 and
                   128 KB, /D then writes more than 1024 records (the default ring caps at 1024);
                   /XL without a memory mode is refused
  vgalog_trace     VGALOG /T: every OUT the BIOS makes in the mode sets AX=0003h and 4F02h 101h is in the
                   trace in order with its value, behind the marker of its call; other calls not traced,
                   INT 1 put back after each mode set, the trap flag clear on return
  vgalog_win       VGALOG /W: 4F01h's WinFuncPtr points to VGALOG, far calls through it set the bank the
                   BIOS's routine sets and return to the caller, the first 64 are records, all counted
                   with the BIOS's routine in the chip and ROM block; /U gives the BIOS's address back
  vgalog_post      VGALOG /P: after a program's 4F02h its own OUTs are traced in order (also after an
                   INT 21h), its mode 03h ends the trace, INT 1 put back; the trace stops by itself
                   after 12288 events and before 0F 01h (a protected mode switch)
  vgaregs          VGAREGS.COM and VGAREGSW.EXE (the Win32 one on a 32-bit CPU with the same register
                   model, vgaemu.run_pe32) write the same snapshot, keep indexes and locks, and
                   VGAREGSW /W logs register changes with their time (cursor registers ignored)
  s3alias          S3ALIAS.COM: AH=00h 49h and 4Bh give VBE 101h and 103h (4F03h), AL bit 7 keeps the
                   video memory (VBE bit 15), AX comes back as passed, mode 03h unchanged, a second
                   install refused, /H, /U puts the INT 10h vector back
  ddcread          DDCREAD.COM with the emulator's MMFF20 and DDC2 monitor model (vgaemu attach_ddc,
                   DdcMonitor) on the Trio64V+, V2 and UV+: every pass reads the monitor's 128 bytes
                   (sum 00, header ok); with no monitor NACK at A0h in every pass; on a board gating
                   the lines with CR5C bits 1-0 only passes 2 and 4; CR38/39/53/5C, the 3D4h index and
                   MMFF20 left as found. On the Trio32 and Trio64: nothing probed, exit 1
  vbe_ddc          (emulator only, Trio64V+/V2/UV+ models) 4F15h with the same model: with a monitor BL=00h
                   reports DDC2 and BL=01h returns the monitor's 128 bytes (A0h, then A1h); without one
                   no DDC level and no EDID; registers that are not outputs, MMFF20's lines, CR53 and
                   CR6F as found (part C VBE-100 to VBE-113, VBE-121 to VBE-127); SKIP on the Trio32
                   and Trio64 models and on a BIOS without VBE/DDC
  mono             (emulator only) monochrome addressing: mode 07h from colour and back (CRTC port, MISC,
                   equipment word bits 4-5, BDA), text output, cursor and scrolls at B000, 350 lines,
                   mode 0Fh pixels and characters, every DCC table pair through AX=1A01h/1A00h, a mixed
                   sequence of mono and colour mode sets
  display_switch   (emulator only) AH=12h BL=35h AL=02h: AL=12h and the state saved at ES:DX (IBM)
  775_writes        (emulator only, Trio64V2 model) the datasheet rules about writes (docs-s3/chip-rules.md):
                   CR26 = 00h after CR39 = A5h on every mode set, with CR23 = 00h at that moment although
                   CR23 was 5Ah before the mode set (V2-REG-5, p19), CR40 bit 0 and CR66 bit 0 changed
                   only with the screen off or in vertical retrace (V2-REG-6); modes 03h, 12h, 13h, 101h,
                   111h, 112h
  engine_init      (emulator only, Trio64V+/UV+/V2 models) a BIOS that uses the graphics engine writes
                   BEE8h index D and E before its first command (ENG-1); skipped when it uses none
  -t cga,vbe       run only the tests with one of these categories (TAGS: mda cga ega vga vbe s3 rom
                   patch 765 764 call tools card emu vram cleanroom clean vendor; --list shows them;
                   vram = depends on the memory size; cleanroom/clean = every expected value from a public
                   source or pure observation, no expectation or tolerated line from a vendor BIOS image,
                   so the test may cross to the clean side (a clean-room distribution runs
                   -t clean); vendor = the test carries vendor-derived material and stays on the dirty side)
  csel2            (emulator only) clock select 2 (MISC bits 3-2 = 10b) has no defined clock source:
                   frame() returns all None (VALIDATE's predict answers AX=0 "unknown" there) and the
                   retrace bit of 3DAh never asserts; with mode 03h's clock select it does
  v2_subsys        (emulator only, Trio64V2 model) V2-PCI-1: CR37 bit 2 powers up 1, so a PCI read of
                   2Ch before the BIOS clears it returns the ROM bytes C000:0040-0043, not CR81-CR84;
                   after POST (the BIOS copied C0040-C0043 to CR81-CR84 and cleared the bit) 2Ch is
                   CR81-CR84
  sr8_readback     (emulator only, Trio64 model) T64-REG-1/#237: SR8 bits 7-4 are reserved and do not
                   read back as written on the 86C764X (06h written reads 46h); bits 3-0, the lock
                   key, read back as written
  sr8_lock         (emulator only, every chip model) REG-4: a write to SR9+ while SR8 does not hold
                   the unlock key xxxx0110b is dropped, the Trio64V2 included (CLK-3; the V2 book
                   does not redefine SR8); bits 3-0 of SR8 are the key, bits 7-4 don't-care
  gp_stat          (emulator only, every chip model) #382: a read of 9AE8h (GP_STAT) gives the state of an
                   idle engine with an empty FIFO (Trio32/Trio64 and Aurora64V+ data books): word 0400h
                   (bit 10 AE = 1, bit 9 HDW BSY = 0, FIFO status 0), byte 00h at 9AE8h and 04h at
                   9AE9h, with CR40 bit 0 clear or set, before and after a command is written to 9AE8h;
                   an IN executed by the CPU sees the same word
  --chip 775|765|767|764|764x|764p|732   the chip of the model by its S3 part number (default 764p, the Trio64 86C764-P)
  --vram 1|2|4     the video memory size in MB (CR36 and Machine.vram: 2 the card, 4 the chip maximum,
                   1 the smallest). The BIOS finds the size at POST; the model answers with the size given
                   here and keeps that many megabytes behind the banked A0000 window (no LFB)
  -j N             run N tests at a time in separate processes (make emu-test uses every CPU); each
                   process runs POST once and starts every machine from a snapshot of it (POST_CACHE)
  --tests a,b      run these tests in this order; -x stops at the first failure
  --noop SPEC      mutation test: INT 10h calls matching SPEC return unchanged
  --profile FILE   per test: the INT 10h calls and the ROM bytes it executes or reads
  --call-limit N   instructions an INT 10h call of a test may take (default 50 million)
  --coverage FILE  records the ROM bytes all tests execute and read, for src/emu/codemap.py (test coverage)
  dos_exe          the emulated DOS runs an MZ program built with nasm: relocation, memory blocks
                   (62h/4Ah/48h), and an INT 21h hook that turns the program's own AH=4Ch into AH=31h
  vgatest          VGATEST.EXE from standards/VGATEST2.ZIP (allowlisted public material, #200 F1, tracked
                   in the repository since 14 November 2026; older checkouts SKIP) runs with its IBM
                   reference tables (.COL/.MON)
                   on the disk and a colour display attached: all 18 tests with -f, error file OUT.TXT.
                   The error lines must stay inside the two known
                   groups, test 12's mode 10h lines on a ROM without the 8x14 font and test 13's model
                   lines (3C2h read bits, ISR1/retrace timing; the model delivers no INT 8); the exit
                   code is the number of tests with errors. No-op controls for AH=00h/06h/09h must fail
                   tests 1/5/6, so the suite drives the mode set, the scroll and the char write/read-back
                   that bios-rules B00-5, B06-8 and B09-6 cite
"""
import argparse, os, re, shutil, struct, subprocess, sys, tempfile, time, zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from vgaemu import Machine, DdcMonitor, REGNAMES, CHIPS, CHIP_CODES, CHIP_CR2F, GP_STAT_IDLE, chip_ids, budget_msg  # noqa: E402
from unicorn import UC_HOOK_CODE, UC_HOOK_INSN, UC_HOOK_MEM_READ, UC_HOOK_MEM_WRITE  # noqa: E402
from unicorn.x86_const import (UC_X86_REG_EAX, UC_X86_REG_EBX, UC_X86_REG_ECX, UC_X86_REG_EDX, UC_X86_REG_ESI, UC_X86_REG_EDI,  # noqa: E402
                               UC_X86_REG_AX, UC_X86_REG_CX, UC_X86_REG_EBP, UC_X86_REG_IP, UC_X86_REG_SI, UC_X86_REG_DI, UC_X86_REG_BP,
                               UC_X86_REG_DS, UC_X86_REG_ES, UC_X86_REG_EFLAGS,
                               UC_X86_REG_BX, UC_X86_REG_DX, UC_X86_REG_CS, UC_X86_REG_SS, UC_X86_REG_SP,
                               UC_X86_INS_IN, UC_X86_INS_OUT)

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))   # this file is src/emu/tests.py
TOOLS = os.path.join(REPO, 'src', 'tools')
ROMS = os.path.join(REPO, 'src', 'roms')
# the font tables of our ROMs are dirty-side and imported only by the dirty-*.py
# fragments; the clean runner does not need them.
# SRC is the repository root (legacy name used throughout this file for path joins)
SRC = REPO


NASM = os.environ.get('NASM', 'nasm')   # the assembler for the tests that build code (--nasm, make NASM=...)


class Skip(Exception):
    pass


def check(cond, msg):
    if not cond:
        raise AssertionError(msg)


# ---------------------------------------------------------------- reference data from vgaref.inc
def read_vgaref():
    t = open(os.path.join(TOOLS, 'validate', 'vgaref.inc')).read()
    lines = [l.strip() for l in t.split('\n')]
    ents = []
    i = 0
    while i < len(lines):
        l = lines[i]
        if l.startswith('db') and 'mode, memtype' in l:
            f = l.split(';')[0].split()[1].split(',')
            mode, memtype = int(f[0], 16), int(f[1], 0)
            regs = [int(x, 16) for x in lines[i + 2].split(';')[0][3:].split(',')]
            ds = [int(x, 16) for x in lines[i + 3].split(';')[0][3:].split(',')]
            ents.append((mode, memtype, regs, ds))
            i += 4
        else:
            i += 1
    k = t.index('dac_col:')
    dac = []
    for l in t[k:].split('\n')[1:]:
        l = l.strip()
        if not l.startswith('db'):
            break
        dac += [int(x, 16) for x in l[2:].split(',')]
    k = t.index('dac_mon:')
    mon = []
    for l in t[k:].split('\n')[1:]:
        l = l.strip()
        if not l.startswith('db'):
            break
        mon += [int(x, 16) for x in l[2:].split(',')]
    return ents, bytes(dac), bytes(mon)


def ega(i):
    c = lambda hi, lo: (0x2A if i & hi else 0) + (0x15 if i & lo else 0)
    return (c(4, 0x20), c(2, 0x10), c(1, 8))


def cga(i):
    n = 0x15 if i & 0x10 else 0
    r, g, b = (0x2A if i & 4 else 0) + n, (0x2A if i & 2 else 0) + n, (0x2A if i & 1 else 0) + n
    if (i & 0x17) == 6:
        g = 0x15
    return (r, g, b)


# ---------------------------------------------------------------- helpers
# One POST snapshot per process, keyed by (chip, memory size, ROM): Ctx.machine starts every Machine
# from it instead of running the ROM initialisation again (Machine.post_snapshot/load_post_snapshot).
# Off when coverage, a profile, a call list or a noop mutation is recorded (POST_CACHE_OFF): those
# must see POST run in the machine under test. With -j, main() primes the cache before the worker
# processes are forked, so they inherit it.
POST_CACHE = {}
POST_CACHE_OFF = False


class Ctx:
    def __init__(self, rom, build, verbose, logs):
        self.rom = open(rom, 'rb').read()
        self.build = build
        self.verbose = verbose
        self.logs = logs
        # which ROM of the dirty side's this is, if any: the clean tests do not ask; identify_rom (a
        # dirty-*.py hook, a no-op here) sets these for the dirty tests (leak review of 21 November 2026)
        self.ours = self.vours = self.tours = False
        identify_rom(self)
        os.makedirs(logs, exist_ok=True)

    def save(self, name, res):
        """Keep a tool run in the log folder: NAME.LOG (stdout and stderr) and every file it created."""
        with open(os.path.join(self.logs, name + '.LOG'), 'wb') as f:
            f.write(bytes(res.stdout))
            if res.stderr:
                f.write(b'\r\n--- stderr ---\r\n' + bytes(res.stderr))
        for fn, data in res.files.items():
            with open(os.path.join(self.logs, name + '-' + fn if not fn.startswith(name) else fn), 'wb') as f:
                f.write(bytes(data))

    def machine(self, keys=None):
        if POST_CACHE_OFF:
            m = Machine(self.rom, keys)
            m.post()
            return m
        key = (Machine.chip, Machine.vram, self.rom)
        snap = POST_CACHE.get(key)
        if snap is None:
            m = Machine(self.rom, keys)
            m.post()
            POST_CACHE[key] = snap = m.post_snapshot()
            return m
        m = Machine(self.rom, keys)
        m.load_post_snapshot(snap)
        return m

    def tool(self, name):
        p = os.path.join(self.build, name)
        if not os.path.exists(p):
            raise Skip('%s not built (run make)' % p)
        return open(p, 'rb').read()


def has_verbose():
    return os.path.exists(os.path.join(TOOLS, 'common', 'vdebug.inc'))


def check_dbg(dbg, name):
    """A /V debug file: first line D:ENV NASM=<version>, every line a D: record, INT 10h records balanced, ends with D:END lost=0."""
    check(dbg is not None, '%s was not created' % name)
    lines = dbg.decode('latin1').split('\r\n')
    if lines and lines[-1] == '':
        lines.pop()
    check(lines, '%s is empty' % name)
    check(lines[0].startswith('D:ENV NASM=') and
          re.fullmatch(r'[0-9]+(\.[0-9]+)+', lines[0][len('D:ENV NASM='):]),
          '%s: first line %r, expected D:ENV NASM=<version>' % (name, lines[0]))
    bad = [l for l in lines if not l.startswith('D:')]
    check(not bad, '%s: line without D: tag: %r' % (name, bad[:1]))
    n_in = sum(1 for l in lines if l.startswith('D:I10>'))
    n_out = sum(1 for l in lines if l.startswith('D:I10<'))
    check(n_in == n_out, '%s: %d INT 10h calls but %d returns' % (name, n_in, n_out))
    check(lines[-1] == 'D:END lost=0', '%s: last line %r, expected D:END lost=0' % (name, lines[-1]))
    for l in lines:
        if l.startswith('D:I10<') and 'T=' in l:
            t = int(l.split('T=')[1])
            check(t < 50_000_000, '%s: implausible call duration %r' % (name, l))
    return lines


# ---------------------------------------------------------------- tests
def rom_header_errors(rom):
    """What is wrong with the option ROM header, read without running a byte of the ROM (PCI Local Bus
    Specification 2.3, 6.3.1): 55AAh, the size in 512-byte units, a byte sum of 0 over that size, and a
    PCI data structure ('PCIR', S3's vendor ID 5333h, an image length equal to the size byte, code type 0,
    x86). The class code is not checked: some BIOSes store it as 03h 00h 00h, base class first, against
    the specification's order."""
    errs = []
    if rom[:2] != b'\x55\xAA':
        return ['no 55AAh signature']
    size = rom[2] * 512
    if size == 0 or size > len(rom):
        return ['size byte %02Xh: %d bytes, the image has %d' % (rom[2], size, len(rom))]
    if sum(rom[:size]) & 0xFF:
        errs.append('byte sum over %d bytes is %02Xh, not 00h' % (size, sum(rom[:size]) & 0xFF))
    pcir = struct.unpack_from('<H', rom, 0x18)[0]
    if pcir + 24 > size or rom[pcir:pcir + 4] != b'PCIR':
        return errs + ['no PCIR structure at %04Xh' % pcir]
    vendor, _dev = struct.unpack_from('<HH', rom, pcir + 4)
    if vendor != 0x5333:
        errs.append('PCIR vendor %04Xh, not 5333h' % vendor)
    if struct.unpack_from('<H', rom, pcir + 0x10)[0] * 512 != size:
        errs.append('PCIR image length %d bytes, the size byte says %d'
                    % (struct.unpack_from('<H', rom, pcir + 0x10)[0] * 512, size))
    if rom[pcir + 0x14] != 0:
        errs.append('PCIR code type %02Xh, not 00h (x86)' % rom[pcir + 0x14])
    return errs


def hang_rom():
    """A 32 KB option ROM that hooks INT 10h, as a real one does early in POST, and then loops forever:
    POST must not count as passed for it."""
    code = (b'\xFA'                                     # cli
            b'\x31\xC0\x8E\xD8'                         # xor ax,ax ; mov ds,ax
            b'\xC7\x06\x40\x00\x00\x01'                 # mov word [40h],0100h
            b'\xC7\x06\x42\x00\x00\xC0'                 # mov word [42h],C000h
            b'\xEB\xFE')                                 # jmp $
    rom = bytearray(0x8000)
    rom[0:3] = b'\x55\xAA\x40'
    rom[3:5] = b'\xEB\x1B'                                 # jmp 0020h
    rom[0x20:0x20 + len(code)] = code
    rom[0x100] = 0xCF                                       # the hooked INT 10h: iret
    rom[-1] = -sum(rom) & 0xFF
    return bytes(rom) + bytes(0x8000)


def t_post(c):
    """The ROM header is valid without running it, POST returns to its caller and leaves INT 10h at
    C000h; and a ROM that hooks INT 10h and then hangs fails POST here."""
    errs = rom_header_errors(c.rom)
    check(not errs, 'ROM header: ' + '; '.join(errs))
    m = Machine(c.rom)
    seg, off = m.post()
    check(seg == 0xC000, 'INT 10h vector %04X:%04X, expected C000:xxxx' % (seg, off))
    try:
        Machine(hang_rom()).post(limit=200_000)
    except RuntimeError as e:
        check('did not return' in str(e) and 'C000:0031' in str(e), 'hanging ROM: unexpected error %s' % e)
    else:
        raise AssertionError('a ROM that hooks INT 10h and then loops passed POST')


def read_vgamask():
    """vgaref.inc's vgamask: 1 where vgaref holds a value VGATEST establishes (MISC, FEAT, CR00-18)."""
    t = open(os.path.join(TOOLS, 'validate', 'vgaref.inc')).read()
    k = t.index('vgamask:')
    return [int(x) for x in t[k:].split('\n')[1].split(';')[0].strip()[3:].split(',')]


def t_vga_registers(c):
    """Every mode of vgaref.inc: the registers VGATEST establishes (vgamask: MISC, FEAT, CR00-18) and
    the AH=1Bh state block equal the IBM reference after the mode set."""
    ents, _, _ = read_vgaref()
    mask = read_vgamask()
    m = c.machine()
    errs = []
    for mode, memtype, regs, ds in ents:
        tag = '%02Xh%s' % (mode, ' 350' if memtype & 0x80 else '')
        if memtype & 0x80:
            m.int10(0x1201, bx=0x30)
        m.int10(mode)
        snap = m.snapshot()
        for j, (a, e) in enumerate(zip(snap, regs)):
            if not mask[j]:
                continue
            if a != e:
                errs.append('%s %s=%02X(%02X)' % (tag, REGNAMES[j], a, e))
        sb = m.state_block()[4:51]
        for j, (a, e) in enumerate(zip(sb, ds)):
            off = j + 4
            if off in (0x26, 0x2D):                          # model artefacts (equipment, flags)
                continue
            if mode in (0x10, 0x0F) and off in (0x22, 0x23):  # known: 8x14 font missing in the ROM
                continue
            if a != e:
                errs.append('%s DS+%02X=%02X(%02X)' % (tag, off, a, e))
        if memtype & 0x80:
            m.int10(0x1202, bx=0x30)
    check(not errs, '%d differences: %s' % (len(errs), ' '.join(errs[:12])))
    return '%d modes' % len(ents)


def t_vga_palettes(c):
    ents, dac_col, dac_mon = read_vgaref()
    m = c.machine()
    errs = []
    for mode, memtype, regs, ds in ents:
        if memtype & 0x80:
            m.int10(0x1201, bx=0x30)
        m.int10(mode)
        d = m.dac_bytes()
        if mode == 0x13:
            if d[:744] != dac_col[:744]:
                errs.append('13h not the IBM 256-colour table')
        elif mode in (0x07, 0x0F):
            # VGATEST's DAC.MON is the IBM mono palette; a mono display takes the green output
            # (data book), so the palette a BIOS loads in a mono mode is a grayscale ramp
            # (R=G=B per entry). The specific ramp values of any one BIOS are vendor-specific
            # and are not asserted here.
            gray = all(d[3 * i] == d[3 * i + 1] == d[3 * i + 2] for i in range(64))
            if d[:192] != dac_mon[:192] and not gray:
                errs.append('%02Xh not the mono palette (VGATEST DAC.MON or a grayscale ramp)' % mode)
        else:
            f = cga if mode in (4, 5, 6, 0x0D, 0x0E) else ega
            for i in range(64):
                if tuple(d[3 * i:3 * i + 3]) != f(i):
                    errs.append('%02Xh%s entry %02X %s' % (mode, ' 350' if memtype & 0x80 else '', i,
                                                         d[3 * i:3 * i + 3].hex()))
                    break
        if memtype & 0x80:
            m.int10(0x1202, bx=0x30)
    check(not errs, '; '.join(errs))


def mode_cat(mode):
    """The category of a BIOS mode: the IBM adapter that introduced it, VBE for VESA modes."""
    if mode >= 0x100:
        return 'VBE'
    mode &= 0x7F
    return 'MDA' if mode in (7, 0x0F) else 'CGA' if mode <= 6 else 'EGA' if 0x0D <= mode <= 0x10 else 'VGA'


# the category column of the tools' result lines (toolbox.inc): ROM (the image), MDA CGA EGA VGA
# (the IBM BIOS standards), VBE (VESA), S3 (the chip)
CATS = ('ROM', 'MDA', 'CGA', 'EGA', 'VGA', 'VBE', 'S3')
RESULT_RE = r'  (PASS|FAIL [0-9A-F]+|FAIL|WARN [0-9A-F]+|INFO)$'


def tagged(text, tool):
    """The result lines of S3ROM/VALIDATE as (category, line without the category column); every
    result line must start with a category in a 5-column field, and the summary by category at the
    end must count the same lines."""
    lines = text.split('\r\n')
    out = []
    last = None                                     # the test line a continuation line belongs to
    for l in lines:
        m = re.match(r'^(%s) +(?=\S)' % '|'.join(CATS), l)
        if m and m.end() == 5:
            last = m.group(1)
        if re.search(RESULT_RE, l.rstrip()):
            if l.startswith('      ') and last:     # the result after detail lines (VALIDATE initial state)
                out.append((last, l.strip()))
                continue
            check(m and m.end() == 5, '%s: result line without a category column: %r' % (tool, l))
            out.append((m.group(1), l[5:].rstrip()))
    sums = {}
    for l in lines:
        m = re.match(r'^(%s) +PASS (\d+)  FAIL (\d+)(?:  WARN (\d+))?  INFO (\d+)$' % '|'.join(CATS), l)
        if m:
            sums[m.group(1)] = (int(m.group(2)), int(m.group(3)), int(m.group(4) or 0), int(m.group(5)))
    if sums:
        got = {}
        for cat, l in out:
            k = 0 if l.endswith('PASS') else 1 if re.search(r'FAIL( [0-9A-F]+)?$', l) else 2 if 'WARN' in l[-8:] else 3
            got.setdefault(cat, [0, 0, 0, 0])[k] += 1
        check({k: tuple(v) for k, v in got.items()} == sums, '%s: summary by category %s, the lines give %s'
              % (tool, sums, got))
    return out


def skips_counted(text, tool):
    """The SKIP lines (tests and steps the chip, its ROM or the memory leave out) and the 'Skipped: N' of
    the summary agree; returns the SKIP lines."""
    lines = [l for l in text.split('\r\n') if '  SKIP: ' in l]
    m = re.search(r'Skipped: (\d+)', text)
    check(m and int(m.group(1)) == len(lines), '%s: summary %s, %d SKIP lines' % (tool, m and m.group(0), len(lines)))
    return lines


VALIDATE_CLEAR = '4F02 clear / D15 keep memory'


def validate_failures(out, tl, ge_in_clear):
    """The FAIL lines of a VALIDATE run: out its stdout, tl = tagged(out), ge_in_clear the graphics
    engine commands written while the 4F02h clear test ran (ge_sampler). Every FAIL, with or without
    a bit mask, is an error, also a result line alone after its detail lines ('FAIL 0002', whose
    category tagged takes from the line before). One is a model limit, not the BIOS: a BIOS that
    clears video memory with the graphics engine, which the model counts but does not run
    (vgaemu.py, ge_cmds), fails the clear test with bit 2; only commands written during that test
    excuse it, not those of an earlier one. Returns (the other FAIL lines, the excused lines, the
    FAIL count of the summary by category)."""
    ge = re.escape(VALIDATE_CLEAR) + r' .*FAIL 0002$'
    fails = [l.strip() for _, l in tl if re.search(r'(^|  )FAIL( [0-9A-F]+)?$', l.strip())]
    limit = [l for l in fails if ge_in_clear and re.match(ge, l)]
    nfail = sum(int(x) for x in re.findall(r'^(?:%s) +PASS \d+  FAIL (\d+)' % '|'.join(CATS), out, re.M))
    return [l for l in fails if l not in limit], limit, nfail


def bench_ext_only(text):
    """True when VALIDATE's 'Mode 03 after all tests vs baseline' line is WARN 01 and its detail
    lists only S3 extension registers (the extended CRTC registers CR30 and up, the extended
    sequencer registers SR9 and up, REG-4) and is not cut. VALIDATE shows at most 24 differences,
    six per indented line, then '+more' (at column one when the 24 fill four whole lines): the
    hidden ones may be standard registers, so a cut list is not extensions only."""
    raw = text.split('\r\n')
    ext = False
    for i, l in enumerate(raw):
        if 'Mode 03 after all tests vs baseline' in l and l.rstrip().endswith('WARN 01'):
            detail = []                 # the indented detail lines that follow the result line
            for d in raw[i + 1:]:
                if not d.startswith('      '):
                    if d.startswith('+more'):
                        detail.append(d)
                    break
                detail.append(d)
            regs = re.findall(r'(\w+)=[0-9A-F]+\([0-9A-F]+\)', ' '.join(detail))
            ext = (bool(regs) and all(re.fullmatch(r'CR[3-9A-F][0-9A-F]|SR(0?9|0?[A-F]|[1-9A-F][0-9A-F])', g)
                                      for g in regs)
                   and '+more' not in ' '.join(detail))
    return ext


def vbeshow_extra(res, want):
    """The modes with a timing or skip line in VBESHOW's /R results (res, its lines) that the 4F00h
    list (want) does not have: an extra line, a skip line included, is no line the list asked for."""
    return sorted({mm.group(1) for l in res
                   for mm in [re.match(r'Mode ([0-9A-F]{4})(  \S+, [\d.]+ Hz|: \S.*, skipped$)', l)]
                   if mm and int(mm.group(1), 16) not in want})


def t_harness(c):
    """The result checks of validate, validate_bench and vbeshow on synthetic transcripts in the
    tools' output format (no ROM run). The cases for the gaps of #365 (a FAIL alone after its detail
    lines, a clear test excused without engine commands in it, a bench list cut at column one, an
    extra VBESHOW line) pass the checks before 23 November 2026 and fail these; the others make sure
    a correct transcript still passes."""
    def clr(tail):
        return 'VBE  ' + VALIDATE_CLEAR + '          4F03=0101   ' + tail
    summ = lambda p, f: 'VBE  PASS %d  FAIL %d  INFO 0\r\n' % (p, f)
    # a numbered FAIL alone after detail lines is a failure
    out = '\r\n'.join(['VBE  4F01 mode info 0101 ........ ', '      CR31=8D(8C)', '      FAIL 0002',
                        clr('PASS'), summ(1, 1)])
    f, lim, n = validate_failures(out, tagged(out, 'synthetic'), 0)
    check(f == ['FAIL 0002'] and not lim and n == 1, 'status-only FAIL line not found: %s %s %d' % (f, lim, n))
    # the clear test is excused only by engine commands during that test
    out = '\r\n'.join([clr('FAIL 0002'), summ(0, 1)])
    f, lim, n = validate_failures(out, tagged(out, 'synthetic'), 0)
    check(f and not lim, 'clear FAIL excused without engine commands in the test')
    f, lim, n = validate_failures(out, tagged(out, 'synthetic'), 3)
    check(not f and len(lim) == 1 and n == 1, 'clear FAIL with engine commands not the model limit')
    # an excused clear test and a second FAIL: the second stays a failure
    out = '\r\n'.join([clr('FAIL 0002'), 'VBE  4F05 bank set/get + WinFuncPtr        FAIL 0001', summ(0, 2)])
    f, lim, n = validate_failures(out, tagged(out, 'synthetic'), 3)
    check(len(f) == 1 and len(lim) == 1 and n == 2, 'a second FAIL beside the model limit not found')
    # bench: 24 extension registers then '+more' at column one is a cut list
    head = 'S3   Mode 03 after all tests vs baseline ........ WARN 01'
    row = '      ' + ' '.join('CR%02X=00(01)' % (0x40 + k) for k in range(6)) + ' '
    full = '\r\n'.join([head] + [row] * 4 + ['+more', 'S3   Cleanup: VRAM zeroed ........ PASS', ''])
    check(not bench_ext_only(full), 'bench: a list cut at column one taken as extensions only')
    short = '\r\n'.join([head, row, 'S3   Cleanup: VRAM zeroed ........ PASS', ''])
    check(bench_ext_only(short), 'bench: six extension registers not taken as extensions only')
    std = '\r\n'.join([head, '      CR40=00(01) GR05=00(10) ', 'S3   Cleanup: VRAM zeroed ........ PASS', ''])
    check(not bench_ext_only(std), 'bench: a standard register taken as an extension')
    # VBESHOW: a skip line for a mode the 4F00h list does not have
    res = ['Mode 0101  640x480x8, 60.0 Hz   31.5 kHz  525 lines total',
           'Mode 0103: 800x600x8, skipped', 'Mode 0105: 1024x768x8, skipped']
    check(vbeshow_extra(res, [0x101, 0x103]) == ['0105'], 'VBESHOW: an extra skip line not found')
    check(vbeshow_extra(res[:2], [0x101, 0x103]) == [], 'VBESHOW: a listed mode taken as extra')
    return 'synthetic transcripts: VALIDATE 4, bench 3, VBESHOW 2'


def t_validate(c):
    """VALIDATE, the merged clean tool (from the split of S3TEST/S3COMPAT), on every ROM and chip (a
    stock BIOS, a clean ROM, ours): the ROM checksum line is there, every check from a public source
    passes; the ROM-of-ours tests of S3ROM do not run here. VALIDATE reads no version text (spec A
    ROM-8: the identification string is the ROM's own choice). The INT 1Fh vector is the same
    before and after the run (#420: the AX=1120h test once left it pointing into VALIDATE)."""
    com = c.tool('VALIDATE.COM')
    m = c.machine()
    clear = VALIDATE_CLEAR
    ge_at = ge_sampler(m)
    i1f = bytes(m.mu.mem_read(0x7C, 4))
    r = m.run_com(com, '/S', max_insn=6_000_000_000)
    c.save('VALIDATE', r)
    check(r.exit and r.exit[0] == 'exit', 'VALIDATE did not end: %s' % (r.exit,))
    # the machine as found (AGENTS "Test tools"): the AX=1120h test sets INT 1Fh to a font inside
    # VALIDATE and a mode set does not reset it, so the test puts it back (#420)
    after1f = bytes(m.mu.mem_read(0x7C, 4))
    check(after1f == i1f, 'VALIDATE left INT 1Fh at %04X:%04X, found %04X:%04X (#420)'
          % (struct.unpack('<HH', after1f)[::-1] + struct.unpack('<HH', i1f)[::-1]))
    out = r.stdout.decode('latin1')
    check('Passed:' in out, 'no summary line')
    tl = tagged(out, 'VALIDATE')
    # every FAIL, with or without a bit mask, is an error, and so is exit code 1 (the filter
    # below once matched only a bare 'FAIL', so 'FAIL 0080' and the other masked FAILs passed)
    # a model limit: see validate_failures
    fails, limit, nfail = validate_failures(out, tl, ge_at(clear))
    check(not fails, '%d checks FAIL:\n    ' % len(fails) + '\n    '.join(fails))
    # exit code 1 only for that one line: the summary then counts exactly one FAIL
    check(r.exit == ('exit', 0) or (len(limit) == 1 and nfail == 1 and r.exit == ('exit', 1)),
          'VALIDATE ended with %s, not exit code 0 (%d FAIL in the summary, %d a model limit)'
          % (r.exit, nfail, len(limit)))
    skips = skips_counted(out, 'VALIDATE')
    cks = [l for cat, l in tl if cat == 'ROM' and 'checksum' in l.lower()]
    check(len(cks) == 1, 'VALIDATE: no ROM checksum line: %s' % cks)
    check(not any('ROM version' in l for _, l in tl), 'VALIDATE: a ROM version line (the sign-on scan stays with S3ROM)')
    check(not any('ROM signature' in l for _, l in tl), 'VALIDATE: the ROM-of-ours signature ran (that is S3ROM)')
    results = [l for cat, l in tl if l.endswith(('PASS', 'FAIL'))]
    check(len(results) >= 8, 'only %d result lines' % len(results))
    bad = [l.strip() for l in results if l.rstrip().endswith('FAIL')]
    check(not bad, '%d checks not PASS:\n    ' % len(bad) + '\n    '.join(bad))
    # pass 2 sets only a VESA mode that 4F01h offers and names it: on a BIOS without a linear
    # frame buffer or the S3 mode numbers (such as a VBE 1.2 BIOS) the line names the mode it fell back to
    p2 = out.split('--- Pass 2:', 1)
    check(len(p2) == 2, 'VALIDATE: no pass 2 section')
    want = vesa_supported(c.machine())
    after = re.findall(r' after ([0-9A-F]{4})\b', p2[1]) if len(p2) == 2 else []
    check(len(after) >= 20, 'VALIDATE pass 2: only %d lines name the VESA mode set before' % len(after))
    unset = sorted({a for a in after if int(a, 16) & 0x1FF not in want})
    check(not unset, 'VALIDATE pass 2: modes 4F01h does not offer: %s' % unset)
    return '%d results, %d SKIP%s, %d engine commands in the clear test of %d' % (len(results), len(skips), ', 1 model limit' if limit else '', ge_at(clear), m.ge_cmds)



def t_vbeshow(c):
    com = c.tool('VBESHOW.COM')
    v = ' /V' if has_verbose() else ''
    r1 = c.machine().run_com(com, '101' + v)
    c.save('VBESHOW', r1)
    check(r1.exit and r1.exit[0] == 'exit' and r1.exit[1] == 0, 'VBESHOW 101 ended with %s' % (r1.exit,))
    check(b'75 kHz' in bytes(r1.stderr or b'') and b'Press any key to continue' in bytes(r1.stderr or b''),
          'VBESHOW 101: no monitor warning with a key prompt on stderr')
    rh = c.machine().run_com(com, '/H')
    check(b'VBESHOW' in rh.stdout and b'/L' in rh.stdout, '/H shows no parameter list')
    # the monitor note: in the /H help of VBESHOW and VALIDATE, and once before the /I list (S3ROM's,
    # a dirty-side tool, in vendor_checks)
    for tool, k in (('VBESHOW.COM', 75), ('VALIDATE.COM', 91)):
        for sw in ('/H', '/?'):
            r = rh if (tool, sw) == ('VBESHOW.COM', '/H') else c.machine().run_com(c.tool(tool), sw)
            out = r.stdout.replace(b'\r\n', b' ')
            check(r.exit == ('exit', 0) and b'%d kHz' % k in out and b'CRT can be damaged' in out,
                  '%s %s: no monitor note in the help' % (tool, sw))
    for tool, k, arg in (('VALIDATE.COM', 91, ''), ('VBESHOW.COM', 75, '101')):
        r = c.machine(keys=[0x011B]).run_com(c.tool(tool), arg)
        err = bytes(r.stderr or b'').replace(b'\r\n', b' ')
        check(r.exit == ('exit', 0) and b'%d kHz' % k in err and b'Press any key to continue' in err
              and b'PASS' not in bytes(r.stdout), '%s: the monitor warning, then Esc does not cancel' % tool)
    rr = c.machine(keys=[]).run_com(com, '/R /S', max_insn=6_000_000_000)   # robot: no keys at all
    out = rr.stdout.decode('latin1')
    # every entry of the 4F00h list, as far as VBESHOW walks it (200 entries), also the modes 4F01h
    # refuses or marks unsupported: VBESHOW writes a line for each (the set was once the first
    # 120 entries that 4F01h marks supported)
    want = vesa_listed(c.machine(), 200)
    miss = [v for v in want if 'Mode %04X' % v not in out]
    check(rr.exit == ('exit', 0) and 'stopped' not in out and '/R results:' in out and want and not miss,
          'VBESHOW /R /S did not run through the modes without keys: %s, missing %s' % (rr.exit, miss))
    # the results list: every listed mode has one line per listing, with a parsed timing or a stated reason
    res = out.split('/R results:', 1)[1].split('\r\n')
    nores = []
    for v in sorted(set(want)):
        hit = [l for l in res if re.match(r'Mode %04X  \S+, [\d.]+ Hz\s+[\d.]+ kHz\s+\d+ lines total' % v, l)
               or re.match(r'Mode %04X: \S.*, skipped$' % v, l)]
        if len(hit) != want.count(v):
            nores.append('%04X x%d' % (v, len(hit)))
    check(not nores, 'VBESHOW /R results: modes without exactly one timing or reason line: %s' % nores)
    # and no timing or reason line for a mode the 4F00h list does not have: an extra line, a skip
    # line included, is no line the list asked for
    extra = vbeshow_extra(res, want)
    check(not extra, 'VBESHOW /R results: lines for modes the 4F00h list does not have: %s' % extra)
    # every measured line of the /R run must match the model's frame() (the same rules as VALIDATE's
    # predict) for the mode set again here: the tool measures what the hardware does, on any ROM -
    # the rates against VESA DMT are VALIDATE's and S3ROM's checks. Hz and kHz within 1, a project
    # test choice (the tool
    # prints one decimal), the line total exactly
    mb = c.machine()
    bad = []
    for l in out.split('\r\n'):
        mm = re.match(r'Mode ([0-9A-F]{4})  \S+, ([\d.]+) Hz\s+([\d.]+) kHz\s+(\d+) lines total', l)
        if not mm:
            continue                        # a skipped mode: its line carries the reason, no measurement
        v, hz, khz, lines = int(mm.group(1), 16), float(mm.group(2)), float(mm.group(3)), int(mm.group(4))
        r = mb.int10(0x4F02, bx=v)
        f = mb.frame()
        if r['ax'] != 0x004F or f[0] is None:
            continue                        # not set here (memory) or no clock source: nothing to compare
        if abs(hz - f[0]) > 1 or abs(khz - f[0] * f[3] / 1000) > 1 or lines != f[3]:
            bad.append('%03X: %r vs the model %.2f Hz, %.1f kHz, %d lines'
                       % (v, l, f[0], f[0] * f[3] / 1000, f[3]))
    check(not bad, 'VBESHOW /R lines that do not match the model: %s' % bad[:6])
    vendor_checks(c, 'vbeshow', out=out)
    ri = c.machine(keys=[0x011B]).run_com(com, '/I')
    check(ri.exit == ('exit', 0) and b'75 kHz' in ri.stdout and b'Esc to cancel' in ri.stdout,
          'VBESHOW /I: no monitor note before the list (Esc there quits)')
    r2 = c.machine(keys=[0x1C0D, 0x011B]).run_com(com, '/I')
    check(r2.stdout.count(b'75 kHz') == 1, 'VBESHOW /I: the monitor note is not shown exactly once')
    # /O: the register overrides of the bench observations (#200 A4-A6, C1, D5), applied after the mode set
    ro = c.machine().run_com(com, '101 /O CR54=1F /O SR18=40 /S /V')
    check(ro.exit == ('exit', 0) and b'override CR54=1F SR18=40' in ro.stdout,
          'VBESHOW /O: no override line on stdout')
    lo = check_dbg(ro.files.get('VBESHOW.DBG'), 'VBESHOW.DBG /O')
    l54 = [l for l in lo if l.startswith('D:REG CR50:')]
    check(l54 and l54[-1].split()[6] == '1F', 'VBESHOW /O: CR54 not overridden in the register dump')
    l18 = [l for l in lo if l.startswith('D:REG SR00:')]
    check(l18 and l18[-1].split()[26] == '40', 'VBESHOW /O: SR18 not overridden in the register dump')
    # '+' sets bits and keeps the others, '-' clears them (#412 step A: CR31 bit 2 on any ROM's CR31)
    rp = c.machine().run_com(com, '101 /O CR31+04 /O SR15-FF /S /V')
    rq = c.machine().run_com(com, '101 /S /V')
    lp = check_dbg(rp.files.get('VBESHOW.DBG'), 'VBESHOW.DBG /O +-')
    lq = check_dbg(rq.files.get('VBESHOW.DBG'), 'VBESHOW.DBG')
    reg = lambda ls, row, i: int([l for l in ls if l.startswith('D:REG %s:' % row)][-1].split()[2 + i], 16)
    check(rp.exit == ('exit', 0) and b'override CR31+04 SR15-FF' in rp.stdout,
          'VBESHOW /O +-: no override line %r' % bytes(rp.stdout)[:80])
    check(reg(lp, 'CR30', 1) == reg(lq, 'CR30', 1) | 0x04 and reg(lp, 'SR00', 0x15) == 0,
          'VBESHOW /O +-: CR31 %02X (without /O %02X), SR15 %02X'
          % (reg(lp, 'CR30', 1), reg(lq, 'CR30', 1), reg(lp, 'SR00', 0x15)))
    check(c.machine().run_com(com, '101 /O AR10+01 /S').exit == ('exit', 1), "VBESHOW /O AR10+01: '+' on AR not refused")
    if v:
        r0 = c.machine().run_com(com, '101 /S')
        check(no_time(r1.stdout) == no_time(r0.stdout), 'output differs without /V')
        check(b'kHz' not in bytes(r0.stderr or b''), 'VBESHOW /S: the monitor warning is still printed')
        lines = check_dbg(r1.files.get('VBESHOW.DBG'), 'VBESHOW.DBG')
        check('D:TEST mode 0101' in lines, 'no D:TEST mode 0101')
        check(any(l.startswith('D:REG CR00:') for l in lines), 'no register dump')
        check(any(l.startswith('D:FRM n=31') for l in lines), 'no frame timing')


def t_vgashow(c):
    com = c.tool('VGASHOW.COM')
    v = ' /V' if has_verbose() else ''
    r0 = c.machine().run_com(com, '', name='VGASHOW.COM')
    out0 = bytes(r0.stdout)
    check(r0.exit == ('exit', 0) and out0.startswith(b'VGASHOW '), 'VGASHOW list ended with %s: %r' % (r0.exit, out0[:40]))
    for m in (b'Mode 00h', b'Mode 07h', b'Mode 13h'):
        check(m in out0, 'VGASHOW list: no %s line' % m.decode())
    r1 = c.machine().run_com(com, '13 /S' + v)
    c.save('VGASHOW', r1)
    o1 = bytes(r1.stdout)
    check(r1.exit and r1.exit[0] == 'exit' and r1.exit[1] == 0, 'VGASHOW 13 ended with %s' % (r1.exit,))
    check(b'Mode 13h' in o1 and b'320x200x8' in o1 and b'Hz' in o1 and b'kHz' in o1 and b'lines total' in o1,
          'VGASHOW 13: no result line: %r' % o1[-200:])
    rh = c.machine().run_com(com, '/H')
    check(b'VGASHOW' in rh.stdout and b'/A' in rh.stdout, 'VGASHOW /H shows no parameter list')
    rr = c.machine(keys=[]).run_com(com, '/R /S', max_insn=6_000_000_000)
    out = rr.stdout.decode('latin1')
    check(rr.exit == ('exit', 0) and '/R results:' in out and 'stopped' not in out,
          'VGASHOW /R /S ended with %s' % (rr.exit,))
    miss = [m for m in (list(range(8)) + list(range(0x0D, 0x14))) if 'Mode %02Xh' % m not in out]
    check(not miss, 'VGASHOW /R /S: missing modes %s' % [hex(m) for m in miss])
    # the resolutions of the default 400-line VGA text modes (docs/bios-rules.md MODE-3)
    for want in ('Mode 00h  360x400x16 text', 'Mode 01h  360x400x16 text', 'Mode 02h  720x400x16 text',
                 'Mode 03h  720x400x16 text', 'Mode 07h  720x400x2 text'):
        check(want in out, 'VGASHOW /R /S: no %r line' % want)
    ri = c.machine(keys=[0x011B]).run_com(com, '/I')
    check(ri.exit == ('exit', 0), 'VGASHOW /I: Esc did not quit the menu: %s' % (ri.exit,))
    rd = c.machine(keys=[0x5000, 0x1C0D, 0x011B]).run_com(com, '/I /S /V')
    check(rd.exit == ('exit', 0), 'VGASHOW /I: Down, Enter, Esc did not end back in the menu: %s' % (rd.exit,))
    dl = check_dbg(rd.files.get('VGASHOW.DBG'), 'VGASHOW.DBG /I')
    shown = [l for l in dl if l.startswith('D:TEST mode')]
    check(shown == ['D:TEST mode 0001'], 'VGASHOW /I: Down+Enter did not show mode 01h once: %s' % shown)
    inf1 = [l for l in dl if l.startswith('D:INF ')]
    check(len(inf1) == 3 and inf1[0] == 'D:INF Mode 01h  360x400x16 text'
          and 'Hz' in inf1[1] and 'kHz' in inf1[1] and inf1[2] == 'D:INF Any key: back to the list',
          'VGASHOW /I: no info-box D:INF lines for the shown mode: %s' % inf1)
    if v:
        lines = check_dbg(r1.files.get('VGASHOW.DBG'), 'VGASHOW.DBG')
        check('D:TEST mode 0013' in lines, 'no D:TEST mode 0013')
        check(any(l.startswith('D:REG CR00:') for l in lines), 'no register dump')
        check(any(l.startswith('D:FRM n=31') for l in lines), 'no frame timing')
        inf = [l for l in lines if l.startswith('D:INF ')]
        check(len(inf) == 3 and inf[0] == 'D:INF Mode 13h  320x200x8 graphics'
              and 'Hz' in inf[1] and 'kHz' in inf[1] and 'lines total' in inf[1]
              and inf[2] == 'D:INF Press any key',
              'VGASHOW 13 /V: no info-box D:INF lines: %s' % inf)


def no_time(out):
    """The output without the 'Time spent:' line of S3ROM and VALIDATE (the run time differs with /V)."""
    return re.sub(rb'Time spent: [0-9.]+ s\r\n', b'', bytes(out))


def build_validate_vga(tmp, gaps_only=False):
    """VALIDATE with phase 1 (the S3TEST-derived tests) and everything after the VGA BIOS
    functions cut out; gaps_only: only bios_gaps (AH=0Bh, the PEL mask, the font loads, AH=12h
    BL=20h) is left of the VGA part."""
    nasm = shutil.which(NASM)
    if not nasm:
        raise Skip('%s not found (--nasm)' % NASM)
    t = open(os.path.join(TOOLS, 'validate', 'validate.asm')).read()
    cuts = [("        call phase1\n", ""),
            ("        call setup\n        call post_tests\n", ""),
            ("        PS 13,10,'--- VESA BIOS ---',13,10\n",
             "        jmp emu_end\n        PS 13,10,'--- VESA BIOS ---',13,10\n"),
            ("        call cleanup\n", "        call cleanup\nemu_end:\n")]
    if gaps_only:
        cuts.append(("        call vga_pass\n        call modex_all\n        PS 13,10,'--- VGA BIOS functions ---',13,10\n"
                     "        call bios_tests\n        call bios_more\n",
                     "        call bios_gaps\n"))
    for a, b in cuts:
        check(t.count(a) == 1, 'cannot cut validate.asm at %r' % a[:40])
        t = t.replace(a, b)
    shutil.copy(os.path.join(TOOLS, 'validate', 'vgaref.inc'), tmp)
    src = os.path.join(tmp, 'valvga.asm')
    open(src, 'w').write(t)
    out = os.path.join(tmp, 'VALVGA.COM')
    inc = os.path.join(TOOLS, 'common') + os.sep
    subprocess.run([nasm, '-f', 'bin', '-i' + inc, '-i' + tmp + os.sep, '-o', out, src], check=True, cwd=tmp)
    return open(out, 'rb').read()


def build_validate_vbe(tmp):
    """VALIDATE with only the VBE function tests of vesa_more (4F00/4F08, 4F04 masks, invalid and
    undefined functions, 4F0A table, 4F10, 4F15), which need no banked or linear video memory."""
    nasm = shutil.which(NASM)
    if not nasm:
        raise Skip('%s not found (--nasm)' % NASM)
    t = open(os.path.join(TOOLS, 'validate', 'validate.asm')).read()
    cuts = [("        call phase1\n", ""),
            ("        call setup\n        call post_tests\n", ""),
            ("        mov byte [pass],1\n", "        mov byte [pass],1\n        call vesa_more\n        jmp emu_end\n"),
            ("        call cleanup\n", "        call cleanup\nemu_end:\n")]
    for a, b in cuts:
        check(t.count(a) == 1, 'cannot cut validate.asm at %r' % a[:40])
        t = t.replace(a, b)
    shutil.copy(os.path.join(TOOLS, 'validate', 'vgaref.inc'), tmp)
    src = os.path.join(tmp, 'valvbe.asm')
    open(src, 'w').write(t)
    out = os.path.join(tmp, 'VALVBE.COM')
    inc = os.path.join(TOOLS, 'common') + os.sep
    subprocess.run([nasm, '-f', 'bin', '-i' + inc, '-i' + tmp + os.sep, '-o', out, src], check=True, cwd=tmp)
    return open(out, 'rb').read()


def build_validate_bench(tmp):
    """VALIDATE with only the #200 bench observation section (A2, B3, B4, D3, D6; SR18 bit 6 stress, retention, the 4F07
    wrap, the planar CR6A pages) and the cleanup around it: setup stays (it sets [banks] and the
    mode 03 baseline), post_tests and everything from the VGA mode lines on are cut out."""
    nasm = shutil.which(NASM)
    if not nasm:
        raise Skip('%s not found (--nasm)' % NASM)
    t = open(os.path.join(TOOLS, 'validate', 'validate.asm')).read()
    cuts = [("        call phase1\n", ""),
            ("        call post_tests\n", ""),
            ("        mov byte [pass],1\n", "        mov byte [pass],1\n        call bench_more\n        jmp emu_end\n"),
            ("        call cleanup\n", "emu_end:\n        call cleanup\n")]
    for a, b in cuts:
        check(t.count(a) == 1, 'cannot cut validate.asm at %r' % a[:40])
        t = t.replace(a, b)
    shutil.copy(os.path.join(TOOLS, 'validate', 'vgaref.inc'), tmp)
    src = os.path.join(tmp, 'valbench.asm')
    open(src, 'w').write(t)
    out = os.path.join(tmp, 'VALBENCH.COM')
    inc = os.path.join(TOOLS, 'common') + os.sep
    subprocess.run([nasm, '-f', 'bin', '-i' + inc, '-i' + tmp + os.sep, '-o', out, src], check=True, cwd=tmp)
    return open(out, 'rb').read()


def build_validate_post(tmp):
    """VALIDATE with only the chip ID and POST MCLK lines of phase 1 and the POST tests of phase 2
    (setup, post_tests, cleanup): the paths that read chipfind's result."""
    nasm = shutil.which(NASM)
    if not nasm:
        raise Skip('%s not found (--nasm)' % NASM)
    t = open(os.path.join(TOOLS, 'validate', 'validate.asm')).read()
    cuts = [("        call t_post\n        call t_vclr\n", "        call t_post\n        ret\n        call t_vclr\n"),
            ("        call post_tests\n", "        call post_tests\n        jmp emu_end\n"),
            ("        call cleanup\n", "emu_end:\n        call cleanup\n")]
    for a, b in cuts:
        check(t.count(a) == 1, 'cannot cut validate.asm at %r' % a[:40])
        t = t.replace(a, b)
    shutil.copy(os.path.join(TOOLS, 'validate', 'vgaref.inc'), tmp)
    src = os.path.join(tmp, 'valpost.asm')
    open(src, 'w').write(t)
    out = os.path.join(tmp, 'VALPOST.COM')
    inc = os.path.join(TOOLS, 'common') + os.sep
    subprocess.run([nasm, '-f', 'bin', '-i' + inc, '-i' + tmp + os.sep, '-o', out, src], check=True, cwd=tmp)
    return open(out, 'rb').read()


def t_validate_nochip(c):
    """chipfind's classification of PCI device 8811h by CR2E and CR2F (T64-ID-1, VP-ID-1), seen through
    VALIDATE's chip ID and MCLK lines: CR2E 10h Trio32 and 11h Trio64 with CR2F bits 7-6 clear; CR2F
    55h, and CR2E 12h with CR2F 00h, have no public source and are not classified, so no chip limit is
    judged: the chip ID shows n/a, the POST MCLK line is INFO with the limit n/a, and the phase-2 MCLK
    test is a SKIP. Only on a model with device 8811h."""
    chip = CHIPS[Machine.chip]
    if chip['dev'] != 0x8811:
        raise Skip('the %s model is no PCI device 8811h' % chip['name'])
    with tempfile.TemporaryDirectory() as tmp:
        com = build_validate_post(tmp)
    ids, old_cr2f = chip['ids'], Machine.cr2f      # Machine.cr2f (a fixture override) wins over ids: set both
    cases = (((0x10, 0x00), 'Trio32'), ((0x11, 0x00), 'Trio64'), ((0x11, 0x55), None), ((0x12, 0x00), None))
    try:
        for (cr2e, cr2f), name in cases:
            m = c.machine()
            chip['ids'], Machine.cr2f = (ids[0], cr2e, cr2f, ids[3]), cr2f
            r = m.run_com(com, '/S')
            chip['ids'], Machine.cr2f = ids, old_cr2f
            what = 'CR2E %02X CR2F %02X' % (cr2e, cr2f)
            c.save('VALCHIP%02X%02X' % (cr2e, cr2f), r)
            check(r.exit == ('exit', 0), '%s: VALIDATE did not end cleanly: %s' % (what, r.exit))
            out = r.stdout.decode('latin1')
            skips = skips_counted(out, 'VALIDATE')
            lines = [l.rstrip() for _, l in tagged(out, 'VALIDATE')]
            cid = [l for l in lines if 'PCI' in l and l.endswith('INFO')]
            mclk = [l for l in lines if 'MCLK SR10 SR11' in l]
            check(len(mclk) == 1, '%s: no POST MCLK line: %s' % (what, lines))
            pll = [l for l in skips if 'MCLK PLL (SR10/SR11) vs datasheet' in l]
            pllr = [l for l in lines if l.startswith('MCLK PLL (SR10/SR11) vs datasheet')]
            if name:
                check(any(l.endswith(name + '  INFO') or (name + ' ') in l for l in cid),
                      '%s: the chip ID line does not name the %s: %s' % (what, name, cid))
                check(not mclk[0].endswith('INFO') and 'n/a' not in mclk[0],
                      '%s: the MCLK line is not judged: %r' % (what, mclk[0]))
                check(not pll, '%s: the phase-2 MCLK test was skipped: %s' % (what, pll))
                check(len(pllr) == 1, '%s: not one phase-2 MCLK result line: %s' % (what, pllr))
            else:
                check(any('n/a' in l for l in cid), '%s: the chip ID line names a chip: %s' % (what, cid))
                check(mclk[0].endswith('  INFO') and '/n/a kHz' in mclk[0],
                      '%s: the MCLK line judges a limit: %r' % (what, mclk[0]))
                check(len(pll) == 1 and 'SKIP: no chip classified' in pll[0],
                      '%s: no SKIP line for the phase-2 MCLK test: %s' % (what, skips))
                check(not pllr, '%s: the phase-2 MCLK test is judged next to its SKIP: %s' % (what, pllr))
    finally:
        chip['ids'], Machine.cr2f = ids, old_cr2f
    return '%d cases' % len(cases)


def build_validate_pass2(tmp):
    """VALIDATE with only setup, pass 2 (every VGA mode and the Mode X family set right after a VESA
    mode) and cleanup."""
    nasm = shutil.which(NASM)
    if not nasm:
        raise Skip('%s not found (--nasm)' % NASM)
    t = open(os.path.join(TOOLS, 'validate', 'validate.asm')).read()
    cuts = [("        call phase1\n", ""),
            ("        call setup\n        call post_tests\n", "        call setup\n"),
            ("        mov byte [pass],1\n", "        jmp emu_p2\n        mov byte [pass],1\n"),
            ("        mov byte [pass],2\n", "emu_p2:\n        mov byte [pass],2\n")]
    for a, b in cuts:
        check(t.count(a) == 1, 'cannot cut validate.asm at %r' % a[:40])
        t = t.replace(a, b)
    shutil.copy(os.path.join(TOOLS, 'validate', 'vgaref.inc'), tmp)
    src = os.path.join(tmp, 'valpass2.asm')
    open(src, 'w').write(t)
    out = os.path.join(tmp, 'VALPASS2.COM')
    inc = os.path.join(TOOLS, 'common') + os.sep
    subprocess.run([nasm, '-f', 'bin', '-i' + inc, '-i' + tmp + os.sep, '-o', out, src], check=True, cwd=tmp)
    return open(out, 'rb').read()


def pass2_labels():
    """The labels of VALIDATE's pass-2 lines: the vgaref.inc modes in their order ('Mode 00h', ...)
    and the Mode X family of validate.asm (mxtab), without the 80x50 text line (no VESA mode)."""
    t = open(os.path.join(TOOLS, 'validate', 'validate.asm')).read()
    mx = re.findall(r"db '(Mode [XY] [^$']+)\$'", t)
    return ['Mode %02Xh' % e[0] for e in read_vgaref()[0]] + mx


def pass2_lines(text, what):
    """The pass-2 result lines of a VALIDATE transcript, {label: [lines]}, checked: every label of
    pass2_labels() exactly once (a repeated line must not stand in for a missing one)."""
    p2 = text.split('--- Pass 2:', 1)
    check(len(p2) == 2, '%s: no pass 2 section' % what)
    body = p2[1].split('--- Final state', 1)[0]
    got = {}
    for l in body.split('\r\n'):
        mm = re.match(r'(?:MDA|CGA|EGA|VGA)  (Mode \S+h|Mode [XY] \d+x\d+(?: unchained)?) after ', l)
        if mm:
            got.setdefault(mm.group(1), []).append(l.rstrip())
    labels = pass2_labels()
    wrong = ['%s x%d' % (n, len(got.get(n, []))) for n in labels if len(got.get(n, [])) != 1]
    extra = sorted(set(got) - set(labels))
    check(not wrong and not extra, '%s: pass-2 lines not there exactly once: %s; unknown %s'
          % (what, wrong, extra))
    return {n: got[n][0] for n in labels}


def bit80(l):
    mm = re.search(r'  FAIL ([0-9A-F]+)$', l)
    return bool(mm and int(mm.group(1), 16) & 0x80)


def t_validate_pass2(c):
    """VALIDATE's pass 2 sets a VESA mode before each VGA mode only when 4F01h reports it supported,
    and checks what 4F02h returns (VBE 2.0 functions 01h and 02h, status 004Fh). Every case needs
    each pass-2 mode line exactly once (pass2_lines). Two negative controls, each with one VBE
    function a no-op (Machine.noop, POST run fresh):
    - 4F02h a no-op (AX comes back 4F02h): every pass-2 mode line names the refused call
      ('4F02h AX=4F02') and fails with bit 80h;
    - 4F01h a no-op (no mode reported supported): every line says 'after no VESA mode (... not
      offered)', no line has fail bit 80h, and pass 2 makes no 4F02h call (counted at the INT 10h entry
      while the pass-2 section is the output's last).
    Two fixtures on the INT 10h entry:
    - 4F01h for 0111h reports D0 and D6 set, D7 clear (no windowed access, no linear frame buffer,
      VBE 2.0 Function 01h): neither 0111h nor 4111h is offered, so their lines fall back to 0101h;
    - 4F02h refuses its second call on the mode 13h line, and the DAC loses every write of mode 13h's
      entry 68h blue (dac_fault), so the mode 13h DAC check sets the modes again: the mode 13h line
      fails with bit 80h (and 20h, the DAC), the others not.
    The run with both functions intact is the validate test (every line names the mode it set)."""
    with tempfile.TemporaryDirectory() as tmp:
        com = build_validate_pass2(tmp)
    old_noop = Machine.noop
    res = []
    for ax, what in ((0x4F02, 'refused'), (0x4F01, 'none offered')):
        Machine.noop = [{'ax': ax}]
        Machine.noop_hits = 0
        n4f02 = [0]
        def count(m, regs):             # the 4F02h calls of pass 2 (setup and cleanup zero VRAM with 0101h)
            if regs['ax'] == 0x4F02 and b'--- Pass 2:' in m.com.stdout and b'--- Final state' not in m.com.stdout:
                n4f02[0] += 1
        try:
            m = Machine(c.rom, keys=[])     # POST runs here: the no-op hook is installed by post()
            m.post()
            vbe_fixture(m, count)
            r = m.run_com(com, '/S', max_insn=3_000_000_000)
        finally:
            Machine.noop = old_noop
        c.save('VALPASS2-%04X' % ax, r)
        check(r.exit and r.exit[0] == 'exit', '%04X no-op: VALIDATE did not end: %s' % (ax, r.exit))
        text = r.stdout.decode('latin1')
        skips_counted(text, 'VALIDATE')
        tagged(text, 'VALIDATE')            # the summary agrees with the result lines
        lines = pass2_lines(text, '%04X no-op' % ax)
        check(Machine.noop_hits > 0, '%04X no-op: never hit' % ax)
        if ax == 0x4F02:
            bad = [l.strip() for l in lines.values() if '4F02h AX=4F02' not in l or not bit80(l)]
            check(not bad, '4F02h refused, lines without the refusal and fail bit 80h:\n    ' + '\n    '.join(bad[:8]))
        else:
            bad = [l.strip() for l in lines.values() if not re.search(r' after no VESA mode \([0-9A-F]{4} not offered\)', l)
                   or '4F02h AX=' in l or bit80(l)]
            check(not bad, '4F01h a no-op, lines that set or check a VESA mode:\n    ' + '\n    '.join(bad[:8]))
            check(n4f02[0] == 0, '4F01h a no-op: %d 4F02h calls made' % n4f02[0])
        res.append('%s: %d lines' % (what, len(lines)))
    # D6: 0111h reported without windowed access and without a linear frame buffer
    def d6(m, regs):
        if regs['ax'] == 0x4F01 and regs['cx'] & 0x1FF == 0x111:
            a = regs['es'] * 16 + regs['di']
            m.mu.mem_write(a, bytes([0x41, 0x00]) + bytes(254))
            return {'ax': 0x004F}
    m = c.machine(keys=[])
    vbe_fixture(m, d6)
    r = m.run_com(com, '/S', max_insn=3_000_000_000)
    c.save('VALPASS2-D6', r)
    check(r.exit and r.exit[0] == 'exit', 'D6 fixture: VALIDATE did not end: %s' % (r.exit,))
    text = r.stdout.decode('latin1')
    tagged(text, 'VALIDATE')
    lines = pass2_lines(text, 'D6 fixture')
    hit = [l.strip() for l in lines.values() if re.search(r' after (0111|4111)\b', l)]
    check(not hit, 'D6 fixture: a line sets 0111h, which has no windowed access:\n    ' + '\n    '.join(hit))
    fb = [l for l in lines.values() if re.search(r' after 0101 \([04]111 not offered\)', l)]
    check(len(fb) == 2, 'D6 fixture: not two lines that fall back from 0111h/4111h to 0101h: %s' % fb)
    bad = [l.strip() for l in lines.values() if bit80(l)]
    check(not bad, 'D6 fixture: lines with fail bit 80h:\n    ' + '\n    '.join(bad))
    res.append('D6: %d fallbacks' % len(fb))
    # a refusal of the DAC check's second mode set
    n = [0]
    def second(m, regs):                # the 4F02h calls of the mode 13h line, whichever mode pvset chose
        if regs['ax'] == 0x4F02 and m.com.stdout.rsplit(b'\r\n', 1)[-1].startswith(b'VGA  Mode 13h after '):
            n[0] += 1
            if n[0] == 2:
                return {'ax': 0x014F}
    m = c.machine(keys=[])
    m.dac_fault = dict(op='w', entry=0x68, comp=2, value=0x1C, count=None)  # lost every time: the check retries
    vbe_fixture(m, second)
    r = m.run_com(com, '/S', max_insn=3_000_000_000)
    c.save('VALPASS2-RETRY', r)
    check(r.exit and r.exit[0] == 'exit', 'retry fixture: VALIDATE did not end: %s' % (r.exit,))
    text = r.stdout.decode('latin1')
    tagged(text, 'VALIDATE')
    lines = pass2_lines(text, 'retry fixture')
    check(n[0] >= 2, 'retry fixture: 4F02h called %d times on the mode 13h line, the DAC check did not set it again' % n[0])
    l13 = lines['Mode 13h']
    check(bit80(l13) and l13.count('4F02h AX=014F') == 1,
          'retry fixture: the mode 13h line does not report the refusal once: %r' % l13)
    bad = [l.strip() for k, l in lines.items() if k != 'Mode 13h' and bit80(l)]
    check(not bad, 'retry fixture: other lines with fail bit 80h:\n    ' + '\n    '.join(bad))
    res.append('retry: refused once')
    return ', '.join(res)


def t_validate_bench(c):
    """VALIDATE's bench observation section of #200 (A2, B3, B4, D3, D6) alone, with every switch on (/U SR18 bit 6, /N 1
    retention, /B CR31 bit 2): the bench lines PASS and cleanup still finds the mode 03 baseline, up to
    a leftover in the S3 extension registers (WARN 01, see below)."""
    with tempfile.TemporaryDirectory() as tmp:
        com = build_validate_bench(tmp)
    r = c.machine().run_com(com, '/B /N 1 /U /S')
    c.save('VALBENCH', r)
    check(r.exit == ('exit', 0), 'VALIDATE bench did not end cleanly: %s' % (r.exit,))
    text = r.stdout.decode('latin1')
    skips_counted(text, 'VALIDATE')
    check('CR31 bit 2 (16-bit VGA bus) set for this run' in text, '/B: no set line')
    names = ('SR18 bit 6 palette load stress', 'VRAM retention', '4F07 display start near the end of memory',
             'Planar 102h pages past 256 KB/plane', 'Mode 03 after all tests', 'Cleanup: VRAM zeroed')
    lines = [l for _, l in tagged(text, 'VALIDATE')]
    if Machine.vram < 2:               # no planar page past 256 KB/plane: a SKIP line instead
        names = tuple(n for n in names if not n.startswith('Planar'))
        check(any('no page past 256 KB/plane' in l for l in skips_counted(text, 'VALIDATE')),
              'no planar SKIP line at %d MB' % Machine.vram)
    got = [l for l in lines for n in names if l.startswith(n)]
    check(len(got) == len(names), 'only %d of the %d bench lines: %s' % (len(got), len(names), lines))
    # mode 03 after the tests: a leftover in the S3 extension registers (the extended CRTC registers
    # CR30 and up, and the extended sequencer registers SR9 and up, REG-4: the data books' extension
    # sets) is VALIDATE's WARN 01, not a BIOS error by a public rule: IBM's mode set defines the
    # standard registers, not the extensions. A difference in a standard register stays an error.
    # The Trio64 model leaves SR15 changed here; before 22 November 2026 only CR30 and up counted
    ext03 = bench_ext_only(text)
    bad = [l.strip() for l in got if not l.rstrip().endswith('PASS')
           and not (ext03 and l.startswith('Mode 03 after all tests'))]
    check(not bad, '%d bench lines not PASS:\n    ' % len(bad) + '\n    '.join(bad))
    check('bit 6=0: 0 errors' in text and 'bit 6=1: 0 errors' in text, 'SR18 stress: no per-value results')
    return '%d lines' % len(got)


def build_validate_override(tmp):
    """VALIDATE with only the #200 bench section (its VESA mode sets) and, on the Trio64V2, the S3
    modes via AH=00h (svga_modes), plus a NASM symbol map, for t_validate_override. Returns the
    program and {symbol: offset in its segment}."""
    nasm = shutil.which(NASM)
    if not nasm:
        raise Skip('%s not found (--nasm)' % NASM)
    t = open(os.path.join(TOOLS, 'validate', 'validate.asm')).read()
    cuts = [("        call phase1\n", ""),
            ("        call post_tests\n", ""),
            ("        mov byte [pass],1\n",
             "        mov byte [pass],1\n        call bench_more\n        call svga_modes\n        jmp emu_end\n"),
            ("        call cleanup\n", "emu_end:\n        call cleanup\n")]
    for a, b in cuts:
        check(t.count(a) == 1, 'cannot cut validate.asm at %r' % a[:40])
        t = t.replace(a, b)
    shutil.copy(os.path.join(TOOLS, 'validate', 'vgaref.inc'), tmp)
    src = os.path.join(tmp, 'valover.asm')
    open(src, 'w').write('[map symbols valover.map]\n' + t)
    out = os.path.join(tmp, 'VALOVER.COM')
    inc = os.path.join(TOOLS, 'common') + os.sep
    subprocess.run([nasm, '-f', 'bin', '-i' + inc, '-i' + tmp + os.sep, '-o', out, src], check=True, cwd=tmp)
    syms = {}
    for l in open(os.path.join(tmp, 'valover.map')):
        f = l.split()
        if len(f) == 3 and re.fullmatch('[0-9A-F]+', f[0]) and re.fullmatch('[0-9A-F]+', f[1]):
            syms[f[2]] = int(f[1], 16)
    return open(out, 'rb').read(), syms


def t_validate_override(c):
    """VALIDATE /O (#412): the overrides are applied after every VESA mode set that returns 004Fh and
    every S3 mode set through AH=00h (AL bits 6-0 above 13h), when the outermost mode set returns,
    and never after a standard mode set, a refused 4F02h or a mode set the BIOS makes inside another
    one. Code hooks on the hook's own labels (from a NASM map of the cut build): at ovi10.go the call
    must be one of those mode sets; at ovi10.na ovapply must have run exactly when the depth is 0 and
    the call succeeded, and then CR54 = A7h (=), CR31 bit 2 = 1 (+) and SR15 bit 7 = 0 (-). The run
    ends cleanly with the INT 10h vector the BIOS had, and the log names the overrides once."""
    with tempfile.TemporaryDirectory() as tmp:
        com, syms = build_validate_override(tmp)
    m = c.machine()
    seg = 0x2000
    ivt10 = bytes(m.mem(0x40, 4))
    go, na, ap, dep = (seg * 16 + syms[k] for k in ('ovi10.go', 'ovi10.na', 'ovapply', 'ovdepth'))
    ev = {'go': [], 'na': [], 'applied': 0}
    def at_go(uc, addr, size, ud):
        ev['go'].append((uc.reg_read(UC_X86_REG_AX), uc.reg_read(UC_X86_REG_BX)))
    def at_ap(uc, addr, size, ud):
        ev['applied'] += 1
    def at_na(uc, addr, size, ud):
        ss, bp = uc.reg_read(UC_X86_REG_SS), uc.reg_read(UC_X86_REG_BP)
        fn = struct.unpack('<H', uc.mem_read(ss * 16 + ((bp + 2) & 0xFFFF), 2))[0]
        cr, sr = m.r['crtc'], m.r['seq']
        ev['na'].append((fn, uc.reg_read(UC_X86_REG_AX), uc.mem_read(dep, 1)[0], ev['applied'],
                         cr.get(0x54, 0), cr.get(0x31, 0), sr.get(0x15, 0)))
        ev['applied'] = 0
    for a, f in ((go, at_go), (na, at_na), (ap, at_ap)):
        m.mu.hook_add(UC_HOOK_CODE, f, None, a, a)
    r = m.run_com(com, '/O CR54=A7 /O CR31+04 /O SR15-80 /V /S', seg=seg)
    c.save('VALOVER', r)
    check(r.exit[0] == 'exit', 'VALIDATE /O did not end: %s' % (r.exit,))
    text = r.stdout.decode('latin1')
    lines = [l for l in text.split('\r\n') if l.startswith('Register overrides')]
    check(lines == ['Register overrides after every VESA and S3 mode set (/O): CR54=A7 CR31+04 SR15-80'],
          '/O log line: %r' % lines)
    check(bytes(m.mem(0x40, 4)) == ivt10, 'INT 10h vector after the run %s, the BIOS had %s'
          % (bytes(m.mem(0x40, 4)).hex(), ivt10.hex()))
    for ax, bx in ev['go']:
        ok = (ax == 0x4F02 and (bx & 0x1FF) >= 0x100) or (ax >> 8 == 0 and (ax & 0x7F) > 0x13)
        check(ok, 'ovi10 took AX=%04X BX=%04X as a mode set to override' % (ax, bx))
    check(len(ev['na']) == len(ev['go']), '%d mode sets entered, %d left' % (len(ev['go']), len(ev['na'])))
    done = 0
    for fn, ax, depth, applied, cr54, cr31, sr15 in ev['na']:
        want = depth == 0 and (fn != 0x4F02 or ax == 0x004F)
        check(applied == (1 if want else 0), 'function %04X returned AX=%04X at depth %d: ovapply ran %d times'
              % (fn, ax, depth, applied))
        if want:
            done += 1
            check(cr54 == 0xA7 and cr31 & 0x04 and not sr15 & 0x80,
                  'after function %04X: CR54=%02X CR31=%02X SR15=%02X, expected A7, bit 2 set, bit 7 clear'
                  % (fn, cr54, cr31, sr15))
    check(done > 0, 'no mode set was overridden')
    s3 = sum(1 for fn, *_ in ev['na'] if fn >> 8 == 0)
    if Machine.chip == 'v2':
        check(s3 > 0, 'no S3 mode set through AH=00h on the Trio64V2 (svga_modes)')
    return '%d mode sets overridden (%d through AH=00h), %d not' % (done, s3, len(ev['na']) - done)


def t_validate_vbe(c):
    with tempfile.TemporaryDirectory() as tmp:
        com = build_validate_vbe(tmp)
    r = c.machine().run_com(com, '')
    c.save('VALVBE', r)
    check(r.exit and r.exit[0] == 'exit', 'VALIDATE did not end: %s' % (r.exit,))
    lines = [l for _, l in tagged(r.stdout.decode('latin1'), 'VALIDATE')]
    skips_counted(r.stdout.decode('latin1'), 'VALIDATE')
    names = ('4F00 capabilities', '4F04 state masks', 'VBE invalid', 'VBE undefined', '4F0A table',
             '4F10 power', '4F15 DDC', '4F14 S3 OEM', 'DCLK VCO')
    tests = [l for l in lines if l.startswith(names) and re.search(r'  (PASS|FAIL [0-9A-F]+|WARN [0-9A-F]+|INFO)$', l)]
    # each of the nine labels exactly once: a repeated label must not stand in for a missing one
    count = {n: sum(1 for l in tests if l.startswith(n)) for n in names}
    wrong = ['%s x%d' % (n, k) for n, k in count.items() if k != 1]
    check(not wrong, 'VBE lines not there exactly once: %s; lines %s' % (', '.join(wrong), tests))
    # PASS or INFO: the model has no DDC lines (4F15 says so, INFO), and a BIOS may lack the VBE 2.0
    # functions or the S3 OEM 4F14h (INFO); a FAIL or WARN is an error on every ROM
    bad = [l.strip() for l in tests if not l.rstrip().endswith(('PASS', 'INFO'))]
    check(not bad, '%d tests not PASS or INFO:\n    ' % len(bad) + '\n    '.join(bad))
    vendor_checks(c, 'validate_vbe', tests=tests)
    return '%d tests' % len(tests)


def t_validate_vga(c):
    with tempfile.TemporaryDirectory() as tmp:
        com = build_validate_vga(tmp)
    v = '/V' if has_verbose() else ''
    r0 = c.machine().run_com(com, v)
    c.save('VALIDATE', r0)
    check(r0.exit and r0.exit[0] == 'exit', 'VALIDATE did not end: %s' % (r0.exit,))
    lines = r0.stdout.decode('latin1').split('\r\n')
    tl = tagged(r0.stdout.decode('latin1'), 'VALIDATE')
    skips_counted(r0.stdout.decode('latin1'), 'VALIDATE')
    tests = [l for _, l in tl]
    for cat, l in tl:
        m = re.match(r'Mode ([0-9A-F]{2})h', l)
        check(not m or cat == mode_cat(int(m.group(1), 16)), 'VALIDATE: %s in category %s' % (l[:12], cat))
    vga = [l for l in tests if l.startswith(('Mode ', 'Text 80x50'))]
    func = [l for l in tests if l.startswith(('AH=', 'AX=', 'DAC '))]
    # the 15 VGATEST modes of vgaref.inc (no 350-line variants since 21 November 2026) and the Mode X lines
    check(len(vga) >= 15 + 6, 'only %d VGA/Mode X lines' % len(vga))
    check(len(func) >= 35, 'only %d VGA BIOS function lines' % len(func))
    # lines that may give WARN/INFO instead of PASS, each with its public or project source:
    # the 8x14 font is missing in the current ROMs and that is accepted (AGENTS.md: a WARN, never
    # a FAIL); AH=12h BL=20h (alternate print screen) is optional (RBIL); in the mono modes the
    # palette may differ from VGATEST's DAC.MON, which VALIDATE warns, not fails; the Chip ID
    # line is INFO by design (no tolerance here rests on a vendor BIOS's values)
    known = (('Mode 10h', 'WARN 01'), ('AX=1130 BH=2', 'WARN 01'), ('AX=1120-1124', 'WARN 01'),
             ('Chip ID', 'INFO'), ('AH=12 BL=20', 'WARN 01'),
             ('Mode 07h', 'WARN 01'), ('Mode 0Fh', 'WARN 01'))
    bad = [l.strip() for l in tests if not l.rstrip().endswith('PASS') and
           not any(l.startswith(a) and l.rstrip().endswith(b) for a, b in known)]
    details = [l.strip() for l in lines if l.startswith('      ')]
    check(not bad, '%d tests not PASS:\n    ' % len(bad) + '\n    '.join(bad + details[:6]))
    if v:
        r1 = c.machine().run_com(com, '/S')
        check(b'kHz' not in bytes(r1.stderr or b''), 'VALIDATE /S: the notice is still printed')
        check(no_time(r1.stdout) == no_time(r0.stdout), 'output differs without /V')
        dl = check_dbg(r0.files.get('VALIDATE.DBG'), 'VALIDATE.DBG')
        check(sum(1 for l in dl if l.startswith('D:TEST')) >= len(tests), 'fewer D:TEST records than tests')
        check_ddcprobe(dl)
    return '%d tests' % len(tests)


def check_ddcprobe(dl):
    """VALIDATE /V's DDC wiring probe (ddcprobe): on a Trio32, Trio64 or Trio64V+ model one D:DDC
    record with the values found, eight D:DDCGOP records (bit n toggled in the value found, the GIP
    read at once, after about 20 us, 1 ms and 10 ms and after the restore) and a
    D:DDC end record whose CR55, CR5C and DAC write index equal the values found (the probe leaves
    them as found); on the other chips one D:DDC skip record and nothing else."""
    rec = [l.split() for l in dl if l.startswith('D:DDC')]
    if Machine.chip not in ('trio32', 'trio64', 'vplus'):
        check(len(rec) == 1 and rec[0][1] == 'skip', 'D:DDC: expected one skip record, got %r' % rec)
        return
    kv = lambda r: dict(f.split('=', 1) for f in r if '=' in f)
    first = [kv(r) for r in rec if r[0] == 'D:DDC' and r[1].startswith('chip=')]
    end = [kv(r) for r in rec if r[0] == 'D:DDC' and r[1] == 'end']
    gop = [kv(r) for r in rec if r[0] == 'D:DDCGOP']
    check(len(first) == 1 and len(end) == 1 and len(gop) == 8, 'D:DDC records: %r' % rec)
    f, e = first[0], end[0]
    for k in ('cr55', 'cr5c', 'idx'):
        check(f[k] == e[k], 'D:DDC end %s=%s, found %s' % (k, e[k], f[k]))
    for n, g in enumerate(gop):
        check(int(g['b'], 16) == n and int(g['gop'], 16) == int(f['cr5c'], 16) ^ (1 << n),
              'D:DDCGOP %d: %r' % (n, g))
        check(all(k in g for k in ('g0', 'gip', 'g1m', 'g10m', 'back')),
              'D:DDCGOP %d: the GIP read times g0, gip, g1m, g10m, back: %r' % (n, g))


def t_validate_prtsc(c):
    """VALIDATE's 'AH=12 BL=20 alternate print screen' gives the same result with and without /V
    (#381) and with a resident program owning INT 10h (#417): the line judges INT 05h by the video
    BIOS image it points into (C0000h up to the option ROM header's size), not by the segment of
    the INT 10h vector, which is VALIDATE's own with /V and the resident program's on a machine
    with an INT 10h TSR. A fixture on the BIOS's INT 10h entry
    implements the call as RBIL describes it (INT 05h set to a routine in the video BIOS segment),
    then lets the BIOS run it: the line must PASS in all three runs. The resident hook is a far
    jump to the BIOS entry from physical address 90100h, above the memory DOS gives programs (MEM_TOP). A BIOS
    without the call keeps its WARN 01 (validate_vga)."""
    with tempfile.TemporaryDirectory() as tmp:
        com = build_validate_vga(tmp, gaps_only=True)
    seg, off = c.machine().post_entry
    def prtsc(m, r):
        if r['ax'] >> 8 == 0x12 and r['bx'] & 0xFF == 0x20:
            m.mu.mem_write(0x14, struct.pack('<HH', off, seg))
        return None
    res = []
    for tail, tsr in (('/V', False), ('/S', False), ('/S', True)):
        m = c.machine()
        vbe_fixture(m, prtsc)
        name = tail + (' under a resident INT 10h hook' if tsr else '')
        if tsr:
            m.mu.mem_write(0x90100, b'\xEA' + struct.pack('<HH', off, seg))   # JMP FAR to the BIOS
            m.mu.mem_write(0x40, struct.pack('<HH', 0x0100, 0x9000))           # INT 10h points to the test hook
        r = m.run_com(com, tail)
        c.save('VALPRTSC' + tail[1] + ('T' if tsr else ''), r)
        check(r.exit and r.exit[0] == 'exit', 'VALIDATE %s did not end: %s' % (name, r.exit))
        ls = [l for l in r.stdout.decode('latin1').split('\r\n') if 'AH=12 BL=20' in l]
        check(len(ls) == 1, 'VALIDATE %s: %d AH=12 BL=20 lines' % (name, len(ls)))
        check(ls[0].rstrip().endswith('PASS'), 'VALIDATE %s: %s' % (name, ls[0].strip()))
        res.append(no_time(r.stdout))
    check(res[0] == res[1], 'output differs without /V')
    check(res[1] == res[2], 'output differs under a resident INT 10h hook')
    return 'INT 05h at %04X:%04X: PASS with /V, /S and /S under a resident INT 10h hook' % (seg, off)


def t_validate_dac_retry(c):
    """VALIDATE's DAC checks confirm a mismatch before failing (dacconf): the model corrupts one DAC
    access (vgaemu dac_fault) and the line must give WARN 02 (a read wrong once), WARN 04 (a write lost
    once, right after the BIOS call again) or FAIL (lost every time). Cases: the AX=101Bh grey of
    entry 39h (25h: the IBM weighted grey of VGATEST's DAC.COL entry, (30R+59G+11B+50)/100; the fault
    turns red into 27h) and mode 13h entry 68h blue (1Ch, DAC.COL) in pass 1."""
    with tempfile.TemporaryDirectory() as tmp:
        com = build_validate_vga(tmp)
    g = 'AX=101B grey summing vs IBM'
    cases = [  # fault, line, result, detail
        (dict(op='r', entry=0x39, comp=0, value=0x25, xor=2, count=1), g, 'WARN 02',
         'DAC#39=27,25,25 exp 25,25,25 ok on 2nd read'),
        (dict(op='w', entry=0x39, comp=0, value=0x25, count=1), g, 'WARN 04',
         'DAC#39=27,25,25 exp 25,25,25 ok after the call again'),
        (dict(op='w', entry=0x39, comp=0, value=0x25, count=None), g, 'FAIL 0001',
         'DAC#39=27,25,25 exp 25,25,25 again same'),
        (dict(op='w', entry=0x68, comp=2, value=0x1C, count=1), 'Mode 13h ', 'WARN 04',
         'DAC#68=00,00,'),
    ]
    for i, (fault, name, res, det) in enumerate(cases):
        m = c.machine()
        m.dac_fault = dict(fault)
        r = m.run_com(com, '/V')
        c.save('S3CDAC%d' % (i + 1), r)
        check(r.exit and r.exit[0] == 'exit', 'VALIDATE did not end: %s' % (r.exit,))
        tests = [l for _, l in tagged(r.stdout.decode('latin1'), 'VALIDATE')]
        hit = [l for l in tests if l.startswith(name)]
        check(hit, 'no line %r' % name)
        l = hit[0].rstrip()
        check(l.endswith('  ' + res) and det in l, '%s: %r, expected %s with %r' % (fault, l, res, det))
        others = [t.strip() for t in tests if t is not hit[0] and ('DAC#' in t)
                  and not t.startswith(('Mode 07h', 'Mode 0Fh'))]   # known mono-DAC warns, not the fault
        check(not others, 'other lines report the fault: %s' % others)
        dl = check_dbg(r.files.get('VALIDATE.DBG'), 'VALIDATE.DBG')
        tries = [d for d in dl if d.startswith('D:DAC try=') and 'ok' not in d]
        check(tries, '%s: no D:DAC record of the mismatch' % fault)
    return '%d cases' % len(cases)


def vgalog_info(c, m, blk, what, tail=bytes(8)):
    """Check the hardware fields and the /W trailer of the 32-byte VGALOG block."""
    ids = chip_ids()
    cr36 = {1: 0xD2, 2: 0x92, 4: 0x12}[Machine.vram]
    if Machine.chip in ('trio64', 'trio32'):
        cr36 |= 0x0C if Machine.vram == 4 else 0x08
    hardware = bytes(ids) + bytes([cr36, c.rom[2], m.r['seq'].get(0x10, 0), m.r['seq'].get(0x11, 0)])
    check(len(blk) == 32 and blk[:8] == hardware and blk[24:] == tail,
          '%s: unexpected chip, ROM-size, clock or window-function fields: %s' % (what, blk.hex(' ')))


def t_vgalog(c):
    if not os.path.exists(os.path.join(TOOLS, 'vgalog', 'vgalog.asm')):
        raise Skip('no src/tools/vgalog/ in this tree')
    com = c.tool('VGALOG.COM')
    m = c.machine()
    ri = r = m.run_com(com, '', seg=0x2000)
    check(r.exit and r.exit[0] == 'tsr', 'VGALOG did not stay resident: %s' % (r.exit,))
    log = r.files.get('VGALOG.BIN')
    check(log is not None, 'VGALOG.BIN not created')
    check(log[:16] == b'VGALOGF1' + bytes(8), 'no file-mode header: %r' % bytes(log[:16]))
    vgalog_info(c, m, bytes(log[16:48]), 'file mode')
    del log[:48]                                # the records follow
    m.com = r                                   # keep collecting the resident copy's DOS writes
    m.stdout_is_file = True
    m.psp = 0x2000
    m.handles = {5: 'VGALOG.BIN'}
    calls = [(0x0003, 0, 0x0003), (0x4F02, 0x101, 0x004F), (0x4F01, 0x101, 0x004F), (0x0E41, 0, None)]
    for ax, bx, want in calls:
        res = m.int10(ax, bx=bx, cx=0x101, es=0x3000)
        check(res['flags'] & 0x200, 'AX=%04X returned with interrupts disabled' % ax)
        if want is not None:
            check(res['ax'] == want, 'AX=%04X returned AX=%04X' % (ax, res['ax']))
    m.com = None
    c.save('VGALOG', ri)
    check(len(log) == 3 * 32, 'VGALOG.BIN has %d bytes after the header, expected 96 (3 logged calls)' % len(log))
    recs = [log[i:i + 16] for i in range(0, len(log), 16)]
    check([x[0] for x in recs] == [ord('B'), ord('A')] * 3, 'records not B/A pairs')
    rh = m.run_com(com, '/H', seg=0x4000)
    if b'/U' not in rh.stdout:
        return 'no /U in this version'
    r = m.run_com(com, '', seg=0x4000)
    check(r.exit == ('exit', 1), 'second install not refused: %s' % (r.exit,))
    r = m.run_com(com, '/U', seg=0x4000)
    check(r.exit == ('exit', 0), '/U failed: %s %r' % (r.exit, bytes(r.stdout)))
    check(5 not in m.handles, 'VGALOG.BIN not closed by /U')
    seg, off = struct.unpack('<HH', m.mem(0x42, 2) + m.mem(0x40, 2))
    check(seg == 0xC000, 'INT 10h vector not restored: %04X:%04X' % (seg, off))
    n = len(log)
    m.com, m.handles = ri, {5: 'VGALOG.BIN'}   # a resident copy would write here again
    m.int10(0x0003)
    m.com = None
    check(len(log) == n, 'still logging after /U')
    r = m.run_com(com, '/U', seg=0x4000)
    check(r.exit == ('exit', 1), 'second /U not refused: %s' % (r.exit,))


EXE_SRC = r"""
bits 16
org 0
        mov ax,0                        ; relocated: the load segment
        mov ds,ax
        mov dx,msg
        mov ah,9
        int 21h
        mov ah,62h                      ; shrink the program block, then allocate one above it
        int 21h
        mov es,bx
        mov bx,40h
        mov ah,4Ah
        int 21h
        jc fail
        mov bx,10h
        mov ah,48h
        int 21h
        jc fail
        mov ax,3521h                    ; hook INT 21h: our own AH=4Ch becomes AH=31h
        int 21h
        mov [old],bx
        mov [old+2],es
        mov dx,hook
        mov ax,2521h
        int 21h
        mov ax,4C00h
        int 21h
fail:   mov ax,4C02h
        int 21h
hook:   cmp ah,4Ch
        jne .c
        mov ah,31h
        mov dx,60h
.c:     jmp far [cs:old]
old     dd 0
msg     db 'MZ OK',13,10,'$'
"""


def build_exe(tmp):
    """A small MZ program (one relocation, stack after the image) built from EXE_SRC with nasm."""
    nasm = shutil.which(NASM)
    if not nasm:
        raise Skip('%s not found (--nasm)' % NASM)
    src = os.path.join(tmp, 'mz.asm')
    open(src, 'w').write(EXE_SRC)
    subprocess.run([nasm, '-f', 'bin', '-o', os.path.join(tmp, 'mz.bin'), src], check=True)
    img = open(os.path.join(tmp, 'mz.bin'), 'rb').read()
    total = 32 + len(img)
    hdr = struct.pack('<2s13H', b'MZ', total % 512, (total + 511) // 512, 1, 2, 0x10, 0xFFFF,
                      (len(img) + 15) // 16, 0x100, 0, 0, 0, 0x1C, 0) + struct.pack('<HH', 1, 0)
    return hdr.ljust(32, b'\0') + img


def t_dacdump(c):
    """DACDUMP.COM prints 3C2h, 3CCh and all 256 DAC entries it reads; the DAC model after POST is
    the reference, so the printed palette must equal it byte for byte."""
    com = c.tool('DACDUMP.COM')
    m = c.machine()
    r = m.run_com(com, '', name='DACDUMP.COM')
    check(r.exit == ('exit', 0), 'DACDUMP ended with %s, stdout %r' % (r.exit, bytes(r.stdout)[:120]))
    lines = bytes(r.stdout).replace(b'\r\n', b'\n').split(b'\n')
    check(lines[0].startswith(b'DACDUMP '), 'title %r' % lines[:1])
    check(re.fullmatch(rb'3C2h=[0-9A-F]{2} 3CCh=[0-9A-F]{2}', lines[1]), 'header %r' % lines[1])
    ents = lines[2:2 + 256]
    pat = re.compile(rb'[0-9A-F]{2}: [0-9A-F]{2} [0-9A-F]{2} [0-9A-F]{2}')
    check(len(ents) == 256 and all(pat.fullmatch(l) for l in ents),
          'entry lines malformed: %r' % [l for l in ents if not pat.fullmatch(l)][:3])
    got = bytes(int(l[4 + 3 * k:6 + 3 * k], 16) for l in ents for k in range(3))
    want = m.dac_bytes()
    check(got == want, 'palette differs from the DAC model, first at byte %s' %
          next((i for i in range(len(want)) if got[i] != want[i]), '?'))
    h = m.run_com(com, '/H', name='DACDUMP.COM')
    check(h.exit == ('exit', 0) and bytes(h.stdout).startswith(b'DACDUMP '),
          '/H ended with %s, %r' % (h.exit, bytes(h.stdout)[:60]))
    return '256 entries match the DAC model, header %r' % lines[1]


def t_s3alias(c):
    """S3ALIAS.COM: AH=00h AL=49h and 4Bh become VBE 4F02h 101h and 103h (VESA mode numbers, RBIL table
    00083), AL bit 7 becomes BX bit 15 (preserve display memory, RBIL table 04082), the caller's AX comes
    back; every other AH=00h call goes to the BIOS unchanged; a second install is refused; /U restores
    INT 10h. Expectations from VBE and the tool's own interface only, no BIOS mode numbering."""
    com = c.tool('S3ALIAS.COM')
    m = c.machine()
    runs = []
    run = m.run_com

    def logged(com_, tail, seg):
        r = run(com_, tail, seg=seg, name='S3ALIAS.COM')
        runs.append(('S3ALIAS %s' % tail).encode() + b' -> ' + repr(r.exit).encode() + b'\r\n' + bytes(r.stdout))
        open(os.path.join(c.logs, 'S3ALIAS.LOG'), 'wb').write(b'\r\n'.join(runs))
        return r
    r = logged(com, '/H', 0x3000)
    check(r.exit == ('exit', 0) and bytes(r.stdout).startswith(b'S3ALIAS ') and b'/U' in bytes(r.stdout),
          '/H: %s %r' % (r.exit, bytes(r.stdout)[:60]))
    r = logged(com, '/U', 0x3000)
    check(r.exit == ('exit', 1), '/U without an installed copy: %s' % (r.exit,))
    vec = m.mem(0x40, 4)
    r = logged(com, '', 0x2000)
    check(r.exit and r.exit[0] == 'tsr', 'install: %s' % (r.exit,))
    check(m.mem(0x40, 4) != vec, 'install: INT 10h not hooked')

    def vbe_mode():
        r = m.int10(0x4F03)
        return r['bx'] & 0x3FFF if r['ax'] == 0x004F else None
    for al, want in ((0x49, 0x101), (0x4B, 0x103)):
        r = m.int10(al)
        check(r['ax'] == al, 'AH=00h AL=%02Xh: AX=%04Xh back, expected the caller\'s %04Xh' % (al, r['ax'], al))
        got = vbe_mode()
        check(got == want, 'AH=00h AL=%02Xh: 4F03h gives %s, expected VBE %03Xh' % (al, got and '%03Xh' % got, want))
    # bit 7 (keep video memory) must reach the BIOS as BX bit 15: AL=C9h and 49h leave the first byte of
    # video memory as 4F02h 8101h and 0101h do (what the BIOS does with bit 15 is the BIOS's matter). The
    # marker is written through the A0000 window, as a program writes it (in a packed mode the model keeps
    # the window's bytes in plain RAM and copies them to vram when the window moves: Machine.sync)
    def after(call):
        m.int10(0x4F02, bx=0x0101)
        m.sync()
        m.mu.mem_write(0xA0000, b'\x5a')
        call()
        m.sync()
        return m.vram[0], vbe_mode()
    for al, bx in ((0xC9, 0x8101), (0x49, 0x0101), (0xCB, 0x8103), (0x4B, 0x0103)):
        got, want = after(lambda: m.int10(al)), after(lambda: m.int10(0x4F02, bx=bx))
        check(got == want, 'AH=00h AL=%02Xh: first byte %02Xh and mode %s, 4F02h %04Xh gives %02Xh and %s'
              % (al, got[0], got[1], bx, want[0], want[1]))
    m.int10(0x03)
    check(m.mem(0x449, 1)[0] == 0x03 and vbe_mode() == 0x03, 'mode 03h changed by S3ALIAS')
    r = logged(com, '', 0x4000)
    check(r.exit == ('exit', 1), 'second install not refused: %s' % (r.exit,))
    r = logged(com, '/U', 0x4000)
    check(r.exit == ('exit', 0), '/U failed: %s %r' % (r.exit, bytes(r.stdout)))
    check(m.mem(0x40, 4) == vec, '/U: INT 10h vector %s, expected %s' % (m.mem(0x40, 4).hex(), vec.hex()))
    return '49h -> 101h, 4Bh -> 103h, bit 7 -> bit 15, AX kept, /U restores INT 10h'


def ddc_edid():
    """A test EDID block 0 for the DdcMonitor: the header 00 FF FF FF FF FF FF 00, 119 bytes that differ
    from one another in a fixed pattern, and the last byte making the sum of the 128 bytes 00h (VESA
    EDID, RBIL table 00127). Not a real monitor's EDID: the tests only follow the bytes through."""
    edid = bytearray([0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00] + [(i * 37 + 11) & 0xFF for i in range(8, 127)])
    edid.append(-sum(edid) & 0xFF)
    return bytes(edid)


def t_ddcread(c):
    """DDCREAD.COM on a model with the serial port register MMFF20 (Machine.attach_ddc) and a DDC2
    monitor on its lines (DdcMonitor, ddc_edid): on the Trio64V+, V2 and UV+ models every pass gets ACK
    at A0h, 00h and A1h and prints the 128 bytes, the sum 00 and the header ok (MMIO: 1 as found, 2 SR0D
    bits 1-0 cleared and CR5C bits 1-0 set, 3 SR0D and SR1C bits 1-0 cleared, 4 and 5 one SR0D bit, 6
    to 8 CR5C bits 1-0 = 01b, 10b, 00b, #421; I/O port E8h: 9 as 2, 10 as 3; the model does not hold
    the clock with SR0D, so every pass reads); with no monitor every pass prints NACK at A0h and no
    EDID; on a board that connects the lines only while CR5C bits 1-0 = 11b (a test fixture, which
    starts with them clear) only passes 2, 4, 5 and 9 read it. DDCREAD leaves CR53, CR5C, SR0D, SR1C, CR38, CR39, the 3D4h index and
    MMFF20 as found. On the Trio32
    and Trio64 models (no MMFF20, the data books) it probes nothing and exits 1. Every expectation is
    the EDID the fixture holds, the EDID header and checksum (VESA) and MMFF20 as the data book
    defines it."""
    com = c.tool('DDCREAD.COM')
    h = c.machine().run_com(com, '/H', name='DDCREAD.COM')
    check(h.exit == ('exit', 0) and bytes(h.stdout).startswith(b'DDCREAD '),
          '/H ended with %s, %r' % (h.exit, bytes(h.stdout)[:60]))
    if not CHIPS[Machine.chip]['mmff20']:
        m = c.machine()
        r = m.run_com(com, '', name='DDCREAD.COM')
        c.save('DDCREAD', r)
        out = bytes(r.stdout).decode('latin1')
        check(r.exit == ('exit', 1) and 'no serial port register MMFF20' in out,
              'on %s: exit %s, output %r' % (Machine.chip, r.exit, out[-200:]))
        check(out.startswith('DDCREAD '), 'first line %r, expected the version line' % out[:60])
        return 'no MMFF20 on the %s: nothing probed, exit 1' % CHIPS[Machine.chip]['name']
    edid = ddc_edid()
    want = ''.join('  EDID %02X: %s\r\n' % (o, ' '.join('%02X' % b for b in edid[o:o + 16])) for o in range(0, 128, 16))
    res = []
    for name, mon, gate, edids in (('monitor', True, False, tuple(range(1, 11))), ('none', False, False, ()),
                                   ('gated', True, True, (2, 4, 5, 9))):
        m = c.machine()
        d = m.attach_ddc(DdcMonitor(edid) if mon else None, gate)
        cr = m.r['crtc']
        if gate:                        # the board's lines start disconnected (whatever POST left in CR5C)
            cr[0x5C] = cr.get(0x5C, 0) & ~3
        before = {k: cr.get(k, 0) for k in (0x38, 0x39, 0x53, 0x5C)}
        sq = m.r['seq']
        sbefore = {k: sq.get(k, 0) for k in (0x0D, 0x1C)}
        idx = m.r.get('ci')
        r = m.run_com(com, '', name='DDCREAD.COM')
        c.save('DDCREAD-' + name, r)
        out = bytes(r.stdout).decode('latin1')
        check(r.exit == ('exit', 0), '%s: exit %s' % (name, r.exit))
        check(out.startswith('DDCREAD '), '%s: first line %r, expected the version line' % (name, out[:60]))
        hdr = 'CR6F=%02X CR53=%02X CR5C=%02X SR0D=%02X SR1C=%02X\r\n' % (
            cr.get(0x6F, 0), before[0x53], before[0x5C], sbefore[0x0D], sbefore[0x1C])
        check(hdr in out, '%s: chip line without %r: %r' % (name, hdr, out[:200]))
        blocks = out.split('Pass ')[1:]
        check(len(blocks) == 10, '%s: %d passes, expected 10 (8 MMIO, 2 port E8h)' % (name, len(blocks)))
        for n, b in enumerate(blocks, 1):
            if n in edids:
                check('A0h=ACK 00h=ACK A1h=ACK' in b and want in b and 'EDID sum=00 header=ok' in b,
                      '%s pass %d: no EDID read:\n%s' % (name, n, b))
            else:
                check('A0h=NACK' in b and 'EDID 00:' not in b and 'no answer at A0h' in b,
                      '%s pass %d: expected NACK at A0h:\n%s' % (name, n, b))
        check('Summary: %d of 10 passes read an EDID' % len(edids) in out, '%s: summary: %r' % (name, out[-80:]))
        if mon:
            check(d.monitor.acks.count(0xA0) == len(edids) and d.monitor.acks.count(0xA1) == len(edids),
                  '%s: the monitor acknowledged %s, expected A0h and A1h %d times'
                  % (name, ' '.join('%02X' % a for a in d.monitor.acks), len(edids)))
        after = {k: cr.get(k, 0) for k in before}
        safter = {k: sq.get(k, 0) for k in sbefore}
        check(after == before and safter == sbefore and d.mmff20 == 0 and m.r.get('ci') == idx,
              '%s: left CR38/39/53/5C %s (found %s), SR0D/1C %s (found %s), MMFF20 %02X, 3D4h index %s (found %s)'
              % (name, after, before, safter, sbefore, d.mmff20, m.r.get('ci'), idx))
        res.append('%s %d EDID' % (name, len(edids)))
    return ', '.join(res)


def t_vbe_ddc(c):
    """(emulator only) VBE/DDC 4F15h with the emulator's MMFF20 and DDC2 monitor model (attach_ddc,
    DdcMonitor holding ddc_edid) on the Trio64V+, V2 and UV+ models: part C VBE-100 to VBE-103 and
    VBE-110 to VBE-113 (Trio64V+), VBE-121 to VBE-125 and VBE-127 (Trio64V2), the rows the emulator can
    judge. Fail bits (in the message): with the monitor attached, BL = 00h returns AX = 004Fh with BL
    bit 1 = 1 (DDC2; a BIOS whose BL = 00h does not return 004Fh offers no VBE/DDC: SKIP); BL = 01h with
    CX = DX = 0000h returns AX = 004Fh and the monitor's 128 bytes at ES:DI unchanged, nothing written
    before or after them, the monitor addressed as A0h and then A1h (VBE-103); without a monitor BL = 00h
    reports no DDC level (AX other than 004Fh, or BL bits 1-0 = 00b) and BL = 01h returns an AX other
    than 004Fh with the buffer as it was; after every call CX, DX, SI, DI, BP and ES (not outputs) as
    given, MMFF20's lines released (bits 1-0 = 11b, or bit 4 = 0; I2C: a free bus has both lines HIGH),
    CR53 and CR6F as found (an MMIO window left open would hide video memory, V+ 15.3.1). Not judged
    here (project design choices of part C, reported in the result only): the answer of VBE-84 without
    a monitor (AX = 004Fh, BX = 0000h) and the 3D4h index after the call. The Trio32 and Trio64 models
    have no MMFF20 (their boards' DDC lines through the General Output and Input Ports are not
    modelled): SKIP."""
    if not CHIPS[Machine.chip]['mmff20']:
        raise Skip('no serial port register MMFF20 on the %s model (DDC through the General Output and '
                   'Input Ports is not modelled)' % CHIPS[Machine.chip]['name'])
    edid = ddc_edid()
    buf, pad = 0x30000, 0x10
    res = []
    for mon in (True, False):
        m = c.machine()
        d = m.attach_ddc(DdcMonitor(edid) if mon else None)
        cr = m.r['crtc']
        found = {k: cr.get(k, 0) for k in (0x53, 0x6F)}
        ci = m.r['ci']
        name = 'monitor' if mon else 'none'
        calls = []

        def call(bl, cx, dx):
            m.mu.mem_write(buf, b'\x55' * (128 + 2 * pad))
            r = m.int10(0x4F15, bx=bl, cx=cx, dx=dx, es=buf >> 4, di=pad, si=0x2222, bp=0x3333)
            regs = dict(r, si=m._reg(UC_X86_REG_ESI) & 0xFFFF, di=m._reg(UC_X86_REG_EDI) & 0xFFFF)
            want = dict(cx=cx, dx=dx, si=0x2222, di=pad, bp=0x3333, es=buf >> 4)
            bad = ['%s=%04X' % (k.upper(), regs[k]) for k in want if regs[k] != want[k]]
            check(not bad, '%s, BL=%02Xh: %s changed (given %s)' % (
                name, bl, ' '.join(bad), ' '.join('%s=%04X' % (k.upper(), v) for k, v in want.items())))
            check(not d.mmff20 & 0x10 or d.mmff20 & 3 == 3,
                  '%s, BL=%02Xh: MMFF20 left at %02Xh, a line still driven low' % (name, bl, d.mmff20))
            now = {k: cr.get(k, 0) for k in found}
            check(now == found, '%s, BL=%02Xh: CR53/CR6F %s, found %s' % (
                name, bl, ' '.join('%02X' % v for v in now.values()), ' '.join('%02X' % v for v in found.values())))
            mem = bytes(m.mu.mem_read(buf, 128 + 2 * pad))
            check(mem[:pad] == b'\x55' * pad and mem[-pad:] == b'\x55' * pad,
                  '%s, BL=%02Xh: bytes written outside the 128 at ES:DI' % (name, bl))
            calls.append('BL=%02Xh AX=%04X BX=%04X' % (bl, regs['ax'], regs['bx']))
            return regs, mem[pad:pad + 128]
        r0, b0 = call(0, 0x1234, 0x5678)
        check(b0 == b'\x55' * 128, '%s, BL=00h: wrote to ES:DI' % name)
        if mon:
            if r0['ax'] != 0x004F:
                raise Skip('4F15h BL=00h returns AX=%04Xh with a DDC2 monitor attached: the BIOS offers '
                           'no VBE/DDC' % r0['ax'])
            check(r0['bx'] & 2, 'monitor, BL=00h: AX=004Fh BX=%04Xh, DDC2 (BL bit 1) not reported '
                  'although the monitor answers at A0h' % r0['bx'])
            d.monitor.acks.clear()
            r1, b1 = call(1, 0, 0)
            check(r1['ax'] == 0x004F, 'monitor, BL=01h: AX=%04Xh, expected 004Fh' % r1['ax'])
            check(b1 == edid, 'monitor, BL=01h: the 128 bytes at ES:DI differ from the monitor\'s, first at '
                  'offset %02Xh' % next((i for i in range(128) if b1[i] != edid[i]), 0))
            check(d.monitor.acks[:2] == [0xA0, 0xA1], 'monitor, BL=01h: the monitor was addressed as %s, '
                  'expected A0h, then A1h' % ' '.join('%02Xh' % a for a in d.monitor.acks))
        else:
            check(r0['ax'] != 0x004F or not r0['bx'] & 3,
                  'no monitor, BL=00h: AX=004Fh BX=%04Xh reports a DDC level with nothing on the lines' % r0['bx'])
            r1, b1 = call(1, 0, 0)
            check(r1['ax'] != 0x004F, 'no monitor, BL=01h: AX=004Fh with nothing on the lines')
            check(b1 == b'\x55' * 128, 'no monitor, BL=01h: the buffer at ES:DI was changed')
        res.append('%s: %s, 3D4h index %02Xh (found %02Xh)' % (name, ', '.join(calls), m.r['ci'], ci))
    return '; '.join(res)


def t_dos_exe(c):
    """The emulated DOS runs an MZ program: relocation, 62h/4Ah/48h with MCBs, and an INT 21h hook that
    sees the program's own AH=4Ch (how S3VBE20 and other TSR kits stay resident)."""
    with tempfile.TemporaryDirectory() as tmp:
        exe = build_exe(tmp)
    m = c.machine()
    r = m.run_exe(exe, '', seg=0x1000)
    check(bytes(r.stdout) == b'MZ OK\r\n', 'output %r (relocation or AH=09h)' % bytes(r.stdout))
    check(r.exit == ('tsr', 0, 0x60), 'ended with %s, expected the hook to turn AH=4Ch into AH=31h' % (r.exit,))
    check(m.mem(0x1000 * 16 - 16, 3) == b'M\x00\x10' and m.mem((0x1000 + 0x60) * 16, 1) == b'Z',
          'no MCB in front of the PSP, or the resident block not shrunk to 60h paragraphs with a free block after')
    seg = struct.unpack('<H', m.mem(0x86, 2))[0]
    check(seg == 0x1010, 'INT 21h vector %04X, expected the hook in the program (1010)' % seg)
    return 'MZ program ran, hooked INT 21h, stayed resident'


def t_vgatest(c):
    """VGATEST.EXE, the shipped EXE of standards/VGATEST2.ZIP (allowlisted public material, #200 F1), runs in
    the emulator with its IBM reference tables (.COL/.MON) on the disk: all
    18 tests with -f, error file OUT.TXT. Its lines must stay inside the two known groups: test 12's
    mode 10h lines on a ROM without the 8x14 font (accepted), and test 13's lines that are the model's
    (the 3C2h read, which the model keeps at 10h, the ISR1 bits and the retrace/interrupt counts: the model delivers no INT 8 and
    a tick read moves the virtual clock only 40 counts). The exit code is the number of tests with
    errors. Negative controls: with one INT 10h function a no-op (Machine.noop), tests 1 (AH=00h),
    5 (AH=06h) and 6 (AH=09h) each fail with per-mode "expected ..." lines, so the suite really drives
    the mode set, the scroll and the character write/read-back that bios-rules B00-5, B06-8 and B09-6
    cite. A run of 14 November 2026: our three ROM levels and the three stock BIOSes all pass
    except those lines."""
    zpath = os.path.join(SRC, 'standards', 'VGATEST2.ZIP')
    if not os.path.exists(zpath):
        raise Skip('%s not in this checkout (allowlisted material, tracked since 14 November 2026; '
                   'older checkouts do not have it)' % zpath)
    z = zipfile.ZipFile(zpath)
    exe = z.read('VGATEST.EXE')
    tables = {n: z.read(n) for n in z.namelist() if n.endswith(('.COL', '.MON'))}
    old_noop = Machine.noop
    m = Machine(c.rom, keys=[])         # POST runs here, not from the snapshot cache: Machine.noop below
    m.post()
    r = m.run_exe(exe, 'OUT.TXT -f', max_insn=8_000_000_000, files=tables)
    check(r.exit and r.exit[0] == 'exit', 'VGATEST did not run to its exit: %s' % (r.exit,))
    out = bytes(r.files.get('OUT.TXT', b'')).decode('latin1', 'replace')
    check(out.startswith('VGA Test file OUT.TXT'), 'no OUT.TXT or a wrong header: %r' % out[:60])
    sect, errs = None, {}
    for l in out.replace('\r', '').split('\n'):
        l = l.strip()
        if l.startswith('Test '):
            sect = int(l.split(':')[0].split()[1])
            errs[sect] = []
        elif l.startswith('There '):
            sect = None                     # the summary line ends the sections
        elif l and sect is not None:
            errs[sect].append(l)
    known12 = re.compile(r'Mode 10h, Dynamic State -- ')       # the 8x14 font missing in mode 10h
    known13 = (re.compile(r'Mode ..h, General -- Input Status 0: IBM=70h\s+Current=1.h'),
               re.compile(r'(Display Enable Not|Vertical Retrace) bit in ISR1 does not toggle'),
               re.compile(r'Expected vertical (retrace|interrupt) 35-40 times in 1/2 sec; got \d+\.'))
    bad = []
    for s, ls in errs.items():
        for l in ls:
            if s == 12 and known12.match(l):
                continue
            if s == 13 and any(p.match(l) for p in known13):
                continue
            bad.append('test %d: %s' % (s, l))
    check(not bad, 'VGATEST error lines outside the known groups:\n  ' + '\n  '.join(bad))
    check(r.exit[1] == len(errs), 'exit code %d, but %d tests have error lines' % (r.exit[1], len(errs)))
    for ah, t in ((0x00, '1'), (0x06, '5'), (0x09, '6')):
        Machine.noop = [{'ah': ah}]
        Machine.noop_hits = 0
        try:
            m = Machine(c.rom, keys=[])
            m.post()
            r = m.run_exe(exe, 'OUT.TXT -t%s -f' % t, max_insn=2_000_000_000, files=tables)
        finally:
            Machine.noop = old_noop
        out = bytes(r.files.get('OUT.TXT', b'')).decode('latin1', 'replace')
        check(Machine.noop_hits > 0 and re.search(r'Test\s+%s:' % t, out) and 'expected' in out,
              'no-op AH=%02Xh did not fail VGATEST test %s (hits %d): %r' % (ah, t, Machine.noop_hits, out[:120]))
    return '18 tests; error sections %s, known lines only; no-op AH=00h/06h/09h fail tests 1/5/6' % sorted(errs)


def t_vgalog_mem(c):
    """VGALOG /M keeps INT 10h calls in its ring buffer (text output skipped but counted, nested BIOS
    calls with their depth, registers in and out, SR10/SR11 and CR58-5A/6D after); /D writes them in call
    order plus the VGALOGC1 counter part at the end, and with
    no call yet it writes no file and says so. /D commits the file and resets the disk before it reports
    success; a program's mode sets (M7.COM) at the segment /D runs at next are in it.
    With another INT 10h hook after it (Windows in a DOS box)
    /D and the install check still find it, /U refuses."""
    com = c.tool('VGALOG.COM')
    m = c.machine()
    # AX=1130h BH=2 on this ROM without VGALOG: VGALOG must not change the result (a self-comparison)
    m0 = c.machine()
    for ax, kw in ((0x0003, {}), (0x0E41, dict(bx=7)), (0x4F02, dict(bx=0x0101)), (0x4F05, dict(bx=0, dx=2))):
        m0.int10(ax, **kw)                          # the calls before AX=1130h below
    f0 = m0.int10(0x1130, bx=0x0200)
    r = m.run_com(com, '/M', seg=0x2000)
    check(r.exit and r.exit[0] == 'tsr', 'VGALOG /M did not stay resident: %s' % (r.exit,))
    r0 = m.run_com(com, '/D', seg=0x4000)           # no call yet: no file, a message instead
    check(r0.exit == ('exit', 0) and 'VGALOG.BIN' not in r0.files
          and b'No events registered, not writing output file' in r0.stdout,
          '/D with no calls: exit %s, files %s, output %r' % (r0.exit, sorted(r0.files), r0.stdout[-80:]))
    calls = [(0x0003, {}), (0x0E41, dict(bx=7)), (0x4F02, dict(bx=0x0101)), (0x4F05, dict(bx=0, dx=2)),
             (0x1130, dict(bx=0x0200)), (0x0007, {}), (0x0003, {})]
    ret = {}
    for ax, kw in calls:
        res = m.int10(ax, **kw)
        ret[ax] = res
        check(res['flags'] & 0x200, 'AX=%04X returned with interrupts disabled' % ax)
        if ax == 0x4F02:                # what the record of this call must hold: the registers after it
            sr, cr = m.r['seq'], m.r['crtc']
            after = bytes([sr.get(0x10, 0), sr.get(0x11, 0), cr.get(0x58, 0), cr.get(0x59, 0), cr.get(0x5A, 0)])
        if ax == 0x0007:                # mono: the CRTC is at 3B4h now, VGALOG must follow MISC bit 0
            sr, cr = m.r['seq'], m.r['crtc']
            after7 = bytes([sr.get(0x10, 0), sr.get(0x11, 0), cr.get(0x58, 0), cr.get(0x59, 0), cr.get(0x5A, 0)])
    check(all(ret[0x1130][k] == f0[k] for k in ('es', 'bp', 'cx', 'dx')),
          'AX=1130h result changed by VGALOG: %s, without it %s' % (ret[0x1130], f0))
    rd = m.run_com(com, '/D', seg=0x4000)
    check(rd.exit == ('exit', 0), '/D ended with %s' % (rd.exit,))
    b = rd.files.get('VGALOG.BIN')
    check(b is not None and b[:8] == b'VGALOGM2', 'VGALOG.BIN has no memory-mode header')
    total, n, flags = struct.unpack_from('<IHH', b, 8)
    check(flags == 0, 'header flags %04X without /T' % flags)
    vgalog_info(c, m, bytes(b[16:48]), '/M')
    recs = [b[48 + 32 * i:80 + 32 * i] for i in range(n)]
    check(len(b) == 48 + 32 * n + 44, 'VGALOG.BIN is %d bytes for %d records' % (len(b), n))
    c1 = 48 + 32 * n
    check(b[c1:c1 + 8] == b'VGALOGC1', 'no text-call counter part after the %d records' % n)
    cntr = struct.unpack_from('<9I', b, c1 + 8)
    check(cntr[7] >= 1, "the counters missed the caller's AH=0Eh call: %s" % (list(cntr),))
    top = [struct.unpack_from('<H', x, 2)[0] for x in recs if x[23] == 0]
    check(top == [0x0003, 0x4F02, 0x4F05, 0x1130, 0x0007, 0x0003], 'calls at depth 0: %s (AH=0Eh must be skipped)'
          % ['%04X' % a for a in top])
    nested = [x for x in recs if x[23] > 0]
    # a BIOS may make INT 10h calls of its own inside a call (VGALOG records them with their depth);
    # which calls, if any, is the BIOS's choice: a nested record comes after a depth-0 record
    check(not recs or recs[0][23] == 0, 'the first record is nested (depth %d)' % (recs[0][23] if recs else 0))
    vendor_checks(c, 'vgalog_mem', nested=nested)
    r101 = next(x for x in recs if x[23] == 0 and struct.unpack_from('<HH', x, 2) == (0x4F02, 0x0101))
    check(struct.unpack_from('<H', r101, 14)[0] == 0x004F and r101[26:31] == after,
          '4F02 101h record: AX out, SR10/11 or CR58/59/5A wrong: %s (registers %s)' % (r101.hex(), after.hex()))
    r07 = [x for x in recs if x[23] == 0 and struct.unpack_from('<H', x, 2)[0] == 0x0007][0]
    check(r07[26:31] == after7, 'mode 07h record: SR10/11 or CR58/59/5A wrong (CRTC read at the colour '
          'address?): %s (registers %s)' % (r07[26:31].hex(), after7.hex()))
    check(m.r['crtc'].get(0x38) != 0x48 or m.r['seq'].get(8, 0) & 0x0F != 0x06,
          'S3 registers left unlocked (SR8 key %s)' % (m.r['seq'].get(8, 0) & 0x0F))  # key bits 3-0 only (#237)
    check('VGALOG.BIN' in rd.synced, '/D closed VGALOG.BIN without a commit (AH=68h) or disk reset (AH=0Dh): '
          'a reset right after it lost the file')
    # A program's own mode sets (M7.COM: AX=0007h, AX=0003h, INT 20h), loaded at the segment /D
    # runs at next, as DOS does: /D must run its own code there and log both calls
    rp = m.run_com(bytes.fromhex('b80700cd10b80300cd10cd20'), seg=0x4000, name='M7.COM')
    check(rp.exit == ('exit', 0), 'M7.COM ended with %s' % (rp.exit,))
    r7 = m.run_com(com, '/D', seg=0x4000)
    b7 = r7.files.get('VGALOG.BIN')
    check(r7.exit == ('exit', 0) and b7 is not None and b'ring buffer written' in r7.stdout,
          '/D after M7.COM: exit %s, files %s, output %r' % (r7.exit, sorted(r7.files), bytes(r7.stdout)[-80:]))
    n7 = struct.unpack_from('<H', b7, 12)[0]
    top7 = [struct.unpack_from('<H', b7, 50 + 32 * i)[0] for i in range(n7) if b7[48 + 32 * i + 23] == 0]
    check(top7[-2:] == [0x0007, 0x0003], 'M7.COM calls at depth 0 not last in VGALOG.BIN: %s'
          % ['%04X' % a for a in top7[-4:]])
    # Another program hooks INT 10h after VGALOG, as Windows 9x does in a DOS box: /D and the install
    # check find the resident copy through the MCB chain, /U (only as the last hook) refuses
    vec = m.mem(0x40, 4)
    m.mu.mem_write(0x0600, b'\xEA' + vec)              # 0060:0000 jmp far to VGALOG
    m.mu.mem_write(0x40, struct.pack('<HH', 0, 0x0060))
    rw = m.run_com(com, '/D', seg=0x4000)
    bw = rw.files.get('VGALOG.BIN')
    check(rw.exit == ('exit', 0) and bw is not None and bw[:8] == b'VGALOGM2',
          '/D behind another INT 10h hook: exit %s, output %r' % (rw.exit, bytes(rw.stdout)[-100:]))
    rt = m.run_com(com, '/M', seg=0x4000)
    check(rt.exit == ('exit', 1), 'second /M behind another hook not refused: %s' % (rt.exit,))
    rn = m.run_com(com, '/U', seg=0x4000)
    check(rn.exit == ('exit', 1), '/U behind another INT 10h hook not refused: %s' % (rn.exit,))
    m.mu.mem_write(0x40, vec)
    ru = m.run_com(com, '/U', seg=0x4000)
    check(ru.exit == ('exit', 0), '/U ended with %s' % (ru.exit,))
    rd2 = m.run_com(com, '/D', seg=0x4000)
    check(rd2.exit == ('exit', 1), '/D after /U not refused')
    c.save('VGALOGM', rd)
    return '%d calls, %d of them nested' % (n, len(nested))


def t_vgalog_xl(c):
    """VGALOG /M /XL installs with a 128 KB ring (4096 slots): the install message says 4096 and 128 KB,
    and /D writes more than 1024 records when more than 1024 calls were made (the default /M ring caps at
    1024). The ring starts at its own 16-aligned segment and spans two 64 KB segments with /XL, so the
    test logs 2600 calls - past slot 2048, where a 16-bit ring offset from the PSP used to wrap into the
    resident code and hang the machine (the /XL lockup on the card) - and checks a record from the
    second segment. /XL without a memory mode is refused with exit code 1."""
    com = c.tool('VGALOG.COM')
    m = c.machine()
    rx = m.run_com(com, '/XL', seg=0x2000)
    check(rx.exit == ('exit', 1), '/XL without /M not refused: %s' % (rx.exit,))
    r = m.run_com(com, '/M /XL', seg=0x2000)
    check(r.exit and r.exit[0] == 'tsr', 'VGALOG /M /XL did not stay resident: %s' % (r.exit,))
    check(b'4096' in r.stdout and b'128 KB' in r.stdout,
          '/XL install message without 4096/128 KB: %r' % bytes(r.stdout)[-120:])
    for i in range(2600):
        m.int10(0x0F00)                 # AH=0Fh: logged in memory mode, cheap
    rd = m.run_com(com, '/D', seg=0x4000)
    check(rd.exit == ('exit', 0), '/D ended with %s' % (rd.exit,))
    b = rd.files.get('VGALOG.BIN')
    check(b is not None and b[:8] == b'VGALOGM2', 'no memory-mode VGALOG.BIN after /M /XL')
    total, n, flags = struct.unpack_from('<IHH', b, 8)
    check(total == 2600 and n == 2600, '/XL ring did not keep all 2600 calls: total=%d n=%d' % (total, n))
    check(len(b) == 48 + 32 * n + 44, 'VGALOG.BIN is %d bytes for %d records' % (len(b), n))
    # record k = slot k (2600 < 4096, nothing wrapped yet): call number k, AX=0F00h; 2500 is in the
    # ring's second 64 KB segment
    bad = [k for k in (0, 1, 1000, 2047, 2048, 2500, 2599)
           if struct.unpack_from('<H', b, 48 + k * 32)[0] != k or
              struct.unpack_from('<H', b, 48 + k * 32 + 2)[0] != 0x0F00]
    check(not bad, 'records wrong (call number/AX) at slots %s' % bad)
    vgalog_info(c, m, bytes(b[16:48]), '/M /XL')
    ru = m.run_com(com, '/U', seg=0x4000)
    check(ru.exit == ('exit', 0), '/U ended with %s' % (ru.exit,))
    r = m.run_com(com, '/M', seg=0x2000)
    check(r.exit and r.exit[0] == 'tsr', 'VGALOG /M did not stay resident: %s' % (r.exit,))
    check(b'1024' in r.stdout and b'4096' not in r.stdout,
          'default /M install message: %r' % bytes(r.stdout)[-120:])
    for i in range(1500):
        m.int10(0x0F00)
    rd2 = m.run_com(com, '/D', seg=0x4000)
    b2 = rd2.files.get('VGALOG.BIN')
    total2, n2, _ = struct.unpack_from('<IHH', b2, 8)
    check(total2 == 1500 and n2 == 1024, 'default /M ring did not cap at 1024: total=%d n=%d' % (total2, n2))
    c.save('VGALOGXL', rd)
    return '/XL kept %d of %d calls, /M caps at %d' % (n, total, n2)


def t_vgalog_trace(c):
    """VGALOG /T traces the port accesses of the mode sets: every OUT the BIOS makes during AX=0003h and
    4F02h 101h is in the trace, in order and with its value (the model's own record of the OUTs as the
    reference), behind a marker that names the call's record; the reads are there (kind 1), polling loops
    take one event with repeats, other calls (AH=0Eh, 4F05h) are not traced, INT 1 is put back after each
    mode set and /U unloads."""
    com = c.tool('VGALOG.COM')
    m = c.machine()
    i1 = m.mem(4, 4)
    r = m.run_com(com, '/T', seg=0x2000)
    check(r.exit and r.exit[0] == 'tsr', 'VGALOG /T did not stay resident: %s' % (r.exit,))
    check(b'port trace' in bytes(r.stdout), '/T install message: %r' % bytes(r.stdout)[-120:])

    def want(port):
        return 0x3B0 <= port <= 0x3DF or 0xCF8 <= port <= 0xCFF or port & 0x3FD == 0x2E8
    seen = {}                           # call -> the BIOS's OUTs as (port, value, kind), not VGALOG's own
    cur = [None]

    def out(uc, port, size, val, ud):
        if cur[0] is None or uc.reg_read(UC_X86_REG_CS) == 0x2000:
            return
        ev = seen.setdefault(cur[0], [])
        if want(port):
            ev.append((port, val & 0xFF, 0))
        if size >= 2 and want(port + 1):
            ev.append((port + 1, (val >> 8) & 0xFF, 2))
    h = m.mu.hook_add(UC_HOOK_INSN, out, None, 1, 0, UC_X86_INS_OUT)
    calls = [(0x0003, {}), (0x0E41, dict(bx=7)), (0x4F02, dict(bx=0x0101)), (0x4F05, dict(bx=0, dx=1))]
    # VGALOG single-steps every call (INT 1 after each instruction, each REP iteration too), so 4F02's
    # clear of 4 MB takes more than the 50 million of --call-limit (stopped at VGALOG's trap handler);
    # 400 million passes with 4 MB
    limit = Machine.call_limit
    Machine.call_limit = max(limit, 400_000_000)
    try:
        for ax, kw in calls:
            cur[0] = ax
            res = m.int10(ax, **kw)
            check(not res['flags'] & 0x100, 'AX=%04X returned with the trap flag set' % ax)
            check(m.mem(4, 4) == i1, 'AX=%04X: INT 1 not put back after the call' % ax)
    finally:
        Machine.call_limit = limit
    cur[0] = None
    m.mu.hook_del(h)
    rd = m.run_com(com, '/D', seg=0x4000)
    check(rd.exit == ('exit', 0), '/D ended with %s' % (rd.exit,))
    b = rd.files.get('VGALOG.BIN')
    check(b is not None and b[:8] == b'VGALOGM2', 'VGALOG.BIN has no memory-mode header')
    total, n, flags = struct.unpack_from('<IHH', b, 8)
    check(flags == 1, 'header flags %04X with /T, expected 0001 (trace part follows)' % flags)
    vgalog_info(c, m, bytes(b[16:48]), '/T')
    recs = [b[48 + 32 * i:80 + 32 * i] for i in range(n)]
    t = 48 + 32 * n
    check(b[t:t + 8] == b'VGALOGT1', 'no trace part after the %d calls' % n)
    ttot, tn = struct.unpack_from('<II', b, t + 8)
    check(len(b) == t + 16 + 4 * tn + 44 and tn == ttot, 'trace part: %d events in total, %d in the file, %d bytes'
          % (ttot, tn, len(b) - t - 16))
    check(b[t + 16 + 4 * tn:t + 16 + 4 * tn + 8] == b'VGALOGC1', 'no counter part after the trace part')
    evs = [struct.unpack_from('<HBB', b, t + 16 + 4 * i) for i in range(tn)]
    # split at the markers: call number -> events (repeats expanded)
    bycall, num, reads, reps = {}, None, 0, 0
    for port, val, k in evs:
        if k & 3 == 3:
            num = port
            continue
        check(num is not None, 'trace events before the first marker')
        check(k >> 2 < 63, 'a repeat count saturated (%04X)' % port)
        reps += k >> 2
        if k & 3 == 1:
            reads += 1 + (k >> 2)
            continue
        bycall.setdefault(num, []).extend([(port, val, k & 3)] * (1 + (k >> 2)))
    marked = {struct.unpack_from('<H', x, 0)[0]: struct.unpack_from('<H', x, 2)[0] for x in recs}
    top = {struct.unpack_from('<H', x, 2)[0]: struct.unpack_from('<H', x, 0)[0] for x in recs if x[23] == 0}
    check(set(bycall) <= set(marked), 'markers name no logged call: %s' % sorted(set(bycall) - set(marked)))
    traced = sorted('%04X' % marked[k] for k in bycall if marked[k] in (0x0E41, 0x4F05))
    check(not traced, 'calls traced that are no mode set: %s' % traced)
    for ax in (0x0003, 0x4F02):
        # the call's own events and those of the calls the BIOS made from inside it, in program order
        got, on = [], False
        for port, val, k in evs:
            if k & 3 == 3:
                on = port == top[ax] or (on and port != top[ax] and marked.get(port) not in (0x0003, 0x4F02, 0x0E41, 0x4F05))
                continue
            if on and k & 3 != 1:
                got.extend([(port, val, k & 3)] * (1 + (k >> 2)))
        exp = seen.get(ax, [])
        first = next((i for i, (a, e) in enumerate(zip(got, exp)) if a != e), None)
        check(got == exp and exp, 'AX=%04X: %d OUT events traced, %d made by the BIOS; first difference at %s: '
              '%s / %s' % (ax, len(got), len(exp), first, got[first] if first is not None and first < len(got) else '-',
                           exp[first] if first is not None and first < len(exp) else '-'))
    ru = m.run_com(com, '/U', seg=0x4000)
    check(ru.exit == ('exit', 0), '/U ended with %s' % (ru.exit,))
    c.save('VGALOGT', rd)
    return '%d events: %d OUTs in 0003h, %d in 4F02h 101h, %d reads, %d repeats merged' % (
        tn, len(seen.get(0x0003, [])), len(seen.get(0x4F02, [])), reads, reps)


def vgalog_trace_part(b):
    """The records and the trace events of a VGALOG.BIN with a trace part: (records, [(port, value,
    kind byte)])."""
    n = struct.unpack_from('<H', b, 12)[0]
    recs = [b[48 + 32 * i:80 + 32 * i] for i in range(n)]
    t = 48 + 32 * n
    check(b[t:t + 8] == b'VGALOGT1', 'no trace part after the %d calls' % n)
    tn = struct.unpack_from('<I', b, t + 12)[0]
    return recs, [struct.unpack_from('<HBB', b, t + 16 + 4 * i) for i in range(tn)]


def t_vgalog_post(c):
    """VGALOG /P traces the program after its 4F02h: the program's own OUTs (CR6A through 3D4h/3D5h, the
    DAC index 3C8h) follow the 4F02h's events in the trace, also after an INT 21h; its next mode set ends
    it (OUTs after mode 03h are not traced), INT 1 is put back and the trap flag clear when the program
    ends; the trace stops by itself after 12288 new events and before an instruction that would switch
    to protected mode (0F 01h)."""
    com = c.tool('VGALOG.COM')
    m = c.machine()
    i1 = m.mem(4, 4)
    r = m.run_com(com, '/P', seg=0x2000)
    check(r.exit and r.exit[0] == 'tsr', 'VGALOG /P did not stay resident: %s' % (r.exit,))
    check(b'of the program after 4F02h' in bytes(r.stdout), '/P install message: %r' % bytes(r.stdout)[-140:])
    head = bytes.fromhex('b8024fbb0101cd10 90')            # AX=4F02h BX=0101h, INT 10h; NOP (runs untrapped)
    tail = bytes.fromhex('b80300cd10')                     # AX=0003h, INT 10h
    p1 = head + bytes.fromhex('bad403b86a01ef b86a02ef bac803b005ee b430cd21 bad403b86a03ef') + tail + \
        bytes.fromhex('bad403b86a04ef cd20')
    p2 = head + bytes.fromhex('b9c832bac803 88c8ee e2fb') + tail + bytes.fromhex('cd20')  # 13000 OUTs to 3C8h
    p3 = head + bytes.fromhex('bac803b007ee 0f01e0 b008ee') + tail + bytes.fromhex('cd20')  # SMSW AX between
    limit = 2_000_000_000
    res = []
    for name, prog in (('P1.COM', p1), ('P2.COM', p2), ('P3.COM', p3)):
        rp = m.run_com(prog, seg=0x5000, name=name, max_insn=limit)
        check(rp.exit == ('exit', 0), '%s ended with %s' % (name, rp.exit))
        check(m.mem(4, 4) == i1, '%s: INT 1 not put back after the program' % name)
        rd = m.run_com(com, '/D', seg=0x4000)
        check(rd.exit == ('exit', 0), '/D after %s ended with %s' % (name, rd.exit))
        b = rd.files.get('VGALOG.BIN')
        flags = struct.unpack_from('<H', b, 14)[0]
        check(flags == 5, 'header flags %04X with /P, expected 0005' % flags)
        recs, evs = vgalog_trace_part(b)
        num = {struct.unpack_from('<H', x, 2)[0]: struct.unpack_from('<H', x, 0)[0] for x in recs if x[23] == 0}
        # the events from the program's last 4F02h marker to the marker of its mode 03h
        start = max(i for i, e in enumerate(evs) if e[2] & 3 == 3 and e[0] == num[0x4F02])
        end = max(i for i, e in enumerate(evs) if e[2] & 3 == 3 and e[0] == num[0x0003])
        outs = [(p, v, k & 3) for p, v, k in evs[start + 1:end] if k & 3 in (0, 2) for _ in range(1 + (k >> 2))]
        after = [(p, v, k & 3) for p, v, k in evs[end + 1:] if k & 3 in (0, 2)]
        res.append((name, outs, after, evs, start))
    _, o1, a1, _, _ = res[0]
    want = [(0x3D4, 0x6A, 0), (0x3D5, 1, 2), (0x3D4, 0x6A, 0), (0x3D5, 2, 2), (0x3C8, 5, 0), (0x3D4, 0x6A, 0), (0x3D5, 3, 2)]
    check(o1[-len(want):] == want, 'P1: the program\'s OUTs after 4F02h not traced in order: %s' % o1[-10:])
    check(a1[-2:] != [(0x3D4, 0x6A, 0), (0x3D5, 4, 2)], 'P1: the OUT after mode 03h was traced')
    _, o2, _, _, _ = res[1]
    dac = [x for x in o2 if x[0] == 0x3C8]
    check(len(dac) > 1000 and len(dac) < 13000, 'P2: %d OUTs to 3C8h traced of 13000, expected the trace to stop '
          'after 12288 events' % len(dac))
    _, o3, _, _, _ = res[2]
    check(o3[-1:] == [(0x3C8, 7, 0)], 'P3: the trace did not stop before 0F 01h (the program\'s last OUTs '
          'traced: %s)' % o3[-4:])
    ru = m.run_com(com, '/U', seg=0x4000)
    check(ru.exit == ('exit', 0), '/U ended with %s' % (ru.exit,))
    return 'P1 %d OUTs, P2 %d of 13000 DAC OUTs before the stop, P3 stopped at 0F 01h' % (len(o1), len(dac))


def t_vgalog_win(c):
    """VGALOG /W hooks the window function: the WinFuncPtr a 4F01h returns points to VGALOG, a far call
    through it reaches the BIOS's routine (the bank 4F05h BH=1 then reads back is the one set) and
    returns to the caller with the stack as it was; the first 64 far calls are records (AX=4F05h, BX,
    DX, the return address, depth byte 80h), all are counted in the chip and ROM block with the BIOS's
    routine; the INT 10h calls before them stay in the ring, and after /U 4F01h returns the BIOS's own
    address again."""
    com = c.tool('VGALOG.COM')
    m = c.machine()
    rom = m.int10(0x4F01, cx=0x0101, es=0x3000, di=0)
    rof, rsg = struct.unpack('<HH', m.mem(0x3000C, 4))
    if rom['ax'] != 0x004F or not (rof or rsg):
        raise Skip('4F01h 101h gives no window function on this BIOS')
    r = m.run_com(com, '/W', seg=0x2000)
    check(r.exit and r.exit[0] == 'tsr', 'VGALOG /W did not stay resident: %s' % (r.exit,))
    check(b'window function hook' in bytes(r.stdout), '/W install message: %r' % bytes(r.stdout)[-120:])
    m.int10(0x4F02, bx=0x0101)
    m.int10(0x4F01, cx=0x0101, es=0x3000, di=0)
    off, seg = struct.unpack('<HH', m.mem(0x3000C, 4))
    check(seg == 0x2000 and (off, seg) != (rof, rsg), 'WinFuncPtr after 4F01h %04X:%04X, expected VGALOG '
          '(2000:xxxx; the BIOS gives %04X:%04X)' % (seg, off, rsg, rof))
    m.int10(0x4F01, cx=0x0101, es=0x3000, di=0x100)     # a second 4F01h: the same BIOS routine, hooked too
    check(m.mem(0x3010C, 4) == m.mem(0x3000C, 4), 'second 4F01h: WinFuncPtr %s, expected %s'
          % (m.mem(0x3010C, 4).hex(), m.mem(0x3000C, 4).hex()))
    m.mu.mem_write(0x7D10, b'\x9A' + struct.pack('<HH', off, seg) + b'\xF4')
    n = 70
    for i in range(n):
        bank = (i % 4) + 1
        m.mu.reg_write(UC_X86_REG_BX, 0)
        m.mu.reg_write(UC_X86_REG_DX, bank)
        m.mu.reg_write(UC_X86_REG_CS, 0)
        m.mu.reg_write(UC_X86_REG_SS, 0)
        m.mu.reg_write(UC_X86_REG_SP, 0x7000)
        m.mu.emu_start(0x7D10, 0x7D15, count=100000)
        ip, sp = m.mu.reg_read(UC_X86_REG_IP), m.mu.reg_read(UC_X86_REG_SP)
        check(ip == 0x7D15 and sp == 0x7000, 'far call %d did not return to the caller: IP %04X SP %04X' % (i, ip, sp))
        got = m.int10(0x4F05, bx=0x0100, dx=0xFFFF)
        check(got['ax'] == 0x004F and got['dx'] == bank, 'far call %d BX=0 DX=%d: 4F05h get AX=%04X DX=%04X'
              % (i, bank, got['ax'], got['dx']))
    rd = m.run_com(com, '/D', seg=0x4000)
    check(rd.exit == ('exit', 0), '/D ended with %s' % (rd.exit,))
    b = rd.files.get('VGALOG.BIN')
    check(b is not None and b[:8] == b'VGALOGM2', 'VGALOG.BIN has no memory-mode header')
    total, nrec, flags = struct.unpack_from('<IHH', b, 8)
    check(flags == 2, 'header flags %04X with /W, expected 0002' % flags)
    vgalog_info(c, m, bytes(b[16:48]), '/W', struct.pack('<IHH', n, rof, rsg))
    recs = [b[48 + 32 * i:80 + 32 * i] for i in range(nrec)]
    far = [x for x in recs if x[23] & 0x80]
    check(len(far) == 64, '%d far call records, expected the first 64 of %d' % (len(far), n))
    for i, x in enumerate(far):
        ax, bx, cx, dx, cs, ip = struct.unpack_from('<6H', x, 2)
        check((ax, bx, dx, cs, ip, x[23]) == (0x4F05, 0, (i % 4) + 1, 0, 0x7D15, 0x80) and not any(x[14:23])
              and not any(x[26:32]), 'far call record %d: %s' % (i, x.hex(' ')))
    top = [struct.unpack_from('<H', x, 2)[0] for x in recs if x[23] == 0]
    check(top[:3] == [0x4F02, 0x4F01, 0x4F01], 'INT 10h calls before the far calls: %s' % ['%04X' % a for a in top[:3]])
    ru = m.run_com(com, '/U', seg=0x4000)
    check(ru.exit == ('exit', 0), '/U ended with %s' % (ru.exit,))
    m.int10(0x4F01, cx=0x0101, es=0x3000, di=0)
    check(struct.unpack('<HH', m.mem(0x3000C, 4)) == (rof, rsg), 'after /U 4F01h WinFuncPtr is not the BIOS\'s')
    c.save('VGALOGW', rd)
    return '%d far calls through %04X:%04X, %d records' % (n, rsg, rof, len(far))


def t_vgaregs(c):
    """VGAREGS (DOS) and VGAREGSW (Win32, run on the same register model) write the same snapshot of SR, CR,
    GR and PCI, leave indexes and locks as found, and VGAREGSW /W logs register changes."""
    com, exe = c.tool('VGAREGS.COM'), c.tool('VGAREGSW.EXE')
    m = c.machine()
    m.int10(0x4F02, bx=0x0101)
    # SR8 by its key bits 3-0 only: bits 7-4 are reserved and read 40h on the 86C764X model
    # (T64-REG-1, #237), so a read-modify-write of SR8 latches them; the lock is the key
    key8 = lambda mm: mm.r['seq'].get(8, 0) & 0x0F
    before = (m.r['si'], m.r['gi'], m.r['ci'], m.r['crtc'].get(0x38), m.r['crtc'].get(0x39), key8(m))
    r = m.run_com(com, 'test label')
    check(r.exit == ('exit', 0), 'VGAREGS ended with %s' % (r.exit,))
    dos = r.files['VGAREGS.TXT'].decode('latin1').split('\r\n')
    r32 = m.run_pe32(exe, 'VGAREGSW.EXE test label')
    check(r32.exit == ('exit', 0), 'VGAREGSW ended with %s' % (r32.exit,))
    win = r32.files['VGAREGS.TXT'].decode('latin1').split('\r\n')
    check('VGAREGS.TXT' in r.synced and 'VGAREGS.TXT' in r32.synced, 'VGAREGS.TXT closed without a commit: '
          'DOS (AH=68h or AH=0Dh) %s, Win32 (FlushFileBuffers) %s' % ('VGAREGS.TXT' in r.synced, 'VGAREGS.TXT' in r32.synced))
    after = (m.r['si'], m.r['gi'], m.r['ci'], m.r['crtc'].get(0x38), m.r['crtc'].get(0x39), key8(m))
    check(before == after, 'indexes or locks changed: %s -> %s' % (before, after))
    check(dos[0].startswith('VGAREGS ') and dos[0].endswith('[test label] DOS') and win[0].endswith('[test label] Win32'),
          'header lines: %r %r' % (dos[0], win[0]))
    def rows(ls):                       # SR17 (the clock synthesizer test counter) runs: not compared
        out = [l for l in ls if l[:2] in ('SR', 'CR', 'GR') or l.startswith('PCI00:')]
        return [l[:6 + 3 * 7] + 'xx' + l[6 + 3 * 7 + 2:] if l.startswith('SR10:') else l for l in out]
    check(rows(dos) == rows(win) and len(rows(dos)) == 2 + 16 + 1 + 1, 'DOS and Win32 snapshots differ:\n%s\n%s'
          % ('\n'.join(rows(dos)), '\n'.join(rows(win))))
    sr, cr = dict(m.r['seq']), dict(m.r['crtc'])   # the values the model holds (the BIOS set them)
    want = ['SR10: %02X %02X' % (sr.get(0x10, 0), sr.get(0x11, 0)),
            'CR50: ' + ' '.join('%02X' % cr.get(0x50 + i, 0) for i in range(11))]
    check(all(w in '\n'.join(dos) for w in want), 'snapshot values (SR10/11, CR50-5A in 101h) not as the '
          'registers hold them: %s' % want)
    for snap in (dos, win):                     # CRC5, CRCA, CRCB: CR45, CR4A, CR4B on a Trio64 (#74)
        crc0 = [l for l in snap if l.startswith('CRC0:')][0].split()[1:]
        check([crc0[i] for i in (5, 10, 11)] == ['--'] * 3, 'CRC5, CRCA, CRCB read: %s' % crc0)

    def hook(ms):
        if ms == 300:
            m.r['seq'][0x10], m.r['seq'][0x11] = 0x41, 0x28
        if ms == 500:
            m.r['crtc'][0x54], m.r['crtc'][0x47] = 0x10, 0x05
    rw = m.run_pe32(exe, '"C:\\TOOLS\\VGAREGSW.EXE" /W 1 watch', sleep_hook=hook)
    text = rw.files['VGAREGS.TXT'].decode('latin1')
    ch = text[text.index('WATCH'):text.index('END OF WATCH')].split('\r\n')[1:-1]
    exp = ['+300 SR10 %02X->41' % sr.get(0x10, 0), '+300 SR11 %02X->28' % sr.get(0x11, 0),
           '+500 CR54 %02X->10' % cr.get(0x54, 0)]
    if Machine.chip in ('trio64', 'trio32'):    # CR80-CRFF mirror CR00-CR7F there: CRD4 is CR54; CRC7 (CR47,
        exp += ['+500 CRD4 %02X->10' % cr.get(0x54, 0)]  # the cursor) is ignored like CR47 (#74)
    exp = [e for e in exp if e[10:12] != e[14:16]]  # a register that already held the value: no line
    check(ch == exp, 'watch lines: %s, expected %s' % (ch, exp))
    rh = m.run_pe32(exe, 'VGAREGSW /?')
    check(b'/W n' in rh.stdout, 'VGAREGSW /? shows no parameter list')
    open(os.path.join(c.logs, 'VGAREGS.TXT'), 'wb').write(r.files['VGAREGS.TXT'] + r32.files['VGAREGS.TXT'] + rw.files['VGAREGS.TXT'])
    return 'DOS and Win32 snapshots equal, watch logs 3 changes'


# ---------------------------------------------------------------- emulator-only suites
# These change the equipment word, switch between the monochrome and the colour adapter addressing
# and feed the BIOS invalid input: harmless on the model, not something to do to the test machine.
# Expected values from the IBM PC AT and PS/2 BIOS interface (INT 10h) and the VBE 2.0 specification.

def vesa_listed(m, limit):
    """The 4F00h mode list, its first `limit` entries (up to the FFFFh end), in list order and with
    repeats; uses 3000:0000-01FF."""
    m.mu.mem_write(0x30000, b'VBE2' + bytes(508))
    m.int10(0x4F00, es=0x3000, di=0)
    loff, lseg = struct.unpack('<HH', m.mem(0x3000E, 4))
    out = []
    for k in range(limit):
        v = word(m, lseg * 16 + loff + 2 * k)
        if v == 0xFFFF:
            break
        out.append(v)
    return out


def ge_sampler(m):
    """Records the graphics engine commands of machine m (after POST, before run_com) per test of a
    DOS tool: at every INT 10h call, the count so far (m.ge_cmds) and the line the tool is writing.
    Calls made while no program runs are not recorded. Returns at(name): the commands written from the first call made while the line names that test
    (name after the 5-column category) to the first call made after it (or the end of the run), 0
    when no call was made in that test."""
    samples = []
    def rec(m, regs):
        if m.com is None:               # a call the test makes after the program ended
            return
        samples.append((bytes(m.com.stdout.rsplit(b'\r\n', 1)[-1][5:]), m.ge_cmds))
    vbe_fixture(m, rec)
    def at(name):
        key = name.encode('latin1')
        i = next((k for k, (l, _) in enumerate(samples) if l.startswith(key)), None)
        if i is None:
            return 0
        j = next((k for k in range(i, len(samples)) if not samples[k][0].startswith(key)), None)
        return (samples[j][1] if j is not None else m.ge_cmds) - samples[i][1]
    return at


def vbe_fixture(m, fn):
    """A test fixture on the INT 10h entry of machine m (after POST): fn(m, regs) sees each call
    (regs: 'ax', 'bx', 'cx', 'es', 'di') and returns None to let the BIOS run it, or a dict of
    registers ('ax' ...) to return at once with those set, as if the BIOS had done so."""
    seg, off = m.post_entry
    entry = seg * 16 + off
    def hit(uc, addr, size, ud):
        g = lambda n: uc.reg_read(n)
        regs = {'ax': g(UC_X86_REG_AX), 'bx': g(UC_X86_REG_BX), 'cx': g(UC_X86_REG_CX),
                'es': g(UC_X86_REG_ES), 'di': g(UC_X86_REG_DI)}
        ret = fn(m, regs)
        if ret is None:
            return
        for k, v in ret.items():
            uc.reg_write({'ax': UC_X86_REG_AX, 'bx': UC_X86_REG_BX}[k], v)
        ss, sp = g(UC_X86_REG_SS), g(UC_X86_REG_SP)
        ip, cs, fl = struct.unpack('<HHH', uc.mem_read(ss * 16 + sp, 6))
        uc.reg_write(UC_X86_REG_SP, (sp + 6) & 0xFFFF)
        uc.reg_write(UC_X86_REG_EFLAGS, (g(UC_X86_REG_EFLAGS) & ~0xFFFF) | fl)
        uc.reg_write(UC_X86_REG_CS, cs)
        uc.reg_write(UC_X86_REG_IP, ip)
    m.mu.hook_add(UC_HOOK_CODE, hit, None, entry, entry)
    m.mu.ctl_remove_cache(entry, entry + 1)


def vesa_supported(m):
    """The modes of the 4F00h list that 4F01h marks as supported; uses 3000:0000-05FF."""
    m.mu.mem_write(0x30000, b'VBE2' + bytes(508))
    m.int10(0x4F00, es=0x3000, di=0)
    loff, lseg = struct.unpack('<HH', m.mem(0x3000E, 4))
    out = []
    for k in range(120):
        v = word(m, lseg * 16 + loff + 2 * k)
        if v == 0xFFFF:
            break
        r = m.int10(0x4F01, cx=v, es=0x3000, di=0x400)
        if r['ax'] == 0x004F and m.mem(0x30400, 1)[0] & 1:
            out.append(v)
    return out


def vesa_fit(m, mode):
    """Why a VESA mode does or does not fit: 'WxHxBPP needs N KB (bytes per line x lines[ x 4 planes]),
    the BIOS reports M KB' from 4F01h and 4F00h's TotalMemory; uses 3000:0000-05FF. Also returns whether it
    fits and 4F01h's attributes (None when 4F01h does not know the mode)."""
    m.mu.mem_write(0x30000, b'VBE2' + bytes(508))
    m.int10(0x4F00, es=0x3000, di=0)
    mem = word(m, 0x30012) * 0x10000
    r = m.int10(0x4F01, cx=mode, es=0x3000, di=0x400)
    if r['ax'] != 0x004F:
        return False, None, '4F01h does not know %03Xh (AX=%04Xh)' % (mode, r['ax'])
    mi = m.mem(0x30400, 0x20)
    planes = 4 if mi[0x1B] == 3 else 1
    bpl, x, y, bpp = word(m, 0x30410), word(m, 0x30412), word(m, 0x30414), mi[0x19]
    need = bpl * y * planes
    return need <= mem, mi[0], '%03Xh, %dx%dx%d, needs %d KB (%d bytes x %d lines%s), the BIOS reports %d KB' % (
        mode, x, y, bpp, -(-need // 1024), bpl, y, ' x 4 planes' if planes == 4 else '', mem // 1024)


def refusal(m, mode, ax):
    """One line saying why 4F02h refused a VESA mode, for the test output: the return code, then the
    memory arithmetic (vesa_fit), then whether 4F01h marks the mode as not supported."""
    fit, attr, why = vesa_fit(m, mode)
    if attr is None:
        return '4F02h refused %03Xh with AX=%04Xh: %s' % (mode, ax, why)
    cause = 'too large for the memory' if not fit else 'not for lack of memory'
    mark = '4F01h marks it not supported' if not attr & 1 else '4F01h marks it supported'
    return '4F02h refused %s with AX=%04Xh: %s; %s (attributes %02Xh)' % (why, ax, cause, mark, attr)


def vbe_version(m):
    """The VBE version 4F00h reports (0 when it fails); uses 3000:0000-01FF."""
    m.mu.mem_write(0x30000, b'VBE2' + bytes(508))
    r = m.int10(0x4F00, es=0x3000, di=0)
    return word(m, 0x30004) if r['ax'] == 0x004F else 0


def int10x(m, ax, bx=0, cx=0, dx=0, si=0, di=0, bp=0, es=0, std=False):
    """INT 10h like Machine.int10, optionally with DF set by the caller; returns all 16-bit registers."""
    mu = m.mu
    mu.mem_write(0x7D00, (b'\xFD' if std else b'\xFC') + b'\xCD\x10\xF4')
    for reg, v in ((UC_X86_REG_AX, ax), (UC_X86_REG_BX, bx), (UC_X86_REG_CX, cx), (UC_X86_REG_DX, dx),
                   (UC_X86_REG_SI, si), (UC_X86_REG_DI, di), (UC_X86_REG_BP, bp)):
        mu.reg_write(reg, v)
    for reg, v in ((UC_X86_REG_CS, 0), (UC_X86_REG_SS, 0), (UC_X86_REG_SP, 0x7000), (UC_X86_REG_DS, 0),
                   (UC_X86_REG_ES, es), (UC_X86_REG_EFLAGS, 0x202)):
        mu.reg_write(reg, v)
    mu.emu_start(0x7D00, 0x7D03, count=Machine.call_limit)
    if mu.reg_read(UC_X86_REG_IP) != 0x7D03:
        raise AssertionError(budget_msg('INT 10h AX=%04X' % ax, Machine.call_limit, '--call-limit',
                                        '%04X:%04X' % (mu.reg_read(UC_X86_REG_CS), mu.reg_read(UC_X86_REG_IP))))
    return {k: mu.reg_read(r) for k, r in (('ax', UC_X86_REG_AX), ('bx', UC_X86_REG_BX), ('cx', UC_X86_REG_CX),
                                            ('dx', UC_X86_REG_DX), ('si', UC_X86_REG_SI), ('di', UC_X86_REG_DI),
                                            ('bp', UC_X86_REG_BP), ('es', UC_X86_REG_ES))}


def word(m, a):
    return struct.unpack('<H', m.mem(a, 2))[0]


def vga_state(m):
    """Standard VGA registers, BIOS data area, video memory and DAC (to see that nothing changed)."""
    r = m.r
    return (r['misc'], tuple(r['seq'].get(i, 0) for i in range(5)), tuple(r['crtc'].get(i, 0) for i in range(0x19)),
            tuple(r['gc'].get(i, 0) for i in range(9)), tuple(r['atc'].get(i, 0) for i in range(0x15)),
            m.mem(0x400, 0x100), m.mem(0xA0000, 0x20000), tuple(bytes(p) for p in m.planes), tuple(map(tuple, m.dac)))


def text_pattern(r, c):
    return ((7 * c + 13 * r) & 0xFF) | ((((5 * c + 11 * r) & 0x7F) | 0) << 8)


def t_mono(c):
    """Monochrome addressing (mode 07h at B000, CRTC at 3B4h, mode 0Fh) and the equipment word."""
    m = c.machine()
    fails = []

    def chk(cond, what):
        if not cond:
            fails.append(what)

    def setequip(bits):
        m.mu.mem_write(0x410, struct.pack('<H', (word(m, 0x410) & ~0x30) | bits))
    # 1. mode 07h from colour, mode 03h back: CRTC port, MISC bit 0, equipment bits 4-5 (IBM VGA BIOS:
    #    30h for the monochrome modes, 20h for 80-column colour), geometry
    for eq in (0x20, 0x30):
        setequip(eq)
        m.int10(0x07)
        chk(word(m, 0x463) == 0x3B4 and m.r['misc'] & 1 == 0, 'mode 07h (equipment %02X): CRTC %04X MISC %02X'
            % (eq, word(m, 0x463), m.r['misc']))
        chk(word(m, 0x410) & 0x30 == 0x30, 'mode 07h: equipment video bits %02X, expected 30h' % (word(m, 0x410) & 0x30))
        chk((m.mem(0x449, 1)[0], m.mem(0x44A, 1)[0], m.mem(0x484, 1)[0], m.mem(0x485, 1)[0]) == (7, 80, 24, 16),
            'mode 07h: BDA mode/columns/rows/height %s' % m.mem(0x449, 1).hex())
        m.int10(0x03)
        chk(word(m, 0x463) == 0x3D4 and m.r['misc'] & 1 == 1 and word(m, 0x410) & 0x30 == 0x20,
            'mode 03h after 07h: CRTC %04X MISC %02X equipment %02X' % (word(m, 0x463), m.r['misc'], word(m, 0x410) & 0x30))
    # 2. text in mode 07h: B000, cursor in the 3B4h CRTC
    m.int10(0x07)
    m.mu.mem_write(0xB0000, b''.join(struct.pack('<H', text_pattern(r, k)) for r in range(25) for k in range(80)))
    m.int10(0x0200, bx=0, dx=0x0102)
    m.int10(0x0951, bx=0x0070, cx=3)
    chk(m.mem(0xB0000 + (80 + 2) * 2, 6) == b'\x51\x70' * 3, 'mode 07h AH=09h: B000 cells %s' % m.mem(0xB0000 + 164, 6).hex())
    cr = m.r['crtc']
    chk((cr.get(0x0E, 0) << 8 | cr.get(0x0F, 0)) == 80 + 2, 'mode 07h cursor in CR0E/CR0F (3B4h): %04X'
        % (cr.get(0x0E, 0) << 8 | cr.get(0x0F, 0)))
    r = m.int10(0x0800, bx=0)
    chk(r['ax'] == 0x7051, 'mode 07h AH=08h: %04X' % r['ax'])
    m.int10(0x0E5A, bx=0)
    chk(m.mem(0xB0000 + (80 + 2) * 2, 2) == b'\x5A\x70', 'mode 07h AH=0Eh did not write at the cursor')
    # scroll up 2 in a window, down 1 full screen: every cell against the pattern
    m.mu.mem_write(0xB0000, b''.join(struct.pack('<H', text_pattern(r, k)) for r in range(25) for k in range(80)))
    m.int10(0x0602, bx=0x0700, cx=0x0305, dx=0x0A14)
    exp = [[text_pattern(r, k) for k in range(80)] for r in range(25)]
    for r in range(3, 11):
        for k in range(5, 21):
            exp[r][k] = text_pattern(r + 2, k) if r <= 8 else 0x0720
    m.int10(0x0701, bx=0x0F00, cx=0, dx=0x184F)
    exp = [[0x0F20] * 80] + exp[:24]
    got = struct.unpack('<2000H', m.mem(0xB0000, 4000))
    bad = [(r, k) for r in range(25) for k in range(80) if got[r * 80 + k] != exp[r][k]]
    chk(not bad, 'mode 07h AH=06h/07h: %d cells differ, first %s' % (len(bad), bad[:3]))
    # 3. 350 lines: 14-line characters (IBM: AH=12h BL=30h AL=1 then the mode set)
    m.int10(0x1201, bx=0x30)
    m.int10(0x07)
    chk(m.mem(0x485, 1)[0] == 14 and m.mem(0x484, 1)[0] == 24, 'mode 07h at 350 lines: height %d rows %d'
        % (m.mem(0x485, 1)[0], m.mem(0x484, 1)[0] + 1))
    m.int10(0x1202, bx=0x30)
    # 4. mode 0Fh (640x350 monochrome graphics, planes 0 and 2): pixel values 0, 1, 4, 5 read back,
    #    a character reads back, CRTC at 3B4h
    m.int10(0x0F)
    chk(word(m, 0x463) == 0x3B4 and word(m, 0x410) & 0x30 == 0x30, 'mode 0Fh: CRTC %04X equipment %02X'
        % (word(m, 0x463), word(m, 0x410) & 0x30))
    for k, v in enumerate((0, 1, 4, 5, 1, 0)):
        m.int10(0x0C00 | v, bx=0, cx=100 + k * 37, dx=50 + k * 41)
        r = m.int10(0x0D00, bx=0, cx=100 + k * 37, dx=50 + k * 41)
        chk(r['ax'] & 0xFF == v, 'mode 0Fh AH=0Ch/0Dh pixel %d: read %d' % (v, r['ax'] & 0xFF))
    m.int10(0x0200, bx=0, dx=0x0304)
    m.int10(0x0941, bx=0x0001, cx=1)
    r = m.int10(0x0800, bx=0)
    chk(r['ax'] & 0xFF == 0x41, "mode 0Fh AH=09h/08h: read %02X, expected 'A'" % (r['ax'] & 0xFF))
    m.int10(0x0601, bx=0, cx=0, dx=0x184F)       # up one row: the 'A' is now in row 2
    m.int10(0x0200, bx=0, dx=0x0204)
    r = m.int10(0x0800, bx=0)
    chk(r['ax'] & 0xFF == 0x41, "mode 0Fh AH=06h: 'A' not one row up (read %02X)" % (r['ax'] & 0xFF))
    # 5. display combination code: each pair of the BIOS's DCC table (save pointer table, secondary
    #    table, DCC table; 4-byte header, then 2 bytes an entry: the alternate, then the active display)
    #    set with AX=1A01h reads back with AX=1A00h as the same pair: BX in either order (the BIOS, as
    #    IBM's, gives the display that matches the current mono/colour addressing as the active one), and
    #    BDA 48Ah holds the index of that table entry (IBM PS/2)
    sp = struct.unpack('<HH', m.mem(0x4A8, 4))
    sec = struct.unpack('<HH', m.mem(sp[1] * 16 + sp[0] + 16, 4))
    pairs = []
    if sec != (0, 0):
        dcc = struct.unpack('<HH', m.mem(sec[1] * 16 + sec[0] + 2, 4))
        t = m.mem(dcc[1] * 16 + dcc[0], 4 + 2 * 16)
        pairs = [(t[5 + 2 * k], t[4 + 2 * k]) for k in range(min(t[0], 16))]    # (active, alternate)
    chk(pairs, 'no DCC table found through 0040:00A8')
    for k, (a, b) in enumerate(pairs):
        r1 = m.int10(0x1A01, bx=(b << 8) | a)
        r2 = m.int10(0x1A00)
        chk(r1['ax'] & 0xFF == 0x1A and r2['bx'] in ((b << 8) | a, (a << 8) | b) and pairs.index((a, b)) ==
            m.mem(0x48A, 1)[0], 'AX=1A01h BX=%04X: read back %04X, index %d (expected %d)'
            % ((b << 8) | a, r2['bx'], m.mem(0x48A, 1)[0], k))
    m.int10(0x1A01, bx=0x0008)
    # 6. mono and colour modes in turn: every switch leaves the BIOS data and MISC consistent
    for mode in (0x07, 0x12, 0x0F, 0x03, 0x07, 0x07, 0x01, 0x0F, 0x13, 0x07):
        m.int10(mode)
        mono = mode in (0x07, 0x0F)
        chk(m.mem(0x449, 1)[0] == mode and word(m, 0x463) == (0x3B4 if mono else 0x3D4) and
            (m.r['misc'] & 1) == (0 if mono else 1) and word(m, 0x410) & 0x30 == (0x30 if mono else 0x20),
            'mode %02X in the sequence: BDA %02X, CRTC %04X, MISC %02X, equipment %02X'
            % (mode, m.mem(0x449, 1)[0], word(m, 0x463), m.r['misc'], word(m, 0x410) & 0x30))
    m.int10(0x03)
    check(not fails, '%d of the checks failed:\n    ' % len(fails) + '\n    '.join(fails))
    return 'mode 07h/0Fh, equipment word, %d DCC pairs' % len(pairs)


def t_display_switch(c):
    """AH=12h BL=35h display switch (emulator only: on the card AL=02h turns the video off). IBM: AL=02h
    switches the active video off and saves its state in the 128-byte buffer at ES:DX, AL = 12h when
    supported."""
    m = c.machine()
    m.int10(0x03)
    m.mu.mem_write(0x30000, b'\x55' * 128)
    r = m.int10(0x1202, bx=0x35, es=0x3000, dx=0)
    check(r['ax'] & 0xFF == 0x12, 'AX=1202h BL=35h: AL=%02X, expected 12h (supported)' % (r['ax'] & 0xFF))
    check(m.mem(0x30000, 128) != b'\x55' * 128, 'AX=1202h BL=35h: nothing saved in the switch state buffer')
    m.int10(0x1203, bx=0x35, es=0x3000, dx=0)
    m.int10(0x03)
    return 'AL=02h: AL=12h, state saved'


def t_v2_writes(c):
    """Trio64V2 datasheet rules about writes, which only the model can see (docs-s3/chip-rules.md):
    V2-REG-5: the BIOS writes 00h to CR26 on each mode set, with A5h in CR39 first ('Synchronization 2',
    section 4.2), and CR23 must be 00h when CR26 is written: CR23 is set to 5Ah before each mode set (a
    driver may leave it set after vertical interpolation, section 3.2.2), so the BIOS has to clear it
    first; V2-REG-6: CR40 bit 0 and CR66 bit 0 change only with the screen off (SR01 bit 5) or in
    vertical retrace (section 4.1). Checked for VGA modes 03h, 12h, 13h and the VESA modes 101h, 111h
    and 112h; a VESA mode 4F02h refuses (112h with 1 MB: it needs 1.2 MB) is skipped and named. Only on
    the Trio64V2 model (--chip 775)."""
    if Machine.chip != 'v2':
        raise Skip('Trio64V2 rules (--chip 775)')
    m = c.machine()
    errs = []
    sets = [('03h', lambda: m.int10(0x03)), ('12h', lambda: m.int10(0x12)), ('13h', lambda: m.int10(0x13)),
            ('101h', lambda: m.int10(0x4F02, bx=0x101)), ('111h', lambda: m.int10(0x4F02, bx=0x111)),
            ('112h', lambda: m.int10(0x4F02, bx=0x112))]
    skipped = []
    for name, fn in sets:
        m.r['crtc'][0x23] = 0x5A                # as a driver may leave it (vertical interpolation)
        m.wlog = []
        res = fn()
        log, m.wlog = m.wlog, None
        if name.endswith('h') and len(name) == 4 and res['ax'] != 0x004F:
            skipped.append(refusal(m, int(name[:-1], 16), res['ax']))   # 112h with 1 MB: needs 1200 KB
            continue
        if not any(reg == 'CR' and i == 0x26 and v == 0 and cr39 == 0xA5
                   for reg, i, v, old, sr01, vr, cr39 in log):
            errs.append('%s: no CR26 = 00h with CR39 = A5h (V2-REG-5)' % name)
        cr23 = 0x5A
        for reg, i, v, old, sr01, vr, cr39 in log:
            if reg == 'CR' and i == 0x23 and cr39 == 0xA5:
                cr23 = v
            elif reg == 'CR' and i == 0x26 and cr23:
                errs.append('%s: CR26 written with CR23 = %02Xh (V2-REG-5)' % (name, cr23))
                break
        for reg, i, v, old, sr01, vr, cr39 in log:
            if reg == 'CR' and i in (0x40, 0x66) and (v ^ old) & 1 and not sr01 & 0x20 and not vr:
                errs.append('%s: CR%02X bit 0 %d->%d with the screen on outside retrace (V2-REG-6)'
                            % (name, i, old & 1, v & 1))
    m.int10(0x03)
    check(not errs, '%d: %s' % (len(errs), '; '.join(errs[:8])))
    return '%d mode sets%s' % (len(sets) - len(skipped), ''.join('; skipped: ' + t for t in skipped))


def t_engine_init(c):
    """ENG-1 (docs-s3/chip-rules.md): the power-on values of BEE8h index D and E are undefined, so software
    writes both before the first graphics engine command (Trio64UV+ update ER010-B item 4, about the
    Trio64V+ data book; Trio64V2 section 4.1). Through POST, mode 03h and the VESA modes 101h, 103h,
    105h, 111h, 112h: when the BIOS issues an engine command (9AE8h), BEE8h index D and E were written
    before the first one. Trio64V+, Trio64UV+ and Trio64V2 models; skipped when the BIOS uses no engine."""
    if Machine.chip not in ('vplus', 'uvplus', 'v2'):
        raise Skip('Trio64V+ family rule (--chip 765, 767 or 775)')
    m = c.machine()
    m.int10(0x03)
    for mode in (0x101, 0x103, 0x105, 0x111, 0x112):
        m.int10(0x4F02, bx=mode)
    m.int10(0x03)
    if not m.ge_cmds:
        raise Skip('the BIOS issues no graphics engine command')
    missing = {0xD, 0xE} - m.ge_first
    check(not missing, 'first engine command without BEE8h index %s written before (ENG-1)'
          % ' and '.join('%X' % i for i in sorted(missing)))
    return '%d engine commands, BEE8h D and E written first' % m.ge_cmds


def t_csel2(c):
    """Clock select 2 (MISC bits 3-2 = 10b) has no defined clock source: frame() returns all None for it
    (VALIDATE's predict answers AX=0 "unknown" there, src/tools/validate/validate.asm) and the retrace
    bit of 3DAh never asserts - the model does not invent a frame rate where the clock is unknown.
    With a defined clock (mode 03h's clock select) the retrace bit does assert while 3DAh is polled."""
    m = c.machine()
    m.int10(0x03)
    f0 = m.frame()
    check(f0[0] is not None, 'mode 03h: frame() has no clock source: %r' % (f0,))
    check(any(m._in(None, 0x3DA, 1, None) & 0x08 for _ in range(3000)),
          'mode 03h: the retrace bit never asserted while polling 3DAh')
    misc0 = m.r['misc']
    m.r['misc'] = (misc0 & ~0x0C) | 0x08                     # clock select 2
    m._frame_cache = None                                   # a 3C2h write would clear it (_out)
    check(m.frame() == (None, None, None, None),
          'csel 2: frame() %r, expected (None, None, None, None)' % (m.frame(),))
    st = [m._in(None, 0x3DA, 1, None) for _ in range(3000)]
    check(not any(v & 0x08 for v in st), 'csel 2: the retrace bit asserted in 3DAh reads')
    m.r['misc'] = misc0                                     # back to the mode's clock select
    m._frame_cache = None
    check(m.frame() == f0, 'csel back: frame() %r, expected %r' % (m.frame(), f0))
    return 'csel 2: frame() all None, no retrace; csel %d %.1f Hz with retrace' % ((misc0 >> 2) & 3, f0[0])


def t_v2_subsys(c):
    """V2-PCI-1 (docs-s3/chip-rules.md): on the Trio64V2, CR37 bit 2 powers up 1, and while it is 1 a PCI
    config read of 2Ch makes the chip return the ROM bytes C000:0040-0043 itself, not CR81-CR84; the
    video BIOS copies C0040-C0043 to CR81-CR84 and clears the bit during POST, and from then on 2Ch
    returns the latched CR81-CR84. Model check on a fresh machine (pre-POST): CR37 bit 2 is set and an
    INT 1A B10A read of 2Ch returns the ROM bytes even with CR81-CR84 changed; with the bit cleared,
    2Ch is CR81-CR84; after POST the ROM has made the copy and cleared the bit.
    Trio64V2 model only (--chip 775)."""
    if Machine.chip != 'v2':
        raise Skip('Trio64V2 PCI rule V2-PCI-1 (--chip 775)')
    rom = c.rom
    want_rom = struct.unpack('<I', rom[0x40:0x44])[0]
    m = Machine(rom)                                    # no POST: the power-up state
    check(m.r['crtc'].get(0x37, 0) & 0x04,
          'pre-POST CR37 = %02Xh, bit 2 must power up 1 (V2-PCI-1)' % m.r['crtc'].get(0x37, 0))
    for i, v in enumerate((0x11, 0x22, 0x33, 0x44)):
        m.r['crtc'][0x81 + i] = v                       # CR81-CR84 differ from the ROM bytes
    m.mu.reg_write(UC_X86_REG_AX, 0xB10A)               # PCI BIOS: read config dword at DI
    m.mu.reg_write(UC_X86_REG_DI, 0x2C)
    m._intr(m.mu, 0x1A, None)
    ecx = m.mu.reg_read(UC_X86_REG_ECX)
    check(ecx == want_rom,
          'pre-POST INT 1A B10A 2Ch: ECX = %08X, expected the ROM bytes C000:0040-0043 = %08X (V2-PCI-1)'
          % (ecx, want_rom))
    m.r['crtc'][0x37] &= ~0x04                          # as the video BIOS clears it
    check(m._pci_cfg(0x2C) == 0x44332211,
          'PCI 2Ch with CR37 bit 2 = 0: %08X, expected CR81-CR84 = 44332211h (V2-PCI-1)' % m._pci_cfg(0x2C))
    m.post()
    check(not m.r['crtc'].get(0x37, 0) & 0x04,
          'POST left CR37 bit 2 set: %02Xh (the BIOS must clear it, V2-PCI-1)' % m.r['crtc'].get(0x37, 0))
    cr = bytes(m.r['crtc'].get(0x81 + i, 0) for i in range(4))
    check(m._pci_cfg(0x2C) == struct.unpack('<I', cr)[0],
          'post-POST PCI 2Ch = %08X, CR81-CR84 = %s' % (m._pci_cfg(0x2C), cr.hex()))
    check(cr == rom[0x40:0x44],
          'POST copied %s to CR81-CR84, ROM C0040-C0043 = %s' % (cr.hex(), rom[0x40:0x44].hex()))
    return 'pre-POST 2Ch = ROM 40h-43h %s, post-POST = CR81-CR84 %s' % (rom[0x40:0x44].hex(), cr.hex())


def t_sr8_readback(c):
    """T64-REG-1 / #237: on the 86C764X, SR8 bits 7-4 are reserved and do not read back as written
    (06h written reads 46h); the lock key, bits 3-0, reads back as written. The Trio64 model returns
    bits 3-0 as written and bits 7-4 as the card shows them (the observation is from the 764X,
    CR2F 20h, and is applied to the whole trio64 model; a 764P card run can confirm the other CR2F).
    The lock check uses bits 3-0 only, so the lock itself is unaffected (test sr8_lock).
    Trio64 model only (--chip 764, 764x or 764p)."""
    if Machine.chip != 'trio64':
        raise Skip('Trio64 SR8 readback (--chip 764, 764x or 764p)')
    m = c.machine()

    def sr8(v):                                         # write SR8 = v, read it back at 3C5h
        m.r['si'] = 8
        m._out(None, 0x3C5, 1, v, None)
        return m._in(None, 0x3C5, 1, None)

    for v in (0x00, 0x02, 0x06, 0x46, 0xA6, 0xFF):
        rb = sr8(v)
        check(rb & 0x0F == v & 0x0F and rb & 0xF0 == 0x40,
              'SR8 %02Xh reads %02Xh: bits 3-0 must read as written, bits 7-4 as 40h (#237)' % (v, rb))
    check(sr8(0x06) == 0x46, 'SR8 06h reads 46h on the 86C764X (#237)')
    return 'SR8: key bits 3-0 as written, bits 7-4 = 40h (06h -> 46h, #237)'


def t_sr8_lock(c):
    """REG-4: while SR8 does not hold the unlock code xxxx0110b (06h), writes to the extended
    sequencer registers (SR9 and above) are ignored - on every chip model, the Trio64V2 included
    (CLK-3 lists the V2 among the chips whose SR15/SR18 writes need the unlock, and the V2 data
    book does not redefine SR8, so the inherited rule stands). Only bits 3-0 of SR8 are the
    key (bits 7-4 are reserved, T64-REG-1). The model drops a locked write to SR9+ and latches an
    unlocked one, whatever the chip."""
    m = c.machine()

    def sr(i, v=None):                       # sequencer index i; write v when given, then read back
        m.r['si'] = i
        if v is not None:
            m._out(None, 0x3C5, 1, v, None)
        return m._in(None, 0x3C5, 1, None)

    sr(8, 0x06)                             # unlock
    sr(0x15, 0x5A)                          # SR15 = 5Ah latches while unlocked
    check(sr(0x15) == 0x5A, 'SR15 = 5Ah did not latch with SR8 key 06h')
    sr(8, 0x00)                             # relock (a key bit changed)
    sr(0x15, 0xA5)                          # dropped
    check(sr(0x15) == 0x5A, 'a locked SR15 write latched on the %s model: SR15 = %02Xh (REG-4)'
          % (Machine.chip, sr(0x15)))
    sr(8, 0xF6)                             # bits 7-4 are don't-care: the key is bits 3-0 only
    sr(0x15, 0xA5)
    check(sr(0x15) == 0xA5, 'SR8 = F6h did not unlock (key bits 3-0 only, REG-4)')
    sr(8, 0x00)
    sr(0x15, 0x00)
    return 'locked SR9+ write dropped, unlocked latched, key = bits 3-0 (%s model)' % Machine.chip


def t_gp_stat(c):
    """#382: the model's graphics engine executes no command (it only counts the words written to
    9AE8h), so it is always idle: a read of 9AE8h, the Graphics Processor Status register, must give
    bit 9 HDW BSY = 0 (not busy), bit 10 AE = 1 (all FIFO slots empty) and the FIFO status bits 15-11
    and 7-0 = 0 (every slot free), that is 0400h (Trio32/Trio64 data book and Aurora64V+ data book,
    GP_STAT, 9AE8h read; the same layout in both). A byte read gives 00h at 9AE8h and 04h at 9AE9h.
    Checked on every chip model, with CR40 bit 0 clear and set (the model does not gate the engine
    ports), before and after a command is written to 9AE8h, and once through an IN DX/IN AX,DX
    executed by the CPU. Before #382 the port was undecoded and read FFh/FFFFh (always busy), so a
    BIOS that waits for the engine before it clears CR40 bit 0 (T64-REG-1, ENG-3) timed out."""
    m = c.machine()
    chip0 = Machine.chip
    cr40 = m.r['crtc'].get(0x40, 0)
    want = {(0x9AE8, 1): 0x00, (0x9AE9, 1): 0x04, (0x9AE8, 2): 0x0400}
    check(GP_STAT_IDLE == 0x0400, 'GP_STAT_IDLE = %04Xh, the data books give 0400h' % GP_STAT_IDLE)
    try:
        for chip in CHIPS:
            Machine.chip = chip
            for bit0 in (0, 1):
                m.r['crtc'][0x40] = (cr40 & ~1) | bit0
                for when in ('before', 'after'):
                    if when == 'after':
                        m._out(None, 0x9AE8, 2, 0x0001, None)       # a command word (bit 0 = 1, T64-ENG-1)
                    for (port, size), v in want.items():
                        got = m._in(None, port, size, None)
                        check(got == v, '%s model, CR40 bit 0 = %d, %s a command: %s read of %04Xh = %0*Xh, '
                              'expected %0*Xh (GP_STAT idle, #382)'
                              % (chip, bit0, when, {1: 'byte', 2: 'word'}[size], port, 2 * size, got,
                                 2 * size, v))
    finally:
        Machine.chip = chip0
        m.r['crtc'][0x40] = cr40
    # through the CPU, from a stub at 0000:7D10: IN AL,DX at 9AE8h and at 9AE9h, IN AX,DX at 9AE8h, HLT
    code = bytes([0xBA, 0xE8, 0x9A, 0xEC, 0x88, 0xC3,      # mov dx,9AE8h / in al,dx / mov bl,al
                  0x42, 0xEC, 0x88, 0xC7,                   # inc dx / in al,dx / mov bh,al
                  0x4A, 0xED, 0xF4])                        # dec dx / in ax,dx / hlt
    m.mu.mem_write(0x7D10, code)
    m._start(0, 0x7D10, 0x7D10 + len(code) - 1, 100)
    ax, bx = m._reg(UC_X86_REG_AX), m._reg(UC_X86_REG_BX)
    check(bx == 0x0400 and ax == 0x0400,
          'IN from 9AE8h/9AE9h by the CPU: BL = %02Xh BH = %02Xh AX = %04Xh, expected 00h 04h 0400h (#382)'
          % (bx & 0xFF, bx >> 8, ax))
    return 'GP_STAT reads 0400h (idle, FIFO empty) on %d chip models, also from the CPU' % len(CHIPS)


TESTS = [('post', t_post), ('vga_registers', t_vga_registers),
         ('vga_palettes', t_vga_palettes),
         ('harness', t_harness), ('validate', t_validate), ('vbeshow', t_vbeshow), ('vgashow', t_vgashow), ('validate_vga', t_validate_vga), ('validate_prtsc', t_validate_prtsc), ('validate_dac_retry', t_validate_dac_retry), ('validate_vbe', t_validate_vbe), ('validate_bench', t_validate_bench), ('validate_override', t_validate_override), ('validate_nochip', t_validate_nochip), ('validate_pass2', t_validate_pass2),
         ('vgalog', t_vgalog), ('vgalog_mem', t_vgalog_mem), ('vgalog_xl', t_vgalog_xl), ('vgalog_trace', t_vgalog_trace), ('vgalog_win', t_vgalog_win), ('vgalog_post', t_vgalog_post),
         ('vgaregs', t_vgaregs), ('dacdump', t_dacdump), ('s3alias', t_s3alias), ('ddcread', t_ddcread), ('vbe_ddc', t_vbe_ddc), ('dos_exe', t_dos_exe), ('vgatest', t_vgatest), ('mono', t_mono), ('display_switch', t_display_switch),
         ('775_writes', t_v2_writes), ('engine_init', t_engine_init),
         ('csel2', t_csel2), ('v2_subsys', t_v2_subsys), ('sr8_readback', t_sr8_readback), ('sr8_lock', t_sr8_lock),
         ('gp_stat', t_gp_stat)]

# Categories of each test (tests.py -t, --list): the standard the expected values come from (mda, cga,
# ega, vga = the IBM BIOS of that adapter; vbe = VESA; s3 = the chip and its datasheet; rom = the image
# itself), patch (our changes to the BIOS; the test runs on our Trio64V+ ROM when tagged 765 too and on
# our Trio64 ROM when tagged 764), call (how the BIOS is called: registers, flags, invalid input),
# tools (our DOS tools, not the BIOS), and where it runs: card = a tool that also runs on the card,
# whose hardware log decides; emu = only in the emulator. vram: the result depends on the video
# memory size (the VESA mode list, 4F06 maximum, the mode set clear of the whole memory, the
# LFB window size in CR58); make emu-test runs these again with --vram 4. The others (VGA modes and
# functions, the tools) give the same output with 2 and 4 MB.
# cleanroom / clean: every expected value comes from a public source (IBM, VESA, the data book, the
# PCI ID database, Microsoft's documented interfaces, the PCI 2.3 extract) or is pure observation;
# no expectation or tolerated line derives from a vendor BIOS image, so the test may cross to the
# clean side. clean is the explicit positive tag of cleanroom (kept in sync by the assert
# below): a clean-room distribution runs its tests with -t clean. vendor: the test carries
# patch expectations (tagged patch), vendor-derived tolerances or a vendor sign-on convention; the
# tests tagged vendor live in the dirty-*.py files (see the dirty-side section at the bottom of this
# file), which do not cross, and no test here is tagged both.
# Tests that are expected to fail on the current ROM level, with the reason: they expose a known
# issue (the result is XFAIL, not FAIL, so CI stays green; XPASS when fixed).
# None at present (t_sense, the XFAIL of milestone 5, went with M5-DROP, milestone 5 dropped,
# 25 November 2026; docs/clean-room.md "Scope").
EXPECTED_FAIL = {}

TAGS = {
    'post': 'rom emu cleanroom clean',
    'vga_registers': 'mda cga ega vga emu cleanroom clean', 'vga_palettes': 'cga ega vga emu cleanroom clean',
    'harness': 'tools emu cleanroom clean',
    'validate': 'rom cga ega vga vbe s3 card vram cleanroom clean', 'vbeshow': 'vbe tools card vram cleanroom clean', 'vgashow': 'mda cga ega vga tools card cleanroom clean',
    'validate_vga': 'cga ega vga card cleanroom clean', 'validate_prtsc': 'ega card cleanroom clean', 'validate_dac_retry': 'vga card cleanroom clean', 'validate_vbe': 'vbe s3 card vram cleanroom clean',
    'validate_bench': 'vbe s3 tools card vram cleanroom clean',
    'validate_override': 'vbe s3 tools card cleanroom clean',
    'validate_nochip': 's3 card cleanroom clean',
    'validate_pass2': 'vga vbe card cleanroom clean',
    'vgalog': 'tools card cleanroom clean', 'vgalog_mem': 'tools card cleanroom clean', 'vgalog_xl': 'tools card cleanroom clean', 'vgalog_trace': 'tools card cleanroom clean', 'vgalog_win': 'tools card cleanroom clean', 'vgalog_post': 'tools card cleanroom clean', 'vgaregs': 'tools s3 card cleanroom clean', 'dacdump': 'tools card cleanroom clean',
    's3alias': 'vbe tools card cleanroom clean',
    'ddcread': 'vbe s3 tools card cleanroom clean', 'vbe_ddc': 'vbe s3 call emu cleanroom clean',
    'dos_exe': 'tools emu cleanroom clean', 'vgatest': 'mda cga ega vga emu cleanroom clean',
    'mono': 'mda emu cleanroom clean',
    'display_switch': 'vga emu cleanroom clean',
    '775_writes': 's3 emu vram cleanroom clean', 'engine_init': 's3 emu cleanroom clean',
    'csel2': 'vga emu', 'v2_subsys': 's3 emu', 'sr8_readback': '764 emu', 'sr8_lock': 's3 emu',
    'gp_stat': 's3 emu cleanroom clean',
}


# rough run times (s, 2 MB) to start the long tests first when they run in parallel
DURATION = {'validate': 200, 'validate_bench': 30, 'validate_override': 30, 'validate_nochip': 30, 'validate_pass2': 120, 'validate_vbe': 70, 'vbeshow': 60, 'vgashow': 60, 'validate_vga': 30,
            'vgatest': 40}


def base_only(c, name, msg):
    """The number of failure lines when every one is a known failure of the base BIOS of our Trio64V+
    or Trio64 ROM, else 0. Clean default: 0 - the known-base tables (VPLUS_BASE, T64_BASE) are
    dirty-side and live in dirty-expect.py, which overrides this when the dirty-*.py files
    are present."""
    return 0


def base_label(c):
    """The name printed for the base BIOS whose known failure lines a test passes with (when
    base_only > 0). Clean default: generic; the vendor-BIOS names live in dirty-expect.py."""
    return 'the base BIOS'


# Hooks the dirty-*.py files may replace (they are executed into this namespace below): the clean
# tests make no difference between ROMs, so these are no-ops here (leak review of 21 November 2026).
def identify_rom(ctx):
    """Set ctx.ours/vours/tours for the dirty tests. Clean default: nothing."""


def skip_reason(c, name, tags):
    """A reason to skip test name on this ROM, or None. Clean default: none."""
    return None


def describe_rom(c):
    """A note printed before the run about the ROM under test. Clean default: none."""


def vendor_checks(c, test, **data):
    """Extra checks of the dirty side for a clean test (test = its name, data = what it measured).
    Clean default: none."""


# --stock: read by the dirty-side hooks (the tests tagged patch also run on a ROM that is not ours)
STOCK = False


def run_test(c, name, fn, verbose):
    """One test: returns (result text, failed, seconds)."""
    t0 = time.time()
    bad = False
    try:
        tags = TAGS[name].split()
        why = skip_reason(c, name, tags)
        if why:
            raise Skip(why)
        note = fn(c)
        res = 'PASS' + ('  (%s)' % note if note else '')
    except Skip as e:
        res = 'SKIP  %s' % e
    except Exception as e:  # noqa: BLE001 - report every kind of failure as a test result
        n = base_only(c, name, str(e))
        if n:
            return 'PASS  (%d line%s as in %s)' % (n, 's' if n > 1 else '', base_label(c)), False, time.time() - t0
        if name in EXPECTED_FAIL:
            res = 'XFAIL %s' % EXPECTED_FAIL[name]
        else:
            bad = True
            res = 'FAIL  %s' % e
        if verbose:
            import traceback
            traceback.print_exc()
    else:
        pass
    if not bad and name in EXPECTED_FAIL and res.startswith('PASS'):
        res = 'XPASS (%s)' % EXPECTED_FAIL[name]
    return res, bad, time.time() - t0


def _worker(args):
    c, name, verbose = args
    print('%-14s started' % name, flush=True)
    res, bad, dt = run_test(c, name, dict(TESTS)[name], verbose)
    return name, res, bad, dt, Machine.noop_hits


def run_parallel(c, tests, a):
    """Run the tests in a.j processes (fork: the Machine settings are inherited), the long ones
    first; prints each result when it is done. Returns the number of failed tests."""
    import multiprocessing
    order = sorted(tests, key=lambda t: -DURATION.get(t[0], 5))
    failed = hits = 0
    ctx = multiprocessing.get_context('fork')
    with ctx.Pool(a.j) as pool:
        for name, res, bad, dt, h in pool.imap_unordered(_worker, [(c, n, a.v) for n, _ in order]):
            failed += bad
            hits += h
            first, _, rest = res.partition('\n')
            print('%-14s %-60s %5.0fs' % (name, first, dt) + ('\n' + rest if rest else ''), flush=True)
            if a.x and failed:
                pool.terminate()
                break
    if a.noop:
        print('noop: %d INT 10h calls matched %s' % (hits, a.noop))
    return failed


# ---------------------------------------------------------------- the dirty side
# The tests and expectations that derive from a reference or patched ROM live in dirty-*.py files in
# this folder and do not cross to the clean side. Each is executed here in this namespace, and its
# DIRTY_TESTS/DIRTY_TAGS/DIRTY_DURATION/DIRTY_EXPECTED_FAIL merge into ours; dirty-expect.py also
# overrides base_only above. A copy of src/emu/ without the dirty-*.py files runs the clean set standalone.
import glob as _glob
for _f in sorted(_glob.glob(os.path.join(HERE, 'dirty-*.py'))):
    _src = open(_f).read()
    if 'DIRTY_TESTS' not in _src and 'def base_only' not in _src:
        continue                      # a standalone dirty tool (dirty-refcompare.py, dirty-similarity.py),
                                      # run as a script, not a test fragment
    exec(compile(_src, _f, 'exec'), globals())
    if 'DIRTY_TESTS' in globals():
        TESTS += DIRTY_TESTS
        TAGS.update(DIRTY_TAGS)
        DURATION.update(DIRTY_DURATION)
        EXPECTED_FAIL.update(DIRTY_EXPECTED_FAIL)
        del DIRTY_TESTS, DIRTY_TAGS, DIRTY_DURATION, DIRTY_EXPECTED_FAIL

# tag invariants: clean and vendor exclude each other, and every cleanroom-tagged test is
# tagged clean too, so -t clean selects exactly the crossing set
for _n, _tags in TAGS.items():
    _s = set(_tags.split())
    assert not ('clean' in _s and 'vendor' in _s), '%s is tagged both clean and vendor' % _n
    if 'cleanroom' in _s:
        assert 'clean' in _s, '%s is tagged cleanroom but not clean' % _n


def main():
    global NASM, POST_CACHE_OFF
    ap = argparse.ArgumentParser(description='emulator tests for the Trio64V2 VBIOS tools')
    ap.add_argument('--rom', required=True, help='64 KB VBIOS image')
    ap.add_argument('--build', default=os.path.join(SRC, 'build'), help='folder with the built .COM files')
    ap.add_argument('--nasm', default=NASM, help='nasm executable or path for the tests that assemble code (default: '
                    '$NASM or nasm on the PATH; the project uses NASM 3.02)')
    ap.add_argument('-k', default='', help='run only tests whose name contains this text')
    ap.add_argument('-t', default='', help='run only tests with one of these categories (comma list: mda, cga, '
                    'ega, vga, vbe, s3, rom, patch, call, tools, card, emu, vram, cleanroom, clean, vendor)')
    ap.add_argument('--list', action='store_true', help='list the tests with their categories')
    ap.add_argument('-v', action='store_true', help='print tracebacks')
    ap.add_argument('--logs', default=os.path.join(HERE, 'logs'),
                    help='folder for the tool output and /V debug files (default src/emu/logs)')
    ap.add_argument('--coverage', metavar='FILE',
                    help='record which ROM bytes the tests execute and read (all machines together) into FILE '
                         '(32 KB of code flags, then 32 KB of data flags, for src/emu/codemap.py)')
    ap.add_argument('--tests', default='', help='comma list: run these tests in this order (default all)')
    ap.add_argument('--skip', default='', help='comma list: leave these tests out (CI runs the longest ones in a '
                    'job of their own)')
    ap.add_argument('-x', action='store_true', help='stop at the first failure')
    ap.add_argument('--stock', action='store_true', help='run the tests tagged patch on a ROM that is not ours '
                    '(a stock BIOS) too: failures are expected, the logs describe that BIOS')
    ap.add_argument('--noop', default='', metavar='SPEC',
                    help='mutation test: INT 10h calls matching SPEC do nothing, e.g. "ah=06" or '
                         '"ax=4F14,bl=02" (hex values; several patterns separated by ";")')
    ap.add_argument('--calls', metavar='FILE', help='write every distinct INT 10h call after POST (AX BX DL, '
                    'hex, one per line) to FILE (which functions the tests call)')
    ap.add_argument('--profile', metavar='FILE', help='write per test the INT 10h calls and the ROM bytes of the '
                    'lower 32 KB it executes or reads to FILE (JSON, which tests can see a change)')
    ap.add_argument('--call-limit', type=int, default=Machine.call_limit,
                    help='instructions an INT 10h call of a test may take before it counts as a hang (default %d; '
                         'the 4F15h EDID read of the windows test has its own 200 million)' % Machine.call_limit)
    ap.add_argument('-j', type=int, default=1, metavar='N',
                    help='run N tests at a time, each in its own process (default 1; not with --coverage, '
                         '--profile or --calls). Each test prints a line when it starts and its result when done')
    ap.add_argument('--chip', choices=sorted(CHIP_CODES), default='764p',
                    help='the chip the model is, by its S3 part number (vgaemu.CHIP_CODES): 775 = Trio64V2/DX, '
                         '765 = Trio64V+, 767 = Trio64UV+, 764 (764x, 764p) = Trio64 (764p the default), 732 = Trio32; ID registers, '
                         'PCI device and the PLL post divider follow it')
    ap.add_argument('--vram', type=int, choices=(1, 2, 4), default=2,
                    help='video memory size in MB (CR36 bits 7-5 after POST, and the size of Machine.vram): '
                         '2 (the card, default), 4 (the maximum of every Trio64-family chip but the Trio32; on '
                         'the Trio64 a run by hand only, as no 4 MB Trio64 card was built and make emu-test and '
                         'CI stop at 2 MB there) '
                         'or 1 (the smallest configuration of every chip); seen through the banked A0000 '
                         'window (no LFB)')
    a = ap.parse_args()
    if CHIP_CODES[a.chip] == 'trio32' and a.vram == 4:
        ap.error('--vram 4: the Trio32 takes at most 2 MB (CR36 bits 7-5 = 000b is reserved on it)')
    Machine.vram = a.vram
    Machine.chip = CHIP_CODES[a.chip]
    Machine.cr2f = CHIP_CR2F.get(a.chip)
    assert set(TAGS) == {n for n, _ in TESTS}, 'TAGS and TESTS differ'
    if a.list:
        for n, _ in TESTS:
            print('%-15s %s' % (n, TAGS[n]))
        return
    Machine.call_limit = a.call_limit
    prof, cur = {}, ['']
    if a.profile:
        init0 = Machine.__init__

        def init_prof(self, *args, **kw):
            init0(self, *args, **kw)
            prof.setdefault(cur[0], {'cov': [], 'calls': set()})['cov'].append(self.track_coverage())
        Machine.__init__ = init_prof
        Machine.calls = set()
    if a.calls:
        Machine.calls = set()
    if a.noop:
        Machine.noop = [{k.strip().lower(): int(v, 16) for k, v in (f.split('=') for f in pat.split(','))}
                        for pat in a.noop.split(';')]
    covs = []
    if a.coverage:
        init = Machine.__init__

        def init_cov(self, *args, **kw):
            init(self, *args, **kw)
            covs.append(self.track_coverage())
        Machine.__init__ = init_cov
    NASM = os.path.abspath(a.nasm) if os.sep in a.nasm or '/' in a.nasm else a.nasm
    c = Ctx(a.rom, a.build, a.v, a.logs)
    POST_CACHE_OFF = bool(a.coverage or a.profile or a.calls or a.noop)
    failed = 0
    tests = TESTS
    if a.tests:
        byname = dict(TESTS)
        tests = [(t, byname[t]) for t in a.tests.split(',')]
    tests = [(n, f) for n, f in tests if a.k in n and (not a.t or set(a.t.split(',')) & set(TAGS[n].split()))
             and n not in a.skip.split(',')]
    global STOCK
    STOCK = a.stock
    describe_rom(c)

    if a.j > 1 and not (a.coverage or a.profile or a.calls):
        if not POST_CACHE_OFF:
            c.machine()                     # prime the POST cache; the forked workers inherit it
        failed = run_parallel(c, tests, a)
        print('%d failed; tool output and /V debug logs in %s' % (failed, a.logs))
        sys.exit(1 if failed else 0)
    for name, fn in tests:
        if a.x and failed:
            break
        cur[0] = name
        if a.profile:
            Machine.calls = prof.setdefault(name, {'cov': [], 'calls': set()})['calls']
        print('%-14s ' % name, end='', flush=True)       # the test that is running now
        res, bad, dt = run_test(c, name, fn, a.v)
        failed += bad
        first, _, rest = res.partition('\n')
        print('%-60s %5.0fs' % (first, dt) + ('\n' + rest if rest else ''), flush=True)
    print('%d failed; tool output and /V debug logs in %s' % (failed, a.logs))
    if a.calls:
        with open(a.calls, 'w') as f:
            for ax, bx, dl in sorted(Machine.calls):
                f.write('%04X %04X %02X\n' % (ax, bx, dl))
    if a.noop:
        print('noop: %d INT 10h calls matched %s' % (Machine.noop_hits, a.noop))
    if a.profile:
        import json
        out = {}
        for name, d in prof.items():
            touched = bytearray(0x8000)
            for cc, dd in d['cov']:
                for i in range(0x8000):
                    if cc[i] or dd[i]:
                        touched[i] = 1
            runs, i = [], 0
            while i < 0x8000:
                if touched[i]:
                    j = i
                    while j < 0x8000 and touched[j]:
                        j += 1
                    runs.append([i, j - 1])
                    i = j
                else:
                    i += 1
            out[name] = {'calls': sorted(d['calls']), 'rom': runs}
        with open(a.profile, 'w') as f:
            json.dump(out, f)
    if a.coverage:
        code, data = bytearray(0x8000), bytearray(0x8000)
        for cc, dd in covs:
            for i in range(0x8000):
                code[i] |= cc[i]
                data[i] |= dd[i]
        open(a.coverage, 'wb').write(bytes(code) + bytes(data))
        print('coverage of %d machines in %s: %d bytes executed, %d read as data'
              % (len(covs), a.coverage, sum(code), sum(data)))
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
