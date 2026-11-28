# Findings on the clean ROM

What the dirty side found when it checked the clean ROM of a return export, in the form
[return-export.md](return-export.md) RX-27 sets: the rule that fails, the call and its inputs, what
the clean ROM returned, and what a program must see. A finding is behaviour only. It says nothing
about how any BIOS is built and suggests no change to the clean ROM's code. The rule it names is the
requirement; the finding only points at it. A finding is taken out of this list once a later return
export shows the clean ROM meeting the rule.

Checked: the ROM of the return export of clean commit `8d8adeb317469bd703c3ae623f6b7aef4131f894`
(`86c764p.vbi`, SHA-256 `08e6b05046f426f211ce269483bd44a5ee88e83fbf854fd5800e5890469177dd`), in the
emulator, model 86C764-P, 2 MB, on 25 November 2026. It meets every rule of the earlier findings
(MODE-23, MODE-28, TAB-31, B09-12, B01-7, BDA-20, MODE-113 (all modes)), so they are taken out.

Checked again with a wider set of probes on 26 November 2026 (the same ROM, models 86C764-P and
86C764, 1, 2 and 4 MB). Each finding below was reproduced by two independent probes.

Checked again on 28 November 2026 on the ROM of the return export of clean commit
`81c6ea155f8633bf49e6cb7f405106d54c4bcb99` (`86c764p.vbi`, SHA-256
`607c912f0954fb3bc727608ed4081b67399cefd5789674f6f2cd54740a84b384`), model 86C764-P, 2 MB: every
finding below still holds, with the same values.

Checked again on 28 November 2026 on the ROM of the return export of clean commit
`6f49759adb5ece92413ca21aa3e9fc94bde62dde` (`86c764p.vbi`, SHA-256
`f816b36eceb317fefce612675b22a9a95c768c4b3ef86b26b97c22f89428056f`), model 86C764-P, 1 and 2 MB:
every finding below still holds, the nine of the issue 384 decisions included, with the same values.

Checked on 28 November 2026 against the rules of the decisions M10F-1, DDC-NONE (VBE-84) and VP-A3
(part A POST-39, POST-44 to POST-50), the same ROM (6f49759a), models 86C764-P and Trio64V+, 2 MB: the
five findings in the last rows below. It meets POST-49 (CR67 = 00h) and POST-50 (CR53 = 00h and
CR58 bit 4 = 0 after POST, also from the Trio64V+'s PCI power-on values CR53 = 08h and CR58 = 10h),
and on the card MODE-152 (bench run #391) and WINB-1 (VBE-32, VBE-50).

| Rule | Call and inputs | The clean ROM returned | A program must see |
| --- | --- | --- | --- |
| CONV-9 | mode 03h, 07h or 01h; port 3C4h set to 1Dh by the caller; then AH=06h AL=01h BH=07h CX=0000h DX=184Fh, or AH=09h AL=41h BX=0007h CX=2, or AH=0Ah AL=41h CX=2, or AH=0Eh AL=41h or 0Dh BL=07h, or AH=13h | 3C4h = 02h after the call | 3C4h = 1Dh, as the caller left it |
| B01-5 | AX=1200h BL=34h (emulation on); AH=00h AL=03h; AX=1112h BL=00h (8-line cell, 80x50); AH=01h CX = 0104h, 0005h, 0306h, 0D0Eh or 0E0Fh; or, in the 200-line mode 03h (AX=1200h BL=30h AL=00h before the mode set), CX = 0004h, 0306h or 0506h | CR0Ah/CR0Bh = CH/CL as given (01h/04h, 00h/05h, 03h/06h, 0Dh/0Eh, 0Eh/0Fh; at 200 lines 00h/04h, 03h/06h, 05h/06h) | the adjustments of the cursor types for an 8-line box: full block 01h/07h and 00h/07h, half block 04h/07h, and no start or end line beyond line 7 (at 200 lines 00h/07h, 04h/07h, 06h/07h) |
| POST-27, POST-34 | after POST: AH=00h AL=13h, SR10/SR11 = 22h/33h, SRD = F0h; then the initialisation entry C000:0003h called again with AX = 0048h while INT 10h still points into the ROM | the call returns at once: mode 13h stays, SR10/SR11 = 22h/33h, SRD = F0h | the POST of every call: the MCLK of POST-23 loaded, SRD = 00h, mode 03h |
| POST-17 | EDO strapping (CR36 bits 3-2 = 10b), 1 MB or 2 MB, SRA = 40h or C0h before POST | SRA bit 6 = 1 after POST | SRA bit 6 = 0 (4 MB not found, and never set with EDO) |
| POST-1 | POST with AX = 0000h or 0050h, where configuration offset 00h reads FFFFFFFFh or another vendor's ID; CR5A = 7Fh or 55h before POST | CR5A = 00h after POST (CR59 left as found) | CR59 and CR5A both left as found |
| BDA-18, TAB-22 | after POST (colour display): 0040:008Ah, and the DCC table through 0040:00A8h, offset 10h, offset 02h | 0040:008Ah = 00h; a table of one entry, stored as the bytes 08h 00h | 0040:008Ah = 0Bh; the 16 entries of TAB-22 in their order, the pair of entry 0Bh stored as 00h 08h |
| B1A01-1 | AX=1A01h with BX = 0007h or 0108h (pairs of the table), then AX=1A00h; AX=1A01h with BX = 0801h (not in the table) | AL = 01h; 0040:008Ah stays 00h; AX=1A00h returns BX = 0008h | AL = 1Ah; 0040:008Ah = 0Dh and 0Ch, AX=1A00h returns the pair given; for 0801h AL = 1Ah and nothing recorded |
| CONV-14 | after POST: read 3C4h, 3CEh and 3D4h | 08h, 08h and 39h | 04h, 06h and 0Fh |
| BDA-14 | AH=00h AL=07h, then AL=0Fh, then AL=03h; read 0040:0087h | 60h after each | 62h after 07h and 0Fh (bit 1 = 1), 60h after 03h |
| B1013-2 | mode 12h; AX=1013h BX = 0100h, 0F01h, 0000h, then 0201h; AX=1007h BL=14h | BH = 0Bh | BH = 08h (AR14 bits 1-0 = 0 with four pages) |
| B01-9 | AX=1200h BL=34h (emulation on); AH=00h AL=03h or 07h (400 lines); AH=01h CX = 0E0Fh or 0F0Fh, or CH = 03h-07h or 09h-0Ch with CL = 0Fh | 0Dh/0Eh and 0Eh/0Eh; 08h/0Fh for the others | CX as given (0Eh/0Fh, 0Fh/0Fh; CH/0Fh) |
| B01-10 | emulation on; mode 03h at 400, 350 or 200 lines (AX=1200h BL=30h AL=02h, 01h or 00h before the mode set); AH=01h CX = 0201h, and at 400 lines also 0706h, 0F08h, 1F10h | 02h/01h in every cell; at 400 lines 0Fh/0Eh, 0Fh/0Eh, 1Dh/0Eh | 01h/0Fh, 01h/0Dh, 01h/07h; at 400 lines 06h/0Fh, 08h/0Fh, 10h/0Fh |
| B09-10, B09-1 | modes 04h, 06h, 11h, 12h, 13h; cursor of page 0 at row 2 column 3, of page 1 at row 5 column 7 (and page 2 at row 10 column 11); AH=09h AL=41h CX=1 with BH = 01h (and 02h) | the character at the cursor of page BH | the character at row 2 column 3, the cursor of page 0, and nowhere else |
| B09-13 | mode 13h; AH=09h AL=41h BL=03h CX=1 with BH = 01h or 05h | background pixels of the cell 00h | background pixels 01h and 05h (colour BH) |
| M10F-1 (MODE-102 (all modes), VBE-10) | AX=4F00h; AX=4F01h CX=010Fh; models 86C764-P and Trio64V+, 2 MB | 10Fh in the 4F00h mode list; 4F01h for 10Fh AX = 004Fh | 10Fh not in the list; 4F01h and 4F02h for 10Fh AX = 014Fh |
| VBE-84 | AX=4F15h BL=00h; models 86C764-P and Trio64V+ (no DDC lines) | AX = 014Fh | AX = 004Fh, BX = 0000h |
| POST-44, POST-39 | POST on the Trio64V+ model (CR2E = 11h, CR30 = E1h, CR2F = 40h or 54h) | sign-on names the chip "Trio64 86C764" | the chip identified and named as a Trio64V+ |
| POST-47, POST-39 | POST on the Trio64V+ model with CR36 bits 3-2 = 00b, 2 MB | sign-on gives no memory type | sign-on names 1-cycle EDO |
| POST-46 | POST on the Trio64V+ model, whose sequencer answers after the 46E8h wake-up | no write to 3C3h | 3C3h = 01h after POST (bit 0, VGA display enabled) |

Written 23 November 2026; emptied with the export of 8d8adeb3 on 25 November 2026; five findings added
on 26 November 2026; checked again with the export of 81c6ea15 on 28 November 2026; nine findings added on 28 November 2026
for the rules of the issue 384 decisions (decisions-milestones-1-4.md), which cross with them; all fourteen
checked again with the export of 6f49759a on 28 November 2026; five findings added the same day for the rules of the
decisions M10F-1, DDC-NONE and VP-A3, which cross with them.
