# Trio64 family: chip rules for video BIOS code

This file lists the rules the S3 datasheets set for software that programs a Trio64-family chip: clock
limits, register values and sequences, and the interface between the PC (PCI, option ROM) and the
card. Every rule has an ID, the chips it applies to, its source and the test that checks it. The test
tools cite these IDs in their comments, so a result line can be traced back to the datasheet sentence
it judges.

The file is also meant as the base of a clean-room description of the chip: what a new BIOS or driver
must do, written from the datasheets alone.

## Conventions

- **Sources.** A rule comes from a datasheet, quoted or paraphrased with its section or table. A rule
  from another public source (the PCI ID database, a VESA standard) is marked *derived* and is never a
  FAIL on its own.
  Each retained rule identifies its public data-book source or explicitly labeled project policy/necessary observation. The milestone copy contains only the rule IDs cleared in this record.
  Nothing here may come from reading a BIOS image (its code, tables or strings) or a driver; such
  findings are implementation knowledge, not chip rules, and stay on the dirty side (the driver
  identification material is in chip-rules-dirty.md).
  The one exception is the section "S3 OEM functions (4F14h)": no datasheet describes them, so it is
  taken from BIOS images, says so, and its entries are not chip rules.
- **Inheritance.** The Trio64V2/DX & GX and the Trio64UV+ books describe only what differs from the
  Trio64V+. A V+ rule that those books do not change applies to them too. Such rules carry no chip
  prefix and say which chips they cover. For example the V2 book does not redefine CR59/CR5A
  (T64-REG-2), CR54 bits other than bit 2 (VP-MEM-5), SR15 bit 7 and SRA bit 7 (VP-MEM-2, T64-MEM-4),
  or CR36 bits 7-5 (T64-MEM-5, from the T32/64 book); those keep their earlier descriptions.
- **IDs.** `PLL-`, `CLK-`, `MEM-`, `REG-`, `ENG-`: rules of more than one chip. Rules of one book:
  `T64-` Trio32/Trio64, `VP-` Trio64V+, `UV-` Trio64UV+, `V2-` Trio64V2/DX/GX, `AV-` Aurora64V+ (the AV
  book below). An ID is never reused
  for another rule.
- **Strength.** *must*: the datasheet says must, never or illegal, or gives a hard limit; a violation is
  a FAIL. *limit*: an electrical maximum that a working card may still exceed; a violation is a WARN
  where the tool says so. *derived*: WARN or INFO.
- **Checked by.** Tool and result bit (VALIDATE POST, VESA mode lines, `tvco`), or an emulator test
  ([`src/emu/tests.py`](../src/emu/tests.py)), or "not checked".
- **Datasheet errors** found while reading are listed at the end, with what the tools assume.

## Documents

| Short name | Document |
| --- | --- |
| T32/64 | S3 Trio32/Trio64 Integrated Graphics Accelerators, March 1995 (two scans: `trio32-trio64-graphics-accelerators-mar1995-...pdf` and `357_86c732-86c764_trio32_64.pdf`, see below) |
| V+ | S3 Trio64V+ Integrated Graphics/Video Accelerator, DB018-A, July 1995 |
| V2 | S3 Trio64V2/DX & GX Graphics/Video Accelerators (preliminary, changes from the Trio64V+) |
| UV+ | S3 Trio64UV+ UMA Graphics/Video Accelerator, DB024-A, March 1996, with the update ER010-B (May 1996) |
| AV | S3 86CM65 Aurora64V+ Dual Display Accelerator, February 1996 (`aurora64vplus_databook.pdf` in [`datasheets/`](../datasheets/)) |
| PCI-IDS | The PCI ID database `pci.ids` version 2026.11.09, [github.com/pciutils/pciids](https://github.com/pciutils/pciids/blob/master/pci.ids), not kept in this repository (SHA-256 of the version cited `78ad8a9c006924ea1ec7932e481eaa4c85ceb7fd59b8722c8a08e2f24fadf90e`; GPL 2+ or 3-clause BSD per the file header; public source for the clean side since 10 November 2026): PCI vendor:device IDs and names, e.g. vendor 5333 "S3 Graphics Ltd." with devices 8811, 8812, 8814, 8901, 8904, 8A13 |
| V864 | S3 Vision864 Graphics Accelerator data book (`86c864_vision864_ocr.pdf`, an OCR scan with a text layer): the chip the Trio64 integrates with the RAMDAC and the clock synthesizer. Used for comparison, never as the source of a rule ("Related chip: the Vision864") |
| V968 | S3 Vision968 Multimedia Accelerator, DB016-A, April 1995 (a scan without text, 95 pages; removed from [`datasheets/`](../datasheets/) on 1 November 2026): the changes from the Vision964 only. Not a Trio64-family chip; used for comparison, never as the source of a rule ("Related chip: the Vision968") |

The datasheets are in [`datasheets/`](../datasheets/). `357_86c732-86c764_trio32_64.pdf` was compared with the
March 1995 book on 28 October 2026: it is another scan of the same book (images only, no text; the
cover, notices and contents pages are missing, 253 instead of 278 pages), with the same sections 1-19,
appendix A and register text. It adds nothing of its own; the T64 rules below marked "added 28 October
2026" were read from it and are in both copies. Rules of the Trio32 alone are left out.

## Interface between the PC and the card

The parts of the system interface the books define beyond plain VGA: identification, PCI
configuration and, on the Trio64UV+, the shared memory (see "Trio64UV+ unified memory" below).

| ID | Chips | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- | --- |
| T64-ID-1 | T32, T64 | PCI device 8811h for both, hardwired; CR2E = 10h Trio32, 11h Trio64; CR30 upper nibble Eh (then CR2D-CR2F hold the ID). PCI revision 00h (class register hardwired to 03000000h). No register at PCI 2Ch | T32/64 11.3, PCI register descriptions | must | [`src/tools/common/chip.inc`](../src/tools/common/chip.inc) |
| VP-ID-1 | V+ | The Trio64V+ data book gives PCI device 8811h, CR2E = 11h, CR30 = E1h, and CR2F with upper nibble 4 and a revision-dependent lower nibble. A recorded Hercules Terminator 64 card has revision 54h; an upper-nibble 4-only classification therefore does not cover that observed card. This observation identifies that card only; classification of other 5xh codes is outside milestones 1-4. | V+ section 13.3, CR2F, CR30; docs/765-rom.md On the cards (observed Hercules revision 54h) | information (public definition and named card observation) | Chip identification observation; other revisions not established here. |
| T64-PCI-1 | T32, T64 | PCI Command register (04h): bit 0 must be 1 for I/O access and bit 1 for memory access; CR66 bit 7 = 1 enables PCI disconnects and must be 1 before CR3A bit 7 (PCI read bursts disabled) is set. A 16-, 24- or 32-bit PCI ROM read needs a ROM access time of 10 SCLKs or less (14 for 8 bits). Added 28 October 2026 | T32/64 6.1.2, 10.1.3, CR3A, CR66 | must | not checked |

## Clock synthesis and colour modes

| ID | Chips | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- | --- |
| PLL-1 | all | f = fREF x (M+2) / ((N+2) x 2^R), fREF = 14.31818 MHz. The books use the wording "should": "Programmed PLL M and PLL N values should be consistent with the following constraints: 1. 135 MHz < (M+2) fREF / (N+2) < 270 MHz; 2. min N >= 1". So the VCO, fREF x (M+2) / (N+2), should lie in 135-270 MHz - minimum 135 MHz, maximum 270 MHz, for the DCLK and the MCLK PLL alike (the design steps repeat it as 135 MHz < 2^R x fOUT < 270 MHz); the DCLK maximum is raised on the V2, see V2-PLL-1. The tools judge a VCO outside the range as fail | V+ 9.1 constraint 1 and design steps; T32/64 9.1 (same wording) | must | VALIDATE POST (MCLK, fail 1), VESA lines (DCLK, fail 200), `tvco` (fail 1) |
| PLL-2 | all | M 1-127 (SR11 / SR13 bits 6-0), N 1-31 (SR10 / SR12 bits 4-0), R 0-3 (bits 6-5): "min N >= 1" | T32/64 section 9.1 and SR10-SR13 | must | N: VALIDATE POST fail 1, VESA lines fail 200 ('PLL N=0') |
| CLK-1 | T32, T64, V+, UV+ | Maximum DCLK per colour mode (CR67 bits 7-4): mode 0 (8 bpp) 80 MHz; mode 8 (two 8-bit pixels per VCLK) 67.5 MHz VCLK, 135 MHz pixel rate; modes 9 and 10 (15/16 bpp) 80 MHz; mode 12 (packed 24) 75 MHz DCLK, 25 MHz pixel rate; mode 13 (24-bit true colour) 50 MHz. The V2 raises modes 0, 9, 10 and 8 (V2-CLK-1) | T32/64 table 8-1, V+ table 8-1 | limit | VESA lines WARN 02 |
| CLK-2 | T32, V+, UV+, V2 | Packed 24 bpp (mode 12, 640x480x24, one pixel per 3 DCLKs): SRB bit 3 = 1, SRB bits 7-4 = 0111b and CR67 bits 7-4 = 0000b; CR65 bits 4-3 = 10b (BLANK delayed 2 DCLKs); no hardware cursor. The CR67 description also lists 0111b as mode 12. On the Trio64 the mode does not exist ("Trio32 only") | T32/64 8.1.4, SRB, CR67; V+ 8.2.4, SRB, CR67 | must | VESA lines fail 200 (SRB 78h, 'packed 24 on a Trio64'); the CR65 bits are not checked |
| CLK-3 | T32, T64, V+, UV+, V2 | Clock-doubled mode 8 (CR67 bits 7-4 = 0001b) needs SR15 bit 4 or bit 6 and SR18 bit 7 (SR15 and SR18 are extended sequencer registers: those writes take effect only while SR8 = 06h, REG-4) | V+ SRB, CR67, SR15 | must | VESA lines fail 200 |
| CLK-7 | T32, T64, V+, UV+, V2 | Two different divide-by-2 bits: SR15 bit 4 (DCLK/2, "Divide DCLK by 2", T32/64 14-15) divides DCLK itself, so everything clocked from DCLK follows: VCLK (for most modes generated directly from DCLK, 9.3, the clock that latches pixels into the RAMDAC) and the CRTC's character clock (which is DCLK unless SR01 bit 3 is set); SR01 bit 3 (DCK 1/2, T32/64 14-6: "internal character clock = 1/2 DCLK") halves only the CRTC's character clock, not VCLK. A mode whose pixels must run at DCLK/2 (VESA 10Dh-10Fh, 320x200 direct colour at a 25 MHz DCLK) needs SR15 bit 4, not SR01 bit 3 (SR15 is an extended sequencer register, so the write needs SR8 = 06h around it, REG-4). 9.3 documents SR15 bit 4 for colour mode 0001 (clock doubling, bit 4 or bit 6) and for the 4-bit modes with AR10 bit 6 (256 CLR) = 1 / CR3A bit 4 = 0 and CR33 bit 3 = 0 (CR33 bit 3 selects the VCLK source, 15-4). Added 11 November 2026 | T32/64 SR15 bit 4 (14-15: "Divide DCLK by 2"), 9.3 ("VCLK is the signal used to clock pixel data into the internal RAMDAC ... divided by two via bit 4 of SR15"), CR33 bit 3 (15-4), AR10 bit 6, SR1 bit 3 (14-6); V+ SR15, SR1 (register descriptions) | must | VALIDATE predict and the emulator frame math (SR15 bit 4 halves the clock, SR01 bit 3 only the character clock); card #247/#238 (with SR01 bit 3 set at p2-p7, the CRTC ran halved but the 16/32 bpp pixels ran at the undivided DCLK; with SR15 bit 4 set at p10 the whole display ran at DCLK/2 - 31.2 kHz line rate with valid sync, so the CRTC side follows the divided DCLK as the register description says - 10Dh/10Eh correct at the 525-line frame, 10Fh blank there; at p11 the modes keep the 449-line frame, matching the stock BIOS's configuration that displays all three correctly on the Eizo) |
| T64-PLL-1 | T32, T64 | Loading: with SR15 bit 5 = 0, a new MCLK takes effect after a 1 is written to SR15 bit 0, which "must then be cleared to 0 to prevent repeated loading"; a new DCLK needs SR15 bit 1 = 1 and 3C2h bits 3-2 = 11b. Toggling SR15 bit 5 (0, 1, 0) loads both at once (REG-1). After power-up every MCLK change goes through SR10/SR11, every DCLK other than the two VGA clocks through SR12/SR13. Added 28 October 2026 | T32/64 9.2, SR10-SR13, SR15 | must | not checked (REG-1 is); card evidence: memory reliable immediately after the PLL load - the VRAM test passes with no wait at 59.96 and 69.8 MHz on the V1-940 (#200 B2) |
| T64-CLK-1 | T32, T64 | Power-on clocks: MCLK 45 MHz; DCLK 25.175 MHz with 3C2h bits 3-2 = 00b and 28.322 MHz with 01b, loaded into SR12/SR13 automatically. Added 28 October 2026 | T32/64 9.2, SR10-SR13 | information | not checked |
| T64-CLK-2 | T32, T64 | CR31 bit 6 (high speed text font fetch) and CR3A bit 5 (high speed text font writing) are "only required for DCLK rates greater than 40 MHz". Added 28 October 2026 | T32/64 CR31, CR3A | information | not checked |
| CLK-6 | all | fDCLK >= 1/2 fSCLK (the PCI clock) "to ensure valid writes to the PLLs" | clock table note 1 | limit | not checked |

## Memory

| ID | Chips | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- | --- |
| MEM-1 | T32, T64, V+, UV+ | MCLK cycle at least 16.67 ns (60 MHz) on the Trio32/64 and Trio64V+, 15 ns (66.67 MHz) on the Trio64UV+. The V+ feature list gives 50 MHz for EDO and 1-cycle EDO memory. The DSP-3364P optional overclock policy is separately T64-MEM-7; it is not a data-book rating. | T32/64 and V+ table 4-6, UV+ table 6-7, V+ section 1 | must (cycle time) | VALIDATE POST fail 2 |
| T64-MEM-1 | T32, T64 | The display FIFO "must never underrun" (the display is corrupted). CR54 bits 7-3 (M) = number of 8-byte memory cycles for other uses than FIFO filling - 1, to be maximised without an underrun; the fill bandwidth is 120 MB/s with 1 MB, 240 MB/s with 2 or 4 MB (Trio64: 32 or 64 bits by 16 positions). "The M and N parameters [CR54, CR60] should only be changed with the screen turned off" (SR01 bit 5 = 1). Added 28 October 2026 | T32/64 7.4, CR54, CR60 | must (underrun), should (screen off) | not checked |
| T64-MEM-2 | T32, T64 | CR3B (start display FIFO fetch, bit 8 in CR5D bit 6) "must lie in the horizontal blanking period and is typically 5 less than the value programmed in CR0"; it takes effect only with CR34 bit 4 = 1. The CR3B prose calls it bit 9, but also specifies a 9-bit value with eight low bits; the CR5D bit 6 definition explicitly names CR3B bit 8. Added 28 October 2026 | T32/64 7.4, CR3B and CR5D, table in 11.4.2 | must | not checked |
| T64-MEM-3 | T64 | EDO memory only for 1 or 2 MB; "fast page mode memory is required for 4-MByte configurations", and SRA bit 6 (pin 50 is RAS1) must be 1 for 4 MB of fast page memory. Pin 50 is RAS1 only with CR36 bit 2 = 1 (fast page) and SRA bit 6 = 1, and selects the upper 2 MB; with EDO (CR36 bit 2 = 0) it is OE1, and with fast page and SRA bit 6 = 0 a second OE0, so one 2 MB board takes either memory type. The Trio64 should not be strapped for a 32-bit PD bus with more than 1 MB, "as this will prevent correct memory size detection by the BIOS". Added 28 October 2026; pin 50 added 30 October 2026 | T32/64 7.1, table 3-1 (RAS1, OE1), SRA | must | not checked on a card; the emulator straps a 4 MB Trio64 as fast page ([`src/emu/vgaemu.py`](../src/emu/vgaemu.py)) |
| T64-MEM-5 | T32, T64 | CR36 bits 3-2 (strapped): 10b EDO, 11b fast page, 00b and 01b reserved. CR36 bits 7-5, the memory size: 000b 4 MB (Trio64 only), 100b 2 MB, 110b 1 MB, 111b 0.5 MB (Trio32 only), the others reserved. The Trio32 takes 0.5, 1 or 2 MB on a 32-bit PD bus (16 bits for 0.5 MB), fast page or EDO, its pin 50 always RAS1 for the second MB; the Trio64 1, 2 or 4 MB (T64-MEM-3). "The S3 BIOS determines this value directly and writes it to CR36 bits 7-5 after reset", so the strapping of bits 7-5 does not matter with an S3 BIOS. Added 30 October 2026 | T32/64 CR36, 5 (strapping), 7.1, table 7-1 | must | S3ROM memory type INFO (bits 3-2); the emulator models ([`src/emu/vgaemu.py`](../src/emu/vgaemu.py), no 4 MB Trio32); the size code is not judged |
| T64-MEM-6 | T64 | T32/64 sections 6.2 and 7.1 and table 4-9 assign the PD-bus-width and memory-control stretch fields to CR6B, while the register list marks CR6B reserved and the strapping table 5-2 and CR68 description assign these functions to CR68. Treat the location as unresolved; do not program either disputed field until the conflict is resolved for the target chip. A 32-bit PD bus supports at most 1 MB according to section 7.1 | T32/64 6.2, 7.1, table 4-9, table 5-2, CR68 and CR6B descriptions | note (source conflict) | not checked |
| T64-MEM-7 | T64 | Project/board MCLK policy (not a public chip rating): the data book maximum remains 60 MHz (MEM-1). Optional builds may use up to 70 MHz on the ExpertColor DSP-3364P as an explicit board overclock (that card has been observed at 69.8 MHz with PLL M=37,N=2,R=1 => 14.31818*(37+2)/((2+2)*2) = 69.8011275 MHz). Do not state an 86C764X datasheet rating from vgamuseum or treat 70 MHz as a universal chip limit. Above 70 MHz only with an explicit overclock flag | MEM-1; DSP-3364P board observation; `docs/cleanroom/decisions-milestones-1-4.md` | limit (project policy) | VALIDATE/S3ROM MCLK lines |

## Registers

| ID | Chips | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- | --- |
| REG-1 | all | SR15 bit 5 (immediate MCLK/DCLK load) is written 1 then 0: "This register must never be left set to 1" | T32/64 and V+ SR15 | must | VESA lines fail 1000 |
| REG-3 | all | SR15 bit 1 (DCLK load enable) "should be programmed to 1 at power-up ... and then left at this setting" | T32/64 section 9.2 and SR15 | should | not checked |
| REG-4 | all | While SR8 does not hold the unlock code xxxx0110b (06h), writes to the extended sequencer registers are ignored: SR9 and above keep their value (SR9-SR18 on the T32/64, SR9-SR1C on the V+, SR9-SR6F on the UV+), SR15 among them, and no error is signalled. Software that writes one of them outside an unlocked window (after the relock at the end of the call that programs the chip, for example) must write SR8 = 06h before that write and a relock value that changes a significant bit of the key (00h) after it | V+ DB018-A 16.2 SR8 (16-9); T32/64 14.2 SR8 (14-13) and 11.2.1; UV+ SR8; extracts [`cleanroom/primary-extracts/trio64vplus-16.2-sr8-lock.md`](cleanroom/primary-extracts/trio64vplus-16.2-sr8-lock.md), [`cleanroom/primary-extracts/trio32-64-14.2-sr8-lock.md`](cleanroom/primary-extracts/trio32-64-14.2-sr8-lock.md) | must | emulator (the lock is modelled on every chip, the V2 included: a locked write to SR9+ is dropped, #297); card #247: an SR15 bit 4 write made while SR8 was locked read back 03h and the mode ran at the doubled line and frame rate (119.3 Hz instead of 59.7 Hz at the p8-p10 frame); at p10 the same write with SR8 = 06h around it latched (SR15 = 13h, 59.6 Hz measured; 69.8 Hz at the 449-line frame from p11). Added 11 November 2026 |
| T64-REG-1 | T32, T64 | Unlock: CR38 = 01xx10xxb (48h) opens CR30-CR3F, CR39 = A5h opens CR40-CRFF and CR36, CR37, CR68; CR40 bit 0 = 1 (read-modify-write) enables the enhanced command registers; SR08 = xxxx0110b opens SRD and the other extended SR (only bits 3-0 are the key; bits 7-4 are reserved - the 14-9 bit diagram shows R - and do not read back as written on the 86C764X card: 06h written, 46h read, #237). Relock: write a code that changes a significant bit (00h) and clear CR40 bit 0 by read-modify-write, only when the graphics engine is idle (9AE8h bit 9 = 0). Added 28 October 2026 | T32/64 11.2, 14.2 SR8 (14-9) and Table A-1, CR38, CR39 | must | emulator (the trio64 model reads SR8 bits 3-0 as written and bits 7-4 as the 86C764X card shows them, 06h written -> 46h read, #297); card #237 |
| T64-REG-2 | T32, T64 | Enhanced mode must be on before linear addressing is enabled (CR58 bit 4 or 4AE8h bit 4), and the graphics engine should be idle (9AE8h bit 9 = 0). CR59/CR5A bits 31-23 are shared with PCI base address 0: program them through PCI, and write CR59/CR5A by read-modify-write without changing them. Added 28 October 2026 | T32/64 13.1, CR59-CR5A | must, should | not checked |
| T64-ENG-1 | T32, T64 | Drawing command 9AE8h bit 0 "must always be programmed to 1". Added 28 October 2026 | T32/64 9AE8h | must | not checked |
| ENG-2 | T32, T64, V+, UV+, V2 | The display bitmap is updated in one of two ways: the CPU writes to display memory directly (linear addressing in enhanced modes, paging in VGA modes), or the CPU issues commands to the Graphics Engine, which then writes the pixels. A rectangle fill (drawing command 9AE8h bits 15-13 = 0010b) fills a defined rectangle with a solid colour; on the V+ and its descendants all CPU data for the engine moves through the Pixel Data Transfer registers E2E8h/E2EAh, so a fill costs the CPU the command and one colour value, not one PCI write per pixel. Added 11 November 2026 | T32/64 13 (introduction), 13.1, 13.3.3 9AE8h CMD-TYPE 0010 = Rectangle Fill; V+ 15.2; extract [`primary-extracts/trio32-64-enhanced-mode-graphics-engine.md`](cleanroom/primary-extracts/trio32-64-enhanced-mode-graphics-engine.md), [`primary-extracts/trio64vplus-15.2-engine-access.md`](cleanroom/primary-extracts/trio64vplus-15.2-engine-access.md) | information | not checked |
| ENG-3 | T32, T64, V+, UV+, V2 | The Graphics Engine busy flag, 9AE8h bit 9, "should be verified to be 0 (not busy)" before the engine is used and before linear addressing is enabled. Added 11 November 2026 | T32/64 13.1, 11.2.2 | should | not checked |
| ENG-4 | T32, T64, V+, UV+, V2 | Engine writes to display memory do not cross the PCI bus: the engine is inside the chip and shares the display FIFO with CPU accesses ("CPU accesses" and "Graphics Engine accesses" are the two sources into the same FIFO towards memory); only CPU writes are PCI memory cycles, one per store over the bus (Fig 1-1, section 6.1). "In general, large image transfers to display memory can be performed faster using the Graphics Engine and memory-mapped I/O transfers": the book's expectation for an engine fill, not a promised time. Added 11 November 2026 | T32/64 Fig 1-1, 6.1, 7.4, 13, 13.1; V+ 15.2; the extracts above | information (the path), should (the faster expectation) | not checked |
