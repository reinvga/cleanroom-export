# Part A: chip start-up at POST, conventions, and the option ROM (Trio64, 86C764X)

Behavior specification for the milestone 1-4 clean-room Trio64 BIOS, written from scratch. This part specifies POST, caller conventions and the option ROM for the ExpertColor DSP-3364P. Public hardware requirements and explicit project choices are distinguished below.

The target card is the ExpertColor DSP-3364P: S3 86C764X (Trio64, PCI 5333:8811), 2 MB fast page
memory, 64 KB EEPROM of which the board maps the upper half. The ROM must also work with 1 MB and
4 MB Trio64 boards and with EDO memory (1 or 2 MB).

Written 1 November 2026. Part B (the S3 mode set and the return to the VGA modes) and part C (VBE 1.2)
are separate parts of this specification; where a rule here depends on them it says so.
For milestone 7 the section "The Trio64V+ (86C765): milestone 7" gives the rules on a Trio64V+.

## Conventions

- **IDs.** `POST-n` the start-up, `CONV-n` the conventions other software relies on, `ROM-n` the option
  ROM image. An ID is never reused for another rule.
- **Sources.** T32/64: S3 Trio32/Trio64 Integrated Graphics Accelerators, March 1995, cited by section
  or register (for example "T32/64 11.2.1", "T32/64 CR36"). Rule IDs of [`docs/chip-rules.md`](../chip-rules.md)
  (`PLL-1`, `T64-MEM-3`, ...) and [`docs/bios-rules.md`](../bios-rules.md) (`BDA-14`, `B00-9`, ...) stand for the source
  those files give. PCI 2.3: PCI Local Bus Specification revision 2.3, section 6.3 (expansion ROMs:
  the ROM header, the PCI data structure, the initialisation entry and the device address in AX,
  shadowing); [`standards/pci/pci23.pdf`](../../standards/pci/pci23.pdf) and extract
  [`primary-extracts/pci-2.3-section-6.3.md`](primary-extracts/pci-2.3-section-6.3.md)
  (added as the source on 2 November 2026,
  #145; the PDF landed in-tree
  5 November 2026). The subsection numbers cited (6.3.1.1, 6.3.1.2, 6.3.3.1) are the same in
  revision 2.1, which the rules first cited. V53C16256H: Mosel Vitelic V53C16256H data sheet,
  Rev. 2.3, June 1998, a DRAM of the test cards
  ([`datasheets/dram/V53C16256H.PDF`](../../datasheets/dram/V53C16256H.PDF); extract
  [`primary-extracts/v53c16256h-power-up-and-refresh.md`](primary-extracts/v53c16256h-power-up-and-refresh.md)).
  The other DRAMs fitted on the test cards: Hitachi HM514260A, Mitsubishi M5M44260CJ, Toshiba
  TC514256AP and Mosel Vitelic V53C16258H, in [`datasheets/dram/`](../../datasheets/dram/); extract
  [`primary-extracts/dram-power-up-initialization.md`](primary-extracts/dram-power-up-initialization.md).
  VGADOC: Finn Thoegersen's VGADOC 4b,
  [`standards/thoegersen/`](../../standards/thoegersen/) (PCI.TXT, S3.TXT). VBE 1.2: the VESA BIOS
  Extension 1.2 ([`standards/vesa/vbe12.txt`](../../standards/vesa/vbe12.txt); extract
  [`primary-extracts/vbe-1.2-status-and-ah0f.md`](primary-extracts/vbe-1.2-status-and-ah0f.md)).
  "README Windows 9x": the black-box record of S3's Windows 9x driver in
  [README.md](../../README.md), section "Windows 9x driver test". "Project rule": a decision of
  this project recorded in AGENTS.md ("Hard rules for the ROM"); it is
  binding for our ROMs but is not a data book requirement.
- **Strength.** *must*: the data book says must, never or illegal, or a program or driver fails
  without it, or a project rule; a violation is a FAIL. *should*: documented good practice, or the
  data book's power-on value where it states no requirement; a WARN at most. *note*: information the
  implementer needs; never a FAIL.
- **Checked by.** An existing test (S3ROM or VALIDATE result line, emulator test in [`src/emu/tests.py`](../../src/emu/tests.py)),
  or "not checked" with the test that would check it. S3ROM and VALIDATE run on the card and in the
  emulator; the emulator's Trio64 model (`--chip 764`) has limits listed under "Emulator limits".
- **Terms.** *S3 registers*: CR2D-CR6C, SR08-SR18 and the enhanced command registers (x2E8h ports).
  *Locked*: SR08 holds no unlock key (00h), CR38 and CR39 hold no key (00h), CR40 bit 0 = 0, the
  power-on state (T32/64 section 15, 16: "read/write protected at power-up"). *Found*: the value a
  register or index held when the INT 10h call was entered. *The card*: the DSP-3364P. *Mode set*:
  INT 10h AH=00h or AX=4F02h.
- A register this part does not name is left to parts B and C; where both name one, the mode set
  rule of part B decides the value it has after a mode set, and this part decides only what POST must
  have done before.

## Identification, wake-up and register access

| ID | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- |
| POST-1 | The system BIOS calls the ROM's initialisation entry (offset 0003h) with a far call and AX = the card's PCI address (AH = bus, AL = device number in bits 7-3 and function in bits 2-0). POST takes the card's configuration space from AX and reads vendor 5333h and device 8811h at configuration offsets 00h and 02h there; it does not scan the bus for other devices. If AX does not address a 5333h:8811h device, POST still initialises the VGA part but treats the PCI base as unknown (CR59/CR5A left as found) | PCI 2.3 6.3.3.1; T32/64 19 (Vendor ID, Device ID); VGADOC PCI.TXT (INT 1Ah B109h, B10Ah); Project initialization policy (the invalid-address fallback); strength by owner decision POST-SHOULD (`decisions-milestones-1-4.md`) | should | not checked: the emulator's POST stub (`Machine.post`) passes no AX; a test that calls the entry with AX = 0048h (bus 0, device 9, the model's PCI BIOS address) and logs the configuration reads would check it |
| POST-2 | Wake-up before any other access to the chip: write 10h to 46E8h (setup mode), 01h to 102h (the chip responds: power-on value of 102h is 00h, "does not respond"), 08h to 46E8h (address decoders on, operational mode). With CR65 bit 2 = 1 the setup port is 3C3h instead of 46E8h (see open question 3) | T32/64 11.1 (wake-up program), 14.6 (102h, 46E8h), CR65 bit 2 | must | not checked: an emulator test that logs the port writes of POST before the first 3C4h/3D4h access |
| POST-3 | Unlock before the first access to an S3 register: CR38 = 48h (pattern 01xx10xxb) opens CR30-CR3F; CR39 = A5h (pattern 101xxxxxb; A5h also opens writes to CR36 bits 7-2, CR37 and CR68) opens CR40-CR6C; SR08 = 06h (xxxx0110b) opens SR09-SR18; CR40 bit 0 = 1, by read-modify-write, opens the enhanced command registers (x2E8h ports). While SR8 holds no key, a write to SR09 and above has no effect (REG-4) | T64-REG-1, REG-4; T32/64 11.2.1, 11.2.3, CR38, CR39, SR8, CR40 | must | not checked (reads of an S3 register before the unlock would show in an emulator write log) |
| POST-4 | Change CR40 bit 0 by read-modify-write, preserving bits 7-1 as found, as T32/64 section 11.2.2 requires. The documented reset value is 30h; reserved-field encodings are hardware descriptions, not permission to overwrite the preserved bits. | T32/64 11.2.2 ("a read-modify-write cycle must be used ... to prevent overwriting of any changes made to bits 7-1"), CR40 | must | not checked |
| POST-5 | Identification after CR38 is unlocked: CR30 bits 7-4 = Eh, then CR2D = 88h, CR2E = 11h for a Trio64 (10h for a Trio32), CR2F = the revision (= PCI revision, configuration 08h). CR2D-CR30 are read-only; POST never writes them | T64-ID-1; T32/64 11.3, CR2D, CR2E, CR2F, CR30, 19 (Device ID: "the type of chip used is determined from the CR2E register") | must | S3ROM 'S3 Chip ID CR2D 2E 2F 30, PCI rev' (INFO, prints the values) |
| POST-6 | The target is the Trio64, identified by the public CR2E/CR30 definitions in T64-ID-1. For milestone 7 the Trio64V+ is a target as well (POST-43, identified by POST-44); behaviour on a Trio32 remains outside the target policy. The clean ROM does not need to distinguish 86C764 from 86C764X by a driver's identification table. | T64-ID-1; milestone target decision; VP-A3 (Q-2026-11-25-3) | note | S3ROM 'S3 Chip ID ...' (INFO) |
| POST-7 | Bus: CR36 bits 1-0 (read-only strapping) = 10b on a PCI card. The ROM supports PCI only; on a VL-Bus strapping (01b) there is no PCI base (see open question 2) | T32/64 5.1 table 5-2, CR36 | note | not checked |
| POST-8 | After POST the chip is locked: SR08 = 00h, CR38 = 00h, CR39 = 00h, CR40 bit 0 = 0. CR40 bit 0 is cleared only when the graphics engine is idle (9AE8h bit 9 = 0); a relock value must change at least one significant bit of the key (00h does) | T64-REG-1; T32/64 11.2.2, section 15 and 16 introductions (power-on: protected) | should | not checked: an emulator test reading SR08, CR38, CR39 and CR40 after `m.post()` |

## PCI configuration and the linear base

| ID | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- |
| POST-9 | PCI Command register (configuration 04h): the chip answers I/O only with bit 0 = 1 and memory only with bit 1 = 1. The system BIOS sets both before it runs a VGA ROM; POST reads them and, if either is 0, sets both, keeping every other bit (bit 5, DAC snooping, stays as the system BIOS set it) | T64-PCI-1; T32/64 19 (Command); VGADOC PCI.TXT (offset 04h); Project initialization policy (the recovery write) | should | not checked |
| POST-10 | Base Address 0 (configuration 10h): a memory BAR, 8 MB aligned, bits 31-23 writable, bits 3-0 hardwired 0 (memory, anywhere in 32 bits, not prefetchable). The system BIOS assigns it; POST never writes it | T32/64 19 (Base Address 0); Project initialization policy (no BAR assignment) | must | not checked |
| POST-11 | CR59 bits 7-0 and CR5A bit 7 are the same storage as BAR0 bits 31-23: a write to either changes both. After POST: CR59 = BAR0 bits 31-24, CR5A bit 7 = BAR0 bit 23, and CR5A bits 6-0 = 0, so that CR59/CR5A, read as bits 31-16 of an address, equal the BAR0 base for every window size of CR58 bits 1-0. POST writes CR5A by read-modify-write that keeps bit 7; it writes CR59 only with the value it already holds (or not at all) | T64-REG-2; T32/64 CR59-CR5A ("writes to CR59 and CR5A should be read-modify-writes that do not change bits 31-23"), 19 (Base Address 0), 13.1 | must | emu t_windows (CR59/CR5A after the driver's banked 4F02 equal their value after POST); not checked against BAR0 directly: a test comparing CR59/CR5A after POST with the model's E0000000h |
| POST-12 | When BAR0 reads 00000000h (no base assigned), CR59/CR5A stay 0000h and no linear window is used; nothing else in POST changes | T32/64 19 (power-on default 0000 0000h) | note | not checked |
| POST-13 | CR58 after POST: bit 4 = 0 (linear addressing off, so A0000h-BFFFFh is the VGA memory), bit 7 = 0 (RAS precharge and low time as the CR68 strapping sets them), bit 3 = 0 (VL-Bus only), bits 1-0 free (the window size has no effect while bit 4 = 0). 4AE8h bit 4, which is ORed with CR58 bit 4, is 0 (POST-31) | T32/64 CR58, 13.1, 4AE8h bit 4 | must (bits 4, 7), note (bits 1-0) | not checked |

## Memory: size, type and the strapped timings

| ID | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- |
| POST-14 | Memory type: CR36 bits 3-2 come from the board strapping: 10b EDO, 11b fast page; 00b and 01b are reserved on the Trio64. POST reads them and never writes them; every CR36 write is a read-modify-write that keeps bits 4-0 | T64-MEM-5; T32/64 5.1 table 5-2, CR36; project rule (AGENTS.md: the ROM never writes CR36 bits 3-2) | must | S3ROM 'S3 CR36 memory type (strapping)' (INFO) |
| POST-15 | Determine installed memory at POST and encode CR36 bits 7-5 as 110b for 1 MB, 100b for 2 MB, 000b for 4 MB, preserving bits 4-0. A 4 MB result is permitted only for Trio64 fast-page memory. Do not infer installed size from the reset size straps alone. POST-16 specifies a sufficient observable test condition; test ordering is the clean implementation's choice. If no candidate holds, POST writes the 1 MB code and continues: an explicit project fallback, not a verified-capacity claim (decision A-5b); mode 03h text needs 256 KB, and VBE 4F00 TotalMemory then reports what the fallback encoded | T32/64 5.1 ("the S3 BIOS determines this value directly"), CR36, 7.1; T64-MEM-3, T64-MEM-5; decision A-5b (project fallback) | must | not checked: the model returns the strapped size whatever is written to CR36 and does not model missing memory; a model whose video memory ends at the fitted size (reads beyond it float, the bus width follows CR36) would check it. Indirectly: VBE 4F00 TotalMemory (part C) under `make emu-test` with `--vram 1, 2, 4` |
| POST-16 | A candidate holds when, with its code in CR36 bits 7-5 (which also sets the memory bus width: 32 bits for 1 MB, 64 bits for 2 and 4 MB, T32/64 7.1), distinct test patterns written to the last 64 KB page of the candidate size and to the first page read back unchanged, and the write to the last page did not change the first (no wrap). Each pattern covers at least 8 consecutive bytes, so both 32-bit halves of the 64-bit memory word are tested. The pages can be reached through the 64 KB window at A0000h with Enhanced mode memory mapping (CR31 bit 3 = 1) and the 64 KB page number in CR6A bits 5-0 (CR31 bit 0 = 1); after the test CR31 and CR6A are back to their POST values (POST-36) and the video memory content is undefined until the mode set of POST-34 clears it | T32/64 7.1, 13.1, CR31 bits 0 and 3, CR6A | should | not checked (as POST-15) |
| POST-17 | 4 MB test: SRA bit 6 = 1 (pin 50 = RAS1, selecting the upper 2 MB) before the 4 MB candidate is tested, and back to 0 before the 2 MB candidate if 4 MB does not hold: on a 2 MB board pin 50 drives the output enable of the second megabyte (OE1 with EDO; with fast page and SRA bit 6 = 0 a copy of OE0). With EDO (CR36 bit 2 = 0) SRA bit 6 is never set (no function there, and 4 MB is fast page only). After POST: SRA bit 6 = 1 exactly when 4 MB was found | T64-MEM-3; T32/64 7.1, SRA bit 6, figures 7-2 and 7-3; strength by owner decision POST-SHOULD (`decisions-milestones-1-4.md`) | should | not checked (as POST-15) |
| POST-18 | CR68 (strapped: CAS/OE stretch bits 1-0, RAS low time bit 2, RAS precharge bit 3, monitor information bits 6-4, memory data bus size bit 7) and CR37 (strapped) are never written. The memory timing of the board is the strapping's | T32/64 5.1 table 5-2, CR37, CR68; project design choice ([`docs/clean-room.md`](../clean-room.md) "The parts of the clean ROM", item 1: the strapped timings left alone) | must | not checked: an emulator write log over POST and every call (no write to CR37 or CR68) |
| POST-19 | The size found is reported to software only through VBE 4F00 TotalMemory (number of 64 KB blocks; part C) and CR36 bits 7-5. The BIOS data area keeps the VGA value: 0040:0087h bits 6-5 = 11b (256 KB, BDA-14), and AH=12h BL=10h returns BL = 03h (B12.10-2). No public source defines an S3 field in the BIOS data area for the size | BDA-14, B12.10-2; VBE 1.2 (4F00 TotalMemory); T32/64 CR36 | must | VALIDATE 'AH=12 BL=10 EGA info'; part C's 4F00 check |
| POST-41 | DRAM power-up: before video memory is relied on after a cold start (the memory test of POST-16 and any write that must read back), satisfy the power-up requirements of every DRAM part fitted on the supported cards, so that one ROM serves them all. The fitted parts' sheets require an initial pause after VCC of 100 µs (HM514260A), 200 µs (TC514256AP, V53C16256H, V53C16258H) and 500 µs (M5M44260CJ); the ROM uses the longest, **at least 500 µs** after VCC. The ROM must establish that this pause has elapsed before relying on DRAM. After the pause, at least eight initialization cycles are required. The sheets differ in which cycles qualify (any RAS-containing cycle: V53C16256H, V53C16258H; RAS-only or CAS-before-RAS refresh cycles: HM514260A, M5M44260CJ; RAS cycles, or CAS-before-RAS cycles when the internal refresh counter is used: TC514256AP); the cycle kind every sheet accepts is the **CAS-before-RAS refresh cycle**. The ROM's qualifying sequence (project choice, decision A-1): at least eight CAS-before-RAS refresh cycles issued after the 500 µs pause and before the first write whose result is relied on. The Trio64 performs DRAM refresh as CAS-before-RAS cycles during horizontal blanking, a programmed number per horizontal line (CR11 bit 6: three or five; or CR3A bits 1-0 when CR3A bit 2 is 1, where a count of 0 gives no refresh); so with the CRTC producing horizontal timing and a non-zero refresh count, waiting for at least ceil(8 / count) complete horizontal blanking periods after the pause gives the eight cycles. The same eight cycles are required again after any period longer than 8 ms in which the controller issued no refresh (the shortest such period any fitted sheet names: the 8 ms refresh interval of the Vitelic sheets; the M5M44260CJ names 8.2 ms; the HM514260A and TC514256AP state the rule for power-up only). Initialization cycles are not memory-test results. Ordinary aperture reads or writes are not the qualifying sequence: only the Vitelic sheets accept them | Power-up pause and initialization cycles of each fitted DRAM: [`primary-extracts/dram-power-up-initialization.md`](primary-extracts/dram-power-up-initialization.md) (HM514260A Note 14; M5M44260CJ Note 6; TC514256AP Note 6; V53C16258H Power-On and Note 17) and [`primary-extracts/v53c16256h-power-up-and-refresh.md`](primary-extracts/v53c16256h-power-up-and-refresh.md); the controller's refresh: T32/64 section 7.2, CR11 bit 6, CR3A bits 2-0 (same extract); `decisions-milestones-1-4.md` POST-41, A-1 | must | not checked: the emulator does not model DRAM initialisation; on the card, a cold boot with the clean ROM followed by VALIDATE's VRAM test |
| POST-42 | POST performs no monitor sense (M-SENSE): the SENSE mechanism of the data book (the RAMDAC analog comparators drive the internal SENSE signal active low when any AR, AG or AB output exceeds 330 mV +/- 20%; read at STATUS_0 (3C2h) bit 4, Monitor Sense Status; the book says the information "can be used to detect the existence and type of monitor") is not used, and monochrome output is not supported in milestones 1-4. POST behaves as on a colour monitor: the power-on mode is 03h (POST-34), 0040:0089h bit 2 (monochrome display) = 0 and bit 1 (grey summing) = 0 (BDA-16), 0040:0087h bit 1 (mono monitor) = 0 (BDA-14). A program can still turn grey summing on for its own mode sets (AH=12h BL=33h, B00-12). The sense itself is milestone 5 | project design choice (`decisions-milestones-1-4.md` M-SENSE); T32/64 8.4, section 14 STATUS_0 (the mechanism, permissive); bios-rules BDA-14, BDA-16, B00-12 | must | emu t_post (0040:0089h bits 2 and 1 and 0040:0087h bit 1 after POST) |
| POST-20 | SRA bits 5-0 after POST: bit 5 = 0 (PD bus tri-stated when idle, the power-on value, "reduces power consumption"), bits 4-0 = 0 (no secondary memory controller). SRA bit 7 (2-MCLK CPU writes) is open question 5; SR15 bit 7 = 0 (POST-25) | T32/64 SRA, 7.5 | should | not checked |

## Memory clock

| ID | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- |
| POST-21 | MCLK = 14.31818 MHz x (M + 2) / ((N + 2) x 2^R), with M = SR11 bits 6-0 (1-127), N = SR10 bits 4-0 (1-31), R = SR10 bits 6-5 (0-3); SR10 bit 7 and SR11 bit 7 are reserved and written 0. The VCO, 14.31818 MHz x (M + 2) / (N + 2), lies in 135-270 MHz | PLL-1, PLL-2; T32/64 9.1, SR10, SR11 | must | VALIDATE 'MCLK PLL (SR10/SR11) vs datasheet' (fail 1 VCO or N = 0 or M = 0, WARN 1 SR10 bit 7); S3ROM 'S3 MCLK SR10 SR11 kHz/chip max' |
| POST-22 | MCLK policy for this project (not a public chip rating): the data book limit is 60 MHz (MEM-1). The default clean build runs 50.11 MHz (POST-23), below that limit. Optional builds may request up to 70 MHz as an explicit board overclock policy; above 70 MHz only with an explicit overclock flag, never by default. On a Trio32 (CR2E = 10h) keep 60 MHz. Do not word any optional clock as an 86C764X datasheet rating | MEM-1; T64-MEM-7 (project/board policy); `decisions-milestones-1-4.md`; AGENTS.md MCLK option | must | VALIDATE 'MCLK PLL (SR10/SR11) vs datasheet' fail 2; S3ROM 'S3 MCLK SR10 SR11 kHz/chip max' |
| POST-23 | The MCLK is a build input in MHz (default 50 MHz, which by the rule below gives 50.11 MHz, SR10 = 41h, SR11 = 28h, VCO 200.5 MHz: a project design choice, open question 4, answered). POST loads the PLL setting whose frequency is nearest to the input among those within POST-21 and not above the policy limit of POST-22; among settings with the same frequency, the smallest N, then the smallest R. By this rule 50 MHz gives 50.11 MHz (SR10 = 41h, SR11 = 28h), 60 MHz gives 59.96 MHz (SR10 = 42h, SR11 = 41h, VCO 239.8 MHz), 69.8 MHz gives 69.80 MHz (SR10 = 22h, SR11 = 25h, VCO 139.6 MHz), 70 MHz gives 70.00 MHz (SR10 = 27h, SR11 = 56h, VCO 140.0 MHz), 55 MHz gives 55.04 MHz (SR10 = 46h, SR11 = 79h, VCO 220.1 MHz). The build may compute the setting and store it; POST need not compute | PLL-1, PLL-2; POST-22 policy | should | S3ROM 'S3 MCLK SR10 SR11 kHz/chip max' (prints the kHz); a build test comparing the stored setting with this rule |
| POST-24 | Loading: SR10 and SR11 are written, then the new MCLK is loaded either by SR15 bit 0 (write 1, then 0; the load follows after a short, variable delay, and only the MCLK is loaded) or by SR15 bit 5 (write 1, then 0; MCLK and DCLK load at once). Neither bit is ever left at 1. Bit 5 also loads the DCLK from SR12/SR13 when MISC (3C2h) bits 3-2 = 11b, so POST uses it only while MISC bits 3-2 select a fixed VGA clock (00b or 01b), or uses bit 0. Every SR15 write is a read-modify-write that changes only the bit named | T64-PLL-1, REG-1; T32/64 9.2, SR15 bits 0 and 5 ("This register must never be left set to 1"; bit 0 "should be cleared to 0 after loading to prevent repeated loading") | must | not checked: an emulator test reading SR15 after POST (bits 0 and 5 = 0) |
| POST-25 | SR15 after POST: bit 1 = 1 (DCLK load enable: without it the VGA clocks of MISC bits 3-2 = 00b and 01b are not loaded after power-up), bits 0 and 5 = 0, bits 4 and 6 = 0 (no DCLK halving or inversion in the VGA modes, SR15 bits 4 and 6 = DCLK/2 and DCLK INV, 14-15; part B sets bit 4 for clock doubling, CLK-3/CLK-7), bit 7 = 0 (no 2-MCLK linear writes; rejected on the Trio64V2 card, AGENTS.md), bits 3-2 = 0 (pin 147 is STWR, pin 148 outputs VCLK): SR15 = 02h | REG-3; T32/64 9.2, SR15 bits 1, 4, 6, 2, 3 (14-15; bit 1 "should be programmed to 1 at power-up to allow loading of the VGA DCLK value and then left at this setting"); project rule (SR15 bit 7) | must (bits 0, 1, 5), should (others) | not checked (as POST-24) |
| POST-26 | The PLL registers are written while the DCLK is at least half the PCI clock: POST writes SR10/SR11 with a VGA clock selected (25.175 or 28.322 MHz, above 16.7 MHz for a 33 MHz PCI clock) | CLK-6 | should | not checked |
| POST-27 | The MCLK is loaded at every POST, cold or warm: after power-up the chip runs 45 MHz (T64-CLK-1), and after a warm boot the clock that earlier software left | T64-CLK-1, T64-PLL-1 ("after power-up, all MCLK frequency changes must be made by re-programming SR10 and SR11") | must | S3ROM and VALIDATE MCLK lines (read after POST) |
| POST-28 | SR14 (PLL power-down, external clock select, clock synthesizer counters), SR16 and SR17 are S3 test registers. After POST SR14 = 00h (both PLLs powered, internal MCLK and DCLK); POST does not use SR14 bits 0-4, SR16 or SR17 to time or reset the PLLs | T32/64 SR14 ("used for S3 test purposes only"), SR16, SR17 ("reserved for S3 testing") | should | not checked |
| POST-29 | No settling time after an MCLK load is given in the data book. Video memory is not accessed (memory test, mode set clear) until the new MCLK has had time to settle; the time is open question 6, and the wait must not depend on the BIOS timer tick (CONV-6) | T32/64 9.2 ("delayed for a short but variable period of time") | should | not checked |

## Enhanced registers and the graphics engine at POST

| ID | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- |
| POST-30 | Graphics engine reset, with CR40 bit 0 = 1: write 42E8h with bits 15-14 = 10b (reset), then with bits 15-14 = 01b (engine enabled). In both writes bits 11-8 = 0 (vertical sync, engine busy and FIFO interrupts disabled) and bits 3-0 = 1 (clear their status). Project readiness constraint: the MCLK of POST-24 is loaded first (the engine runs on the MCLK) | T32/64 18 (Subsystem Control 42E8h: GE-RST 00 no change, 01 enabled, 10 reset), 9.2 | should | not checked: an emulator test that logs the 42E8h writes |
| POST-31 | 4AE8h = 0000h after POST: enhanced functions off (bit 0 = 0, VGA and planar modes), linear addressing (bit 4) and MMIO (bit 5) through this register off | T32/64 11.1 (wake-up writes 0 to 4AE8h), 18 (Advanced Function Control) | must | not checked |
| POST-32 | BEE8h index D and index E are written before the first graphics engine command, by POST or by whichever call first issues one: index D = D000h (source and destination in the first MB unless E says otherwise), index E = E000h (base address bits 0, RSF 0, clipping inside, fast read/modify/write, colour compare off, 16-bit command registers). These are the T32/64 power-on values, but a warm boot leaves what the last program wrote | T32/64 18 (BEE8h index D power-on D000h, index E power-on E000h); project warm-start policy | should | emu t_engine_init (runs on the Trio64V+, Trio64UV+ and Trio64V2 models only; with `--chip 764` not run: to extend) |
| POST-33 | If the ROM issues graphics engine commands (at POST or in a mode set clear), every command written to 9AE8h has bit 0 = 1, and before the ROM relocks CR40 bit 0, enables linear addressing or returns from the call, it waits until 9AE8h bit 9 = 0 (engine idle). The waits must end on a chip that never reports idle within a bounded time (error return, no hang) | T64-ENG-1, T64-REG-1, T64-REG-2; T32/64 9AE8h | must | not checked: the model counts engine commands (`ge_cmds`) but reads 9AE8h as FFFFh (busy), so a ROM that waits without a bound hangs there |
| POST-34 | POST ends in mode 03h, set as by INT 10h AH=00h AL=03h with the clear (B00 rules of [`docs/bios-rules.md`](../bios-rules.md)), after the S3 registers hold the values of POST-36. Mode 03h is the power-on default mode on a colour display: the IBM BIOS reference, Figure 2-4 notes item 5, page 2-13: "The power-on default mode with a color display attached is 3" (extract [`primary-extracts/ibm-bios-power-on-mode-and-mono-state.md`](primary-extracts/ibm-bios-power-on-mode-and-mono-state.md)) | bios-rules B00-1 to B00-22, BDA-2; IBM power-on mode (the extract) | must | emu t_post (POST returns, INT 10h vector at C000h); VALIDATE 'Mode 03h' (run after POST) |
| POST-35 | Before POST (or any later call) writes a standard VGA register it clears the S3 write locks a warm boot may leave set: CR33 bit 4 = 0 (RAMDAC writes allowed), CR33 bit 6 = 0 (palette and border registers writable), CR35 bits 5-4 = 0 (horizontal and vertical timing registers writable), CR33 bit 1 = 0 (CR07 bits 1 and 6 protected by CR11 bit 7 as on a VGA) | T32/64 11.2.3 table 11-1, CR33, CR35 | must | not checked: an emulator test that sets these bits, calls AH=00h 03h and compares the registers with IBM's (as t_vga_registers does) |

### State of the S3 registers after POST (mode 03h)

POST-36 collects what POST leaves in each S3 register. "Part B" means the VGA mode set of part B
writes the register in every VGA mode and decides its value; the value given is what that mode set
must produce for mode 03h from the data book, and POST must at least not leave a value that breaks it.

| ID | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- |
| POST-36 | After POST the S3 registers hold the values of the rows POST-36a to POST-36z below | T32/64 sections 14-18 (register descriptions and power-on values) | as each row | not checked as a whole: an emulator test reading every row after `m.post()` |
| POST-36a | SR08 = 00h, CR38 = 00h, CR39 = 00h, CR40 bit 0 = 0 (POST-8) | T64-REG-1 | should | as POST-8 |
| POST-36b | SR09 = 00h (bit 7: MMIO-only off) | T32/64 SR9 | should | not checked |
| POST-36c | SRA: bit 6 per POST-17, bit 5 and bits 4-0 = 0 (POST-20), bit 7 open question 5 | T32/64 SRA | as POST-17, POST-20 | not checked |
| POST-36d | SRB = 00h (internal dot clock, no VAFC clock, no feature connector colour mode) | T32/64 SRB | should | not checked |
| POST-36e | SRD = 00h: bits 7-4 = 0 (HSYNC and VSYNC normal; a warm boot after a DPMS off state would otherwise leave the monitor dark), bit 0 = 0 (feature connector off; enabling it forces the 32-bit PD bus of a 1 MB configuration) | T32/64 10.2, SRD, 7.1 | must | not checked: an emulator test that sets SRD = F0h, reruns POST, reads SRD |
| POST-36f | SR10/SR11 the MCLK of POST-23; SR12/SR13 not needed in mode 03h (MISC bits 3-2 select the fixed 28.322 MHz clock) | POST-21 to POST-24; T32/64 9.2, SR12, SR13 | as POST-21 to POST-24 | VALIDATE and S3ROM MCLK lines |
| POST-36g | SR14 = 00h (POST-28); SR15 = 02h (POST-25) | T32/64 SR14, SR15 | as POST-25, POST-28 | not checked |
| POST-36h | SR18 = 00h: bit 7 = 0 (clock doubling off, needed only with CR67 colour mode 0001b), bit 5 = 0 (RAMDAC powered), bits 4-0 = 0 (test functions off); bit 6 (LUT write cycle, power-on 0 = 2 DCLKs) see open question 7 | T32/64 SR18, CLK-3 | should (bit 5: must) | not checked |
| POST-36i | CR31 (part B): bit 3 = 0 (IBM VGA memory mapping), bits 5-4 = 0 (display start bits 17-16), bit 1 = 0, bit 6 = 0 (high speed text font fetch is "only required for DCLK rates greater than 40 MHz"; mode 03h runs 28.322 MHz); bits 0 and 2 are part B's | T32/64 CR31; T64-CLK-2 | must (bit 3), should (others) | VALIDATE 'Mode 03h' (the VGA picture and memory test depend on bit 3) |
| POST-36j | CR32 (part B): bit 4 = 0 (interrupt generation off); bit 6 (wrap at 256 KB) is part B's; reserved bits 0 | T32/64 CR32 | must (bit 4) | not checked |
| POST-36k | CR33 = 00h and CR35 = 00h (POST-35; bit 3 of CR33 = 0 lets the VGA halve VCLK in its 4-bit modes; CR35 bits 3-0, the old bank bits, 0) | T32/64 CR33, CR35, 9.3 | must (POST-35 bits), should (others) | as POST-35 |
| POST-36l | CR34 (part B): bit 4 = 0 in the VGA modes (CR3B not used), bits 2-0 = 0 (PCI master aborts and retries handled during RAMDAC cycles, the power-on behaviour) | T32/64 CR34 | should | not checked |
| POST-36m | CR3A (part B): bit 7 = 0 (PCI read bursts on; setting it needs CR66 bit 7 = 1 first, T64-PCI-1), bit 5 = 0 (DCLK below 40 MHz, T64-CLK-2), bit 4 = 0 (attribute controller in the 4-bit path of the VGA modes), bit 3 = 0 (top of memory access off); bits 2-0 (alternate refresh count) open question 8 | T32/64 CR3A, 7.2; T64-PCI-1, T64-CLK-2 | must (bit 7 order), should (others) | not checked |
| POST-36n | CR40 = 30h if found as the power-on value: bits 7-6 = 0, bit 5 = 1, bit 4 kept, bit 0 = 0 (POST-4, POST-8) | T32/64 CR40 | must (bit 0, bits 7-6 not set), should (others) | not checked |
| POST-36o | CR42 bit 5 = 0 (non-interlaced; CR3C unused); CR43 = 00h (bit 7: no horizontal counter doubling, bit 2: no old CR13 extension) (part B) | T32/64 CR42, CR43 | should | not checked |
| POST-36p | CR45 = 00h: hardware cursor off (bit 0 = 0), bit 4 = 0. CR46-CR4F (cursor position, colours, pattern address) are not written: not used while the hardware cursor is disabled; CR46/47 have a documented 0000h reset value and CR48-CR4F are documented undefined | T32/64 CR45, 11.4.3 | must (bit 0) | not checked |
| POST-36q | CR50 = 00h, CR51 = 00h (engine screen width and pixel length at the power-on values; no CR13 or start address extension bits in the VGA modes, part B) | T32/64 CR50, CR51 | should | not checked |
| POST-36r | CR53 = 00h: bit 4 = 0 (MMIO off; with MMIO on, A8000h-AFFFFh would address the enhanced registers instead of VGA memory), bit 0 = 0 (write per bit off), bit 6 = 0 (no nibble swap) | T32/64 CR53, 13.3 | must (bit 4), should (others) | not checked |
| POST-36s | CR54, CR60 (display FIFO M and N) and CR3B, CR5D, CR5E, CR67: part B. CR67 bits 7-4 = 0000b (colour mode 0) in mode 03h | T32/64 CR54, CR60, CR67; T64-MEM-1 | as part B | part B |
| POST-36t | CR55 = 00h: bit 2 = 0 (a read of 3C8h returns the RAMDAC, not the General Input Port), bit 7 = 0 (VCLK output driven), bit 4 = 0 (MS-Windows cursor format) | T32/64 CR55, 10.3 | must (bit 2), should (others) | not checked |
| POST-36u | CR56 = 00h, CR57 = 00h, CR63 = 00h (no remote or genlock operation; sync outputs as at power-on) | T32/64 CR56, CR57, CR63, 10.6 | should | not checked |
| POST-36v | CR58 per POST-13; CR59/CR5A per POST-11 | T32/64 CR58-CR5A | as POST-11, POST-13 | as POST-11 |
| POST-36w | CR5C (General Output Port): the board's value, a build input (open question 9). The register is user definable and drives the external latch of GD7-0 when written | T32/64 CR5C, 10.4 | note | not checked |
| POST-36x | CR65 = 00h (bit 2 = 0: the setup port is 46E8h); CR66: bit 6 = 0 (pixel address bus driven), bit 7 = 0 (PCI disconnects off; if the ROM ever sets CR3A bit 7, CR66 bit 7 = 1 first), bits 5-0 reserved 0 | T32/64 CR65, CR66; T64-PCI-1 | must (CR66 bit 6), should (others) | not checked |
| POST-36y | CR69 = 00h and CR6A = 00h after the memory test: a non-zero CR69 replaces the display start bits 19-16 of CR31/CR51, a non-zero CR6A the CPU bank bits (part B and C use them in the S3 modes) | T32/64 CR69, CR6A | must | not checked |
| POST-36z | CR36 bits 7-5 per POST-15; CR36 bits 4-0, CR37, CR68: not written (POST-14, POST-18); CR41, CR52, CR6B, CR6C: see CONV-10; CR6D and above: never written (CONV-11) | as named | as named | not checked |

### BIOS data area, vectors and the sign-on at POST

| ID | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- |
| POST-37 | POST sets up the VGA fields of the BIOS data area and the video vectors as [`docs/bios-rules.md`](../bios-rules.md) describes: 0040:0087h-008Ah (BDA-14, BDA-15, BDA-16, BDA-18), 0040:00A8h (BDA-19), INT 10h, INT 1Fh, INT 43h (TAB-28) and INT 42h/INT 6Dh (TAB-30), then the mode 03h of POST-34 sets the per-mode fields (B00-19) | BDA-14 to BDA-19, TAB-28, TAB-30, B00-19 | must | emu t_post (INT 10h vector at C000h); not checked: the whole 0040:0049h-00ABh after POST against the IBM state block of mode 03h |
| POST-38 | POST writes no S3-specific field into the BIOS data area or into memory outside the VGA fields of BDA-20: no public source defines one for an S3 BIOS, and the memory size is reported as POST-19 says | BDA-20; VGADOC S3.TXT (no BIOS data area field) | must | not checked: an emulator comparison of 0040:0000h-00FFh before and after POST, outside the BDA-20 fields |
| POST-39 | POST shows the sign-on on the screen (decision M1-SIGNON, 18 November 2026): an ASCII string in the ROM (ROM-8) identifying the chip (the CR2E/CR30 values of POST-5), the memory size found (POST-15, CR36 bits 7-5), the memory configuration (CR36 bits 3-2 strapping, POST-14: EDO or fast page), and the ROM's version (ROM-8). After it the screen is left as POST-34 sets it (mode 03h, cleared, cursor at row 0 column 0) or the sign-on text stays where the system BIOS continues to write | ROM-8; decision M1-SIGNON | should | not checked: a card boot log of the sign-on text |

### Order constraints at POST

| ID | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- |
| POST-40 | Observe the hardware preconditions named by the affected rules: wake the device before accesses requiring it; unlock protected registers before accessing them; determine identity/configuration before applying chip-dependent limits; complete qualified DRAM initialization and clock readiness before relying on memory; establish usable addressing before memory accesses; enable enhanced-register access before its use; wait for engine idle before clearing CR40 bit 0. Leave the required final POST/mode 03h state and lock state before returning. Independent operations have no prescribed total order. | T32/64 sections 9.2, 11.1, 11.2, 13.1; POST-41's reviewed DRAM requirements; project final-state contract | must | not checked: an emulator write log over POST |

## The Trio64V+ (86C765): milestone 7

Milestone 7 runs one ROM on the 86C764, the 86C765 and the 86C775 ([`docs/clean-room.md`](../clean-room.md)
"Scope"; decision M7-DDC). This section gives the Trio64V+ form of the rules above. "V+" cites the S3
Trio64V+ Integrated Graphics/Video Accelerator data book, DB018-A, July 1995, by section or register
(as T32/64 is cited). A rule of this part that no row below names holds on a Trio64V+ as written. The
86C775 rows are still to be written.

| ID | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- |
| POST-43 | Target for milestone 7: one ROM image for the Trio64 (86C764, 86C764X) and the Trio64V+ (86C765) on PCI. Both answer to PCI vendor 5333h and device 8811h, so the system BIOS runs the same image on either (ROM-2). The Trio32 (86C732) stays outside the target | V+ 23 (Device ID: "the same value for all Trio family products"); ROM-2; milestone scope; project design choice (decision VP-A3, `decisions-milestones-1-4.md`, Q-2026-11-25-3) | must | not checked: the emulator's Trio64V+ model (`--chip 765`) runs POST and INT 10h |
| POST-44 | Identification of a Trio64V+, after CR38 is unlocked (POST-3): CR30 = E1h and CR2E = 11h, as for a Trio64 (POST-5), then CR2F bit 6 = 1. Every CR2F value with bit 6 set is a Trio64V+, whatever its other bits: the data book's own test masks bit 6 alone and says the value "may be different than the 4xH shown". A Trio64 reads bit 6 = 0. CR2F need not equal the PCI revision ID (configuration 08h). Then CR6F bit 0 (strapped, never written) decides: 0 = LPB mode, where the rows of this section apply; 1 = Trio64-compatible mode, where the chip takes the Trio64 rows (VP-SYS-1) and POST uses no LPB-mode function (SR1C, MMFF00, MM81EC, the serial port). The sign-on (POST-39) names a Trio64V+ as such | V+ 13.3, CR2F, CR30 ("Should use CR2D, CR2E and CR2F for chip ID information"), CR6F, table 5-1; VP-ID-1, VP-SYS-1; black-box observations: the project's two Trio64V+ boards read CR2F = 54h on one, and CR2F = 41h with PCI revision 40h on the other, and both strap CR6F bit 0 = 0 | must | not checked: emu `--chip 765` sign-on with CR2F = 40h, 41h and 54h |
| POST-45 | Unchanged on a Trio64V+, by the V+ data book's text for the same registers: the PCI configuration and the linear base (POST-1, POST-9 to POST-13); the unlock and relock (POST-3, POST-4, POST-8; CR39 = A5h also opens CR6F on the V+); the strapped registers, never written (POST-18, and CR6F likewise); the memory test (POST-16, POST-41); the memory clock (POST-21 to POST-29: the same PLL formula and ranges, the same power-up clocks, the same SR15 load paths; VP-CLK-1); the graphics engine (POST-30 to POST-33; CR66 bit 1 is a second engine reset on the V+); the end of POST and the BIOS data (POST-34, POST-35, POST-37 to POST-40, POST-42); and POST-36, except the rows POST-50 gives in their V+ form. The MCLK limits of POST-22 hold: MEM-1's 60 MHz is the V+ limit as well, and the V+ feature list gives 50 MHz for EDO and 1-cycle EDO memory (VP-MEM-3); POST-23's default input of 50 MHz names that figure, and the PLL setting nearest to it is 50.11 MHz. BAR0: the V+ prose maps its upper 6 bits (31-26) to CR59 bits 7-2, its field list names bits 31-23; POST-11 copies the BAR as the system BIOS assigned it, which gives the same CR59/CR5A under either reading | V+ 9.1, 9.2, 13.2, 15, 19, 23, CR39, CR66; MEM-1, PLL-1, PLL-2, REG-1, REG-4, ENG-1, VP-MEM-3, VP-CLK-1 | as each rule | as each rule; emu `--chip 765` |
| POST-46 | Wake-up on a Trio64V+: the V+ data book has no setup-mode sequence (46E8h, 102h); its wake-up program writes 3C3h = 01h (Video Subsystem Enable: bit 0 = 1, VGA display enabled; power-on 00h, display disabled), then programs the CRTC and writes the DAC mask 3C6h = FFh. After POST on a Trio64V+ 3C3h bit 0 = 1, written by POST whatever the sequencer answered before. A ROM that cannot tell the chips apart before the write (the identification of POST-44 needs the unlock) may write 3C3h = 01h on either chip: after a reset a Trio64 has CR65 bit 2 = 0, so 3C3h is not its setup port (T32/64 CR65; open question 3). Whether a Trio64V+ answers at 3C4h/3C5h and 3D4h/3D5h before 3C3h bit 0 = 1 is open question 15 | V+ 13.1, 3C3h; T32/64 CR65; project design choice (the write on either chip) | must (3C3h bit 0 = 1 after POST on a Trio64V+) | not checked: read 3C3h after POST in emu `--chip 765` and on the cards |
| POST-47 | Memory type on a Trio64V+: CR36 bits 3-2 = 00b 1-cycle EDO, 10b 2-cycle EDO, 11b fast page, 01b reserved (VP-MEM-3), where the Trio64 reserves 00b (POST-14). POST reads the bits by the chip and never writes them, and the sign-on (POST-39) names 00b "1-cycle EDO" and 10b "EDO" on a Trio64V+. With 1-cycle EDO, CPU accesses through the linear window use 2-cycle EDO by themselves (VP-MEM-1) | V+ table 5-1, CR36, 7.4; VP-MEM-1, VP-MEM-3; black-box observation: both project Trio64V+ boards strap 00b (2 MB) | must | not checked: emu `--chip 765` sign-on with CR36 bits 3-2 = 00b |
| POST-48 | Memory size on a Trio64V+: POST-15 to POST-17 hold, except that 4 MB is allowed with EDO as well as with fast page memory on PCI: SRA bit 6 = 1 (pin 50 = RAS1) before the 4 MB candidate with either memory type, 0 for 1 and 2 MB; after POST SRA bit 6 = 1 exactly when 4 MB was found. With 4 MB the Trio64-compatible feature connector is never enabled (SRD bit 0 = 0, POST-36e) | V+ 7.1, SRA bit 6, table 5-1; VP-MEM-4 | should (as POST-17) | not checked |
| POST-49 | The Trio64V+ registers the Trio64 does not have, after POST: CR67 bits 3-2 = 00b (Streams Processor off), with bits 7-4 = 0000b (POST-36s), so CR67 = 00h in mode 03h. The LPB off (MMFF00 bit 0 = 0) and MM81EC = 00003000h (all 24 slots to the primary stream, threshold 12, VP-MEM-5): both are their power-on values, and POST writes neither register; whether a warm boot resets them is open question 16. SR1C bits 1-0: the board's value, a build input like CR5C (POST-36w; power-on 00b, effective only in LPB mode; open question 15). SR19-SR1B: the V+ book names the extended sequencer registers SR9-SR1C but describes none of these three, so POST never writes them (CONV-10) | V+ CR67, 22 (MMFF00: power-on 00000000h; "Once enabled, the LPB is reset either by a system reset or via bit 4"), 21 (MM81EC), SR1C, 13.2.3; VP-MEM-5 | must (CR67), should (MMFF00, MM81EC), note (SR1C) | not checked |
| POST-50 | POST-36 rows in their Trio64V+ form. (a) CR53 = 00h: on PCI the V+ powers up with bits 4-3 = 01b (the relocatable memory-mapped I/O in the linear address space, which also takes the 64 KB linear window away, V+ CR58 bits 1-0); POST clears bits 4-3, so bit 4 = 0 (POST-36r) alone is not enough; bit 0 is reserved on the V+. (b) CR58 bit 4 = 0 (POST-13): on PCI the V+ powers up with linear addressing on, which hides A0000h-AFFFFh, so POST writes the bit 0. (c) CR54 bit 2 = 0 with bits 7-3 as POST-36s and part B give them: the V+ M has 6 bits, bit 2 the high one (VP-MEM-5). (d) CR65 bits 4-3 = 00b (no BLANK delay; 10b is for colour mode 12 only); bits 2-0 are reserved on the V+ (no setup port bit), never written, and may read as any value. (e) CR66 bit 3 = 0 as well as bits 6 and 7 (POST-36x); bit 3 = 1 with bit 7 = 0 hangs the system (REG-2), so a ROM that uses bit 3 sets bit 7 first and clears it last. (f) SR15 bits 3 and 2 = 0, within POST-36g's 02h. (g) SRD bit 1 = 0, within POST-36e's 00h (Trio64-type feature connector select, effective only with the LPB off). (h) SR18 as POST-36h: bit 5 = 0 (RAMDAC powered), bit 6 open question 7 and a candidate of open question 15 | V+ CR53, CR58, CR54, CR65, CR66, SR15, SRD, SR18; REG-2; VP-MEM-5 | must ((a) bits 4-3, (b), (e) order), should (others) | not checked: read the rows after POST in emu `--chip 765` |

## Conventions other software relies on

| ID | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- |
| CONV-1 | After POST and a banked mode set, CR59/CR5A retain the PCI linear base established by POST-11; CR58 bit 4 remains clear for the banked mode. A later user of the linear aperture must see the established PCI base | T32/64 CR59-CR5A, CR58 | must | not checked: read CR59/CR5A/CR58 after POST and after 4F02h 101h |
| CONV-2 | After POST and a banked mode set, CR59/CR5A retain the PCI linear base established by POST-11; CR58 bit 4 remains clear for the banked mode (same contract as CONV-1). The ROM does not enable linear addressing by itself in a banked mode | T64-REG-2; T32/64 CR58, CR59-CR5A | must | not checked: as CONV-1 |
| CONV-4 | Project design choice: 32-bit callers: every INT 10h function returns the bits 31-16 of EAX, EBX, ECX, EDX, ESI, EDI, EBP and ESP as the caller gave them, and DS and ES unchanged, unless the function defines a 32-bit or segment result. A function that calls the PCI BIOS restores what that call may change ("EAX, EBX, ECX and EDX may be modified") | AGENTS Clean-room rules: Project choices and Assembly conventions; this specification's explicit register-preservation/bounded-wait policy; VGADOC PCI.TXT (INT 1Ah B109h notes) | must | emu t_windows (the dirty-upper-halves run: callers that pass 32-bit registers) |
| CONV-5 | Project design choice: Every INT 10h function returns when called with interrupts disabled and with no timer tick arriving: no wait (PLL settling, retrace, engine idle) depends on IRQ 0 or the BIOS tick count at 0040:006Ch alone; waits end on a bounded count of I/O reads or on a hardware status | AGENTS Clean-room rules: Project choices and Assembly conventions; this specification's explicit register-preservation/bounded-wait policy | must | emu t_windows (IF = 0, no tick, every call returns) |
| CONV-6 | POST obeys the same: no wait in POST depends on the BIOS tick (the system BIOS may run option ROMs with interrupts off) | Project design choice (as CONV-5); PCI 2.3 6.3.3.1 (no interrupt state is promised to the initialisation code) | should | not checked: run `m.post()` with the model's tick frozen (`m._ticks = lambda: 0`) |
| CONV-7 | After supported graphics calls, AH=00h AL=03h restores the standard mode-03h registers, palette and BIOS state. AL=83h preserves text memory and sets 0040:0087h bit 7 as B00-4 specifies. Hardware DAC width remains 6-bit; implementing 4F08h is not required for this rule | B00-4, B00-11, B00-22 | must | not checked: AH=00h AL=03h after mode 13h and after 4F02h 101h |
| CONV-8 | S3 lock state (project-chosen contract, not a data-book guarantee): every INT 10h call returns with SR08, CR38, CR39 and CR40 bit 0 as it found them (a call that needs S3 registers unlocks them itself and restores the found values before it returns). A call that writes an extended sequencer register (SR09+) re-unlocks SR8 = 06h around that write and restores the found lock value after it, because a write while locked is dropped (REG-4) POST leaves them locked (POST-8). Hardware unlock preconditions remain T64-REG-1 | project rule (AGENTS.md: "new code unlocks itself and leaves the lock as found"); T64-REG-1; `decisions-milestones-1-4.md` | must | S3ROM 'VBE 4F05 regs, SR index, CR6A, planar, LFB' (fail 2: SR08 after 4F05); not checked for CR38, CR39, CR40 and other calls |
| CONV-9 | This ROM chooses to preserve the index registers it touches (at least the sequencer index 3C4h; also 3CEh and the CRTC index at 3D4h/3B4h as found). The standard attribute-controller behavior is specified separately by B00-9 and B10-4. DAC read and write indexes are not covered | project rule (AGENTS.md); `decisions-milestones-1-4.md` | must (3C4h), should (3CEh, 3D4h) | S3ROM 'VBE 4F05 regs, SR index, CR6A, planar, LFB' (fail 2: 3C4h after 4F05) |
| CONV-14 | After POST the index registers point at standard registers, not at a lock key register: 3C4h = 04h (SR04), 3CEh = 06h (GR06) and 3D4h = 0Fh (CR0F). A program that writes 3C5h, 3CFh or 3D5h before setting the index then writes a standard register, as on the cards such programs were written for. The values were observed after DOS had started (DOS prints through INT 10h before a program runs), which CONV-9 does not change | Black-box observation (the three index values a program reads after DOS has started); project design choice (index registers on standard registers, not lock keys); decision IDX-POST | should | not checked |
| CONV-10 | Use no undocumented BIOS-state encoding as a compatibility requirement. A clean implementation may choose and document its own state storage where the public register descriptions permit it. Do not write registers or bits whose hardware function is unresolved (including the disputed CR6B/CR68 fields of T64-MEM-6 until that conflict is settled) | T32/64 CR41, CR52, CR6B, CR6C; T64-MEM-6 | note (free), should (do not write unresolved hardware fields) | not checked |
| CONV-11 | CR6D and every CRTC index from 6Dh up are not Trio64 registers: no state is kept there. The Trio64 decodes CRTC index bits 6-0 only (on the card CR80-CRFF read back as CR00-CR7F), so the ROM never writes a CRTC index of 80h or above (it would change CR00-CR7F) | T32/64 register list (ends at CR6C); chip-rules "Datasheet errors and gaps" (CRTC index aliasing, read on the card) | must | not checked: the emulator models the aliasing (`Machine._ci`); a write log check for indexes 6Dh-FFh |
| CONV-13 | Milestones 1-4 do not implement 4F14h; unsupported VBE functions follow the reviewed general return rule in part C | part C general VBE return rules; `decisions-milestones-1-4.md` | note | not checked: 4F14h returns the unsupported status and changes nothing |

## The option ROM image

| ID | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- |
| ROM-1 | Expansion ROM header: offset 00h-01h = 55h AAh; 02h = the image length in 512-byte units, 40h for 32 KB; 03h = the initialisation entry (called far by the system BIOS, returns far); 18h-19h = the offset of the PCI data structure. The 8-bit sum of all bytes of the length given at 02h is 00h | PCI 2.3 6.3.1.1, 6.3.3.1 and 6.3.3.1.3 | must | S3ROM 'ROM ROM checksum (C000:0000-7FFF) = ' (sum over the 32 KB at C000h, read after POST); not checked in the image: a build test |
| ROM-2 | PCI data structure, DWORD aligned, inside the image: signature "PCIR"; vendor ID 5333h; device ID 8811h (the chip's: the system BIOS matches the ROM to the device by these, T32/64 19); reserved field at PCIR offset 08h = 0000h (formerly the VPD pointer in older revisions); structure length 0018h; structure revision 00h (PCI 2.3 section 6.3.1.2); class code bytes 00h (programming interface), 00h (sub-class), 03h (base class), the chip's hardwired class 030000h; image length 0040h (32 KB, equal to header byte 02h); revision level of the code: the ROM's own, free; code type 00h (x86, PC-AT compatible); indicator 80h (last image); reserved 0000h | PCI 2.3 6.3.1.2; T32/64 19 (Vendor ID 5333h, Device ID 8811h, Class Code 030000h) | must | not checked: read the PCI data structure through header offset 18h and validate the public fields |
| ROM-3 | The 32 KB image is padded to its full 32768 bytes (unused bytes 00h) and the checksum of ROM-1 covers them all | Project fixed 32 KB image policy; PCI 2.3 section 6.3.3.1.3 checksum requirement | must | S3ROM 'ROM ROM checksum (C000:0000-7FFF) = ' |
| ROM-4 | The EEPROM image is 64 KB: the 32 KB image twice, at 0000h-7FFFh and 8000h-FFFFh, byte for byte the same. The chip decodes a 64 KB ROM range (PCI ROM base register at 30h), and a board may map either half of a 64 KB part to it: the DSP-3364P maps the upper half (with zeros there the card stayed dark at POST, #78) | T32/64 10.1.4 ("relocatable 64-KByte video BIOS address range"), 19 (BIOS ROM Base Address); project rule (AGENTS.md: "the 64 KB images ... carry the 32 KB twice"); issue #78 (card observation) | must | not checked: a build test comparing the two halves |
| ROM-5 | Because the PCI data structure declares one 32 KB image with the last-image bit, firmware that reads the ROM through the ROM base register uses the first 32 KB of the window and ignores the copy | PCI 2.3 6.3.1 (image chaining by length and indicator) | note | not checked |
| ROM-6 | If INIT modifies its shadowed image, it must leave a correct byte checksum over the runtime length. This project keeps the size byte 40h and its PCIR structure fixed; PCI 2.3 itself permits a smaller runtime length. | Project fixed 32 KB image policy; PCI 2.3 section 6.3.3.1.3 checksum requirement | must | S3ROM 'ROM ROM checksum (C000:0000-7FFF) = ' (reads the shadowed copy after POST) |
| ROM-7 | The ROM's code and data fit the 32 KB image with real-mode code for a 486 or later: 32-bit registers and operands in real mode are allowed, no instruction newer than the 486 (no CPUID, RDTSC or CMOVcc), and no switch to protected mode (callers may run in virtual-8086 mode); the image runs from C000h after the system BIOS has copied it there | Milestone 1-4 owner decision; the 486 minimum: **project design choice** (CPU-486 in decisions-milestones-1-4.md, 19 November 2026); PCI 2.3 section 6.3.3.1 (VGA execution at C0000h); project image budget | must | the build (size check) |
| ROM-8 | The ROM uses its own identification wording and version. Any project version suffix is an explicit naming policy (AGENTS.md -pN). No reference BIOS wording, "Version " literal, or byte placement in the first 256 ROM bytes is prescribed | project rule (AGENTS.md); `decisions-milestones-1-4.md` | should | not checked: a build or card check of the clean ROM's chosen sign-on |
| ROM-9 | Does a public expansion-ROM standard or a demonstrated client require any additional identification field? Until supported, no such bytes or offset (including an "IBM" mark at 1Eh) are prescribed | `decisions-milestones-1-4.md`; answered 14 November 2026 in open question 13 below: no public standard or demonstrated client requires it | note | not checked |
| ROM-10 | Neither the ROM image nor its source names a BIOS vendor or carries a BIOS vendor's brand or trademark: not the image's strings, and not the source's code, comments, identifiers, file names or build scripts. Both may name the chip maker and the chip ("S3", "Trio64", "86C764X"); the identification text of ROM-8 and POST-39 names them, so that hardware information tools that read the video BIOS text (HWiNFO, for example) identify the card | **project design choice** (decision ROM-NAMES in `decisions-milestones-1-4.md`, 21 November 2026); the chip names: T32/64, PCI-IDS | should | not checked: a build check that searches the built image and the source tree for BIOS vendor names (the list the clean side's own, from its public sources) and fails on a hit |

## Open questions

3. **[Answered - card/bench on the V1-940, 15 November 2026]** (#200 A1) **Setup port after a warm boot.** If a program left CR65 bit 2 = 1, the wake-up port is 3C3h, not
   46E8h, but CR65 can only be read after the unlock, which needs the chip awake. Does a warm boot
   reset CR65 (the data book defines only the power-on reset), and should POST also write the
   wake-up sequence to 3C3h? On a PCI system with another VGA card, 46E8h and 3C3h writes may reach
   that card too. Answered: a warm boot resets CR65 to 00h on the 86C764-P (04h before Ctrl-Alt-Del); POST never writes CR65, so the 00h is the chip's own reset and the 46E8h wake-up suffices. Whether POST should also write 3C3h for multi-card systems stays an open design choice (not measured).
4. **[Answered: 50.11 MHz]** **Default MCLK of the build.** Answered by the owner: 50.11 MHz (POST-23; on
   1 November 2026 it was 59.96 MHz, the data book's 60 MHz, MEM-1). 59.96 MHz and 69.80 MHz (the
   card's stock clock, T64-MEM-7) stay available through the build input.
5. **[Answered - card/bench on the V1-940, 15 November 2026]** (#200 B1) **SRA bit 7 (2-MCLK CPU writes).** The data book says it "improves performance for systems using
   an MCLK less than 57 MHz" and asks for SR15 bit 7 between 55 and 57 MHz with linear addressing. Is
   it allowed above 57 MHz (59.96 or 69.8 MHz through the build input; the default 50.11 MHz is below
   55 MHz), or must it be 0 there? Needs a VRAM test on the card at each clock. Answered: allowed and not needed above 57 MHz on the V1-940 - S3COMPAT /S /V at 50.11, 59.96 and 69.8 MHz with SRA bit 7 clear and set all pass the VRAM test (131 PASS / 0 FAIL each), so the 2-MCLK write cycle is not required up to 69.8 MHz.
6. **[Answered - card/bench on the V1-940, 15 November 2026]** (#200 B2) **PLL settling time.** How long after an MCLK load (SR15 bit 0 or bit 5) may video memory be
   accessed? The data book gives none. A card test: load, then run S3COMPAT's VRAM test at once. Answered: no settling wait is needed - memory is reliable immediately after the PLL load (S3COMPAT VRAM test 131 PASS / 0 FAIL with /D 0 at 59.96 MHz and at 69.8 MHz, and all delays 0-50 ms identical).
7. **[Answered - card/bench on the V1-940, 15 November 2026]** (#200 A2) **SR18 bit 6 (LUT write cycle).** Power-on 0 (2 DCLKs per palette write). Does a 1-DCLK cycle
   matter for any program (fast palette loads), and is it safe at the VGA clocks? No data book
   guidance. Answered: safe at the VGA clocks on the V1-940 - the S3COMPAT /U stress in 101h (64x256 DAC writes with SR18 bit 6 clear and set, VRAM pattern verified after each burst) gives 0 errors both ways.
8. **[Answered - decision B-3: keep IBM's default, CR3A bit 2 = 0, CR11 bit 6 = 0, 3 cycles per line; see MODE-147]** **Refresh in the VGA modes (CR3A bits 2-0).** With CR3A bit 2 = 0 the VGA's CR11 bit 6 sets 3 or
   5 refresh cycles per line; with bit 2 = 1, CR3A bits 1-0 set the count (the data book's 1024x768
   example uses 1 per line). The data book gives no requirement; the DRAMs need their refresh period
   (cycles per line x line rate >= rows / refresh period of the parts fitted). Which setting at POST
   and in the VGA modes?
9. **[Open observation - card/bench (board input); moved to #293]** (#200 A3) **CR5C (General Output Port).** Its bits are "user definable" and drive an external latch whose
   wiring is the board maker's (on S3's design the DDC lines; the card's GOP wiring is still open). Which value must POST write on the DSP-3364P, or should it not
   write CR5C at all? A card configuration input ([`docs/clean-room.md`](../clean-room.md) item 7); the value must come
   from the board, measured or documented. Moved to #293 (bench measurements part 2), 15 November 2026: the board measurement needs a multimeter at the GOP pins.
10. **[Answered - owner decision M1-SIGNON, 18 November 2026]** **Sign-on on the screen.** POST prints the sign-on
    string identifying the chip, the memory size, the memory configuration (the CR36 bits 3-2 type) and the ROM
    version (POST-39). No standard requires it; it is a project choice. No wait for the monitor is added.
12. **[Answered - black-box card/bench survey on the V1-940, 15 November 2026]** (#200 D1) **Programs that rely on the S3 registers staying unlocked.** In the surveyed program set, S3 register access was locked in the snapshots before and after the tools, and no surveyed program required an unlocked return state. This observation supports the project caller-preservation contract in CONV-8; it does not prescribe replacement values for SR08, CR38, CR39 or CR40. Other programs remain a compatibility question.
13. **[Answered - public-source survey, 14 November 2026]** (#200 E1) **Additional identification fields.** Ferraro Table 9.23 describes an IBM compatibility mark in the public VGA ROM layout, but the survey identified no milestone-1-4 client requiring this ROM to reproduce it. ROM-9 remains the project decision: no additional identification bytes or placement are prescribed. The ROM uses its own identification text under ROM-8.
14. **[Project choice, informed by data book behaviour]** **Memory test patterns.** Is there a data book or DRAM reason to prefer particular patterns (for
    example 55h/AAh and their complements) or to test more than one location per page, given the
    page-mode and bus-width behaviour of 1 MB boards strapped for a 64-bit bus?
15. **[Open observation - card/bench (board input); milestone 7]** (Q-2026-11-25-4, part 5) **The
    picture after POST on a Trio64V+ strapped for LPB mode.** A Trio64V+ board strapped for LPB mode
    (CR6F bit 0 = 0, VP-SYS-1) gave sync but a black picture after POST, where the same board, cable
    and monitor show a picture with the board's own BIOS. Which state a program must read after POST
    for the picture to show is not known yet. The data book describes four candidates.
    - **3C3h bit 0 (VGA display enable).** Power-on 00h; bit 0 = 0 is "VGA display disabled". The data
      book's wake-up program writes 3C3h = 01h, then programs the CRTC and writes the DAC mask
      3C6h = FFh. Whether a Trio64V+ also answers at 3C4h/3C5h and 3D4h/3D5h while 3C3h bit 0 is
      still 0 is not stated, so a sequencer that answers after the 46E8h wake-up does not show that
      3C3h bit 0 is 1 (V+ 13.1, 3C3h).
    - **SR1C bits 1-0 with CR5C bits 1-0 (pins 151 and 190).** On PCI, SR1C bits 1-0 = 00b (power-on)
      make pin 151 ENFEAT and pin 190 STWR; 10b and 11b make them GOP0 and GOP1, statically driven
      from CR5C bits 0 and 1 (V+ SR1C, 12.4, table 3-1 GOP[1:0]). A board may wire these pins to its
      own logic; the value it needs is a board input, as in open question 9. Black-box observation:
      on the project's two Trio64V+ boards (both strapped for LPB mode), SR1C reads 02h after POST
      with the board's own BIOS, and on the board with the black picture CR5C reads 03h (bench
      issue #403, 28 November 2026).
    - **SR18 bit 6 (LUT write cycle).** Power-on 0, 2 DCLKs per palette write; 1 selects 1 DCLK (V+
      SR18). It changes the timing of palette writes only. On the Trio64 it is safe either way
      (open question 7).
    - **SRD bits 1-0 (feature connector).** Power-on 00h. Bit 0 = 1 drives ENFEAT (pin 151) low, bit
      1 selects the LPB feature connector instead of the Trio64-type one (V+ SRD, 12.5); POST-36e
      asks for 00h.
    **Bench results (issue #403, 28 November 2026; the owner closed the bench work there).** Black-box
    observations of the clean ROM 0.7.0 (return export 9e) on that board, read with DOS DEBUG and the
    project's VGAREGS after POST in mode 03h. They narrow the question; they do not answer it.
    - The black picture comes at some cold boots and not at others, with the same ROM and the same
      board; once at a cold boot the machine locked up with the black picture. With the board's own
      BIOS the owner has never had a black boot.
    - On a black boot the monitor shows a lit black screen (no "no signal" message): sync and timing
      reach it.
    - On a black boot and a good boot, every sequencer, CRTC, graphics controller, S3 extended and
      PCI register a program reads holds the same value, except registers whose reads change from
      boot to boot on good boots too (SR16, SR17, CR45-CR4F, CR6D). 3C3h reads 01h on both.
    - On both, video memory holds the DOS prompt (attribute 07h) and font plane 2 holds the glyphs
      (cells 00h, 30h, 41h checked); AR10-AR14 read 0Ch, 00h, 0Fh, 08h, 00h.
    - The difference: on a good boot AR00-AR0F read the mode 03h values (00h-05h, 14h, 07h,
      38h-3Fh; IBM VGA) and DAC entries 00h-3Fh read the mode 03h colours. On a black boot AR00-AR0F
      read 00h, every DAC read gives 3Fh, and a mode set (MODE CO80) changes neither and leaves the
      screen black. With all sixteen attribute entries at 00h every character maps to one DAC
      entry, which fits a lit black screen.
    - On a black boot the DAC takes no entry: after the write index is set to 07h and three data
      bytes are written to 3C9h, the write index still reads 07h (the data book's 3C8h description
      has it move on once the third byte is written). 3C7h reads 00h. After CR38 = 48h and CR33 =
      08h, reads of entries 0 and 7 both return the last three bytes written instead of 3Fh, and the
      write index still does not move on. CR33 reads 00h on black boots (neither the RAMDAC write
      lock, bit 4, nor the palette lock, bit 6, is set).
    - None of these, written after POST on a black boot, brought the picture back or made the DAC
      take an entry: 3C3h = 01h; SR18 = 40h; SR18 = 20h then 00h (RAMDAC power-down and back);
      CR33 = 08h (VCLK is the inverted DCLK); SRD = 03h; and, all together, the values the board's
      own BIOS leaves in the sequencer and S3 extended registers after POST. So the fault does not look like a missing register value after POST; it sets in during
      POST, and only another cold boot clears it.
    - A caveat the bench could not remove: a second VGA card (a Trio64 board) was in the same machine
      during these runs, and at some boots that card answered the VGA ports instead. Whether the
      black boots also come with the Hercules board alone is not known.
    What is left for the clean side: which part of POST, run before or while the palettes are first
    loaded, leaves the attribute palette and the DAC look-up table unable to take writes at some
    cold boots on this board. The data book's power-up and initialisation conditions for the
    RAMDAC, the clock synthesizer and the attribute controller are the places to look; a run with
    the Hercules board as the only VGA card would settle the caveat.
16. **[Open observation - card/bench; milestone 7]** (Q-2026-11-25-4) **The LPB and streams registers
    after a warm boot.** MMFF00 (LPB enable, bit 0) and MM81EC (streams FIFO allocation and
    thresholds) power up as 00000000h and 00003000h, and "Once enabled, the LPB is reset either by a
    system reset or via bit 4" (V+ 22). POST-49 has POST leave both at their power-on values without
    writing them. Not known: whether a warm boot (Ctrl-Alt-Del, or a restart from Windows after a
    driver used the LPB or the secondary stream) returns them to those values. Observable: both
    registers read after such a warm boot, before and after POST.
Classified by the owner: every question below is labelled [Answered], [Project choice], [Open decision (owner)] or [Open observation - card/bench], or [Deferred by scope]. None blocks the clean side: it may write correct code with each question so labelled.

## Sources disagree, gaps

- **CR6B bit 7 versus CR68 bit 7.** T32/64 sections 6.2 and 7.1 give "bit 7 of CR6B" the memory data
  bus width ("cleared to 0 (either via power-on strapping of PD23 or by programming)") and table 4-9
  note 3 gives "bits 1-0 of CR6B" the CAS/OE stretch; the strapping table 5-2 and the register
  descriptions put PD23 (bus size) in CR68 bit 7 and the stretch in CR68 bits 1-0, and call CR6B
  "reserved for use by the S3 BIOS". The CR68 reading is the more consistent one (the strapping table,
  the register description and the card's CR68 = 8Dh, bit 7 = 1 with 2 MB, agree), so "CR6B" in 6.2,
  7.1 and table 4-9 is probably a misprint for CR68. This part avoids the question: POST never writes
  CR68 (POST-18) and never writes CR6B (CONV-10). [`docs/chip-rules.md`](../chip-rules.md) T64-MEM-6 records the
  conflict and forbids programming either disputed field.
- **CR36 bits 7-5: strapped or written.** T32/64 5.1 says the S3 BIOS determines it and writes it,
  and that boards for an S3 BIOS need not strap PD7-5. POST-15 follows the data book. Bits 3-2 (type)
  are never written, as [`docs/clean-room.md`](../clean-room.md) "The parts of the clean ROM" (item 1) and AGENTS.md say.
- **Power-on DCLK.** T32/64 9.2 says 25.125 MHz, the SR12 description 25.175 MHz (chip-rules
  "Datasheet errors"); POST does not depend on the difference.
- **SR15 bit 1.** REG-3 is cited from the Trio64V+ book; the Trio32/Trio64 book's SR15 description
  has the same sentence, so the rule is a Trio64 rule too.

## Emulator limits for these rules

The Trio64 model ([`src/emu/vgaemu.py`](../../src/emu/vgaemu.py), `--chip 764`) starts every register at 00h (not the data
book's power-on values: CR40 is 00h there, not 30h), answers CR2D-CR30 and CR36 with fixed values
whatever is written (CR36: the strapped type and the `--vram` size), keeps BAR0 in CR59/CR5A, does not
model missing video memory, bus width, refresh or the PLLs (an MCLK load has no effect), executes no
graphics engine command and reads 9AE8h as an idle engine with an empty FIFO (0400h: bit 10 = 1, bit
9 = 0, the FIFO status bits 0; T32/64 GP_STAT; #382), and starts POST without AX = bus/device/function.
Rules about memory sizing, PLL loading and the engine can be checked there only as register writes,
not as effects.

## Tests to add (traceability)

- An emulator POST state test for `--chip 764`: after `m.post()`, every row of POST-36, SR15 bits
  0, 1, 5 (POST-24, POST-25), the lock (POST-8), CR59/CR5A against BAR0 (POST-11), CR58 bit 4 = 0
  (POST-13), 4AE8h = 0 (POST-31), no write to CR37, CR68, CR6B, CR6D-CRFF or to CR36 bits 4-0 (POST-14,
  POST-18, CONV-10, CONV-11), and the order of POST-40 from a write log.
- The POST stub passing AX = 0048h (POST-1) and a frozen tick during POST (CONV-6).
- An extension of `t_engine_init` to `--chip 764` (POST-32).
- A lock and index test over every INT 10h function, entered locked and unlocked with unusual
  3C4h/3CEh/3D4h indexes (CONV-8, CONV-9).
- A build test: header, PCI data structure, checksum, padding and the two identical halves (ROM-1 to
  ROM-4).
- A model with real memory sizes (POST-15 to POST-17).

## Missing documents

- The S3 Video BIOS and Utilities OEM Guide that T32/64 11.4 refers to (the coding of CR41/CR52 and
  the monitor information bits of CR37/CR68 in S3's BIOS). Confirmed 18 November 2026 (decision
  M1-OEMGUIDE): it is not needed for milestones 1-4 (CONV-10: the ROM does not code CR41/CR52) and is
  not expected to be received; revisit only if a later milestone wants those encodings.

PCI 2.3 section 6.3 (ROM-1, ROM-2, ROM-5, ROM-6, POST-1) is in
[`standards/pci/pci23.pdf`](../../standards/pci/pci23.pdf) with extract
[`primary-extracts/pci-2.3-section-6.3.md`](primary-extracts/pci-2.3-section-6.3.md). The V53C16256H
sheet (POST-41, MODE-130) is in [`datasheets/dram/V53C16256H.PDF`](../../datasheets/dram/V53C16256H.PDF);
the other fitted DRAM sheets (POST-41) are beside it, with extract
[`primary-extracts/dram-power-up-initialization.md`](primary-extracts/dram-power-up-initialization.md).
VGADOC PCI.TXT still covers the PCI BIOS calls and the configuration header, not the ROM format.
