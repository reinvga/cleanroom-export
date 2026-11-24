# Findings on the clean ROM

What the dirty side found when it checked the clean ROM of a return export, in the form
[return-export.md](return-export.md) RX-27 sets: the rule that fails, the call and its inputs, what
the clean ROM returned, and what a program must see. A finding is behaviour only. It says nothing
about how any BIOS is built and suggests no change to the clean ROM's code. The rule it names is the
requirement; the finding only points at it. A finding is taken out of this list once a later return
export shows the clean ROM meeting the rule.

Checked: the ROM of the return export of clean commit `7c91c3013bb9c305a481c0e8249685b448772617`
(`86c764p.vbi`, SHA-256 `c21ac50d5acadf49c791aa587d4b6ad7251fff86af699ca820bc20730864c264`), in the
emulator, model 86C764-P, 2 MB, on 24 November 2026. The findings of MODE-23, MODE-28, TAB-31, B09-12,
B01-7 and BDA-20 held for the ROMs of the exports of clean commits `29bdbae147d0047efe1d82f4527f60121ba4c73d`
(B09-12 not checked then), `4fc1e3fef2a6e468b38000f3eba4caa126110987` and
`4da2090b9142cf0c4e06e927ab56878faab04b25` (B01-7 and BDA-20 from that one) as well; those of
MODE-113 (all modes) are new with this export.

| Rule | Call and inputs | The clean ROM returned | A program must see |
| --- | --- | --- | --- |
| MODE-23 | AH=00h, AL = 0Dh or 10h | GR07 = 00h | GR07 = 0Fh |
| MODE-23 | AH=00h, AL = 11h | GR07 = 00h | GR07 = 01h |
| MODE-28 | AH=12h BL=30h AL=00h (200 lines), then AH=00h with AL = 00h or 01h | CR0F = 31h | CR0E = CR0F = 00h |
| MODE-28 | AH=12h BL=30h AL=00h, then AH=00h with AL = 02h or 03h | CR0F = 59h | CR0E = CR0F = 00h |
| TAB-31 | the video parameter table through 0040:00A8h, entries 00h and 01h, byte 19h (CR0F) | 31h | 00h |
| TAB-31 | the same, entries 02h and 03h, byte 19h | 59h | 00h |
| B09-12 | AH=00h AL=06h or 11h; AH=02h BH=0 DX=0000h; AH=09h AL=41h BL=00h CX=1; AH=08h BH=0 | the cell blank, AL = 00h | the character drawn, AL = 41h |
| B09-12 | the same in mode 06h with BL = 02h | the cell blank, AL = 00h | the character drawn, AL = 41h |
| B09-12 | the same in mode 11h with BL = 01h | the character's pixels in plane 0 only | the character's pixels in every plane (pixel value 0Fh) |
| B09-12 | the same in mode 11h with BL = 02h | the character's pixels in plane 1 only | the character's pixels in every plane |
| B09-12 | in 06h or 11h, AH=09h AL=41h BL=00h CX=1, then AH=09h AL=41h BL=81h CX=1 at the same cursor, then AH=08h | the character drawn, AL = 41h | the cell blank, AL = 00h |
| B01-7 | AX=1200h BL=34h (emulation on) or AX=1201h BL=34h (off); AH=00h AL = 03h or 07h; AH=01h CX=2000h | CR0Ah = 20h, CR0Bh = 00h | CR0Ah = 1Eh, CR0Bh = 00h |
| B01-7 | the same with CX = 2607h, 2F0Fh or 3F00h | CR0Ah = CH, CR0Bh = CL | CR0Ah = 1Eh, CR0Bh = 00h |
| B01-7 | AX=1200h BL=34h (emulation on); AH=00h AL = 03h or 07h; AH=01h CX=4607h | CR0Ah = 0Dh, CR0Bh = 0Eh | CR0Ah = 46h, CR0Bh = 07h |
| BDA-20 | POST, with 0040:00F0h-00FFh zero before it | 0040:00F8h = 4Dh, 0040:00FFh = 01h | 0040:00F0h-00FFh unchanged (all 00h) |
| BDA-20 | any INT 10h call (for example AH=0Fh, AH=03h, AX=1A00h, AH=0Eh, AH=00h, AX=4F00h) | 0040:00F8h one higher after each call | 0040:00F0h-00FFh unchanged |
| MODE-113 (all modes) | AX=4F02h BX = 0113h or 0114h | the horizontal sync 31 character clocks long (124 pixels) | 32 character clocks (128 pixels, DMT's 800x600 sync) |
| MODE-113 (all modes) | AX=4F02h BX = 0116h or 0117h | the horizontal sync 31 character clocks long, the horizontal blank 63 | sync 32 character clocks (128 pixels), blank 64, CR5D bits 3 and 5 = 0 |

Written 23 November 2026; the export of 7c91c301 added on 24 November 2026.
