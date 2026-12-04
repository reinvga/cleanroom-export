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

Checked on 2 December 2026 on the ROM of the return export of clean commit
`fd847a9aaa20bde57eb35df55614e7de50b578b6` (`86c764_or_765.vbi`, SHA-256
`ab5bab50c93f7f1f8d17813357f8f14d3803c32a41d8f4beee77b786d0ec550b`), models 86C764-P and Trio64V+, 1 and
2 MB: it meets the rules of every earlier finding but M10F-1 (CONV-9, B01-5, POST-27, POST-34, POST-17,
POST-1, BDA-18, TAB-22, B1A01-1, CONV-14, BDA-14, B1013-2, B01-9, B01-10, B09-10, B09-1, B09-13, VBE-84,
POST-44, POST-39, POST-47, POST-46), so they are taken out. Two findings added on "should" rows:
POST-23 (the MCLK of the default build) and MODE-127 (CR31 bit 2 in the packed and direct colour
modes, which the clean side's question Q-2026-12-01-3 asks about).

On 2 December 2026 the owner withdrew M10F-1 (decision M10F-2: 10Fh may be offered), so the clean ROM of
fd847a9a meets that rule as changed and the row is taken out. The same day the owner made 54.9 MHz the
default MCLK input (decision MCLK-55, POST-23: 54.89 MHz, below the data book's 55-57 MHz range of
T64-MEM-4); the clean ROM of fd847a9a loads 55.04 MHz without an MCLK input, so the POST-23 row stays.
A further check of the same ROM added MODE-137 (all modes) (the display FIFO of 113h and 114h with
1 MB) and widened MODE-127 to every packed and direct colour mode.

Checked on the cards on 3 December 2026 (bench run #411: the same ROM of fd847a9a on two Trio64V+
cards with 2 MB and three Trio64 cards with 1 and 2 MB): POST-23, MODE-127 and MODE-137 (all modes)
hold there with the same values. One finding added: VBE-65 with 1 MB, seen on the 1 MB card and in the
emulator, models 86C764-P and Trio64V+.

On 4 December 2026 the owner allowed CR31 bit 2 = 1 in the packed and direct colour modes (decision
CR31-2, MODE-127), so the clean ROM of fd847a9a meets that rule as changed and the MODE-127 row is
taken out. The same day the owner made the build skip the memory clocks from 55 to 57 MHz (decision
MCLK-SKIP, POST-23): the 55.04 MHz of the POST-23 row lies in that range.

| Rule | Call and inputs | The clean ROM returned | A program must see |
| --- | --- | --- | --- |
| POST-23 | POST of the default build (no MCLK input given); read SR10 and SR11 | SR10 = 46h, SR11 = 79h: 55.04 MHz by POST-21, inside the range from 55 to 57 MHz that POST-23 skips | the setting POST-23 gives for the default input 54.9 MHz: 54.89 MHz by POST-21 |
| MODE-137 (all modes) | 1 MB of video memory, both models; AX=4F02h with BX = 0113h or 0114h; read CR54 | CR54 = 10h (M = 2) | CR54 = 18h (M = 3): the bound of MODE-137 with F = 64, P = 40 MHz (800x600, MODE-119), B = 2 at the MCLK POST loaded (55.04 MHz; 54.89 MHz gives the same M) |
| VBE-65 | 1 MB of video memory, both models; AX=4F02h with BX = 0101h, then AX=4F07h with BL = 00h, CX = 0000h, DX = 3000 (0BB8h), then AX=4F07h with BL = 01h | AX = 014Fh, and the get returns the start as before; with 1 MB every start whose offset is 1 MB or more is refused (DX = 1638 is accepted, DX = 1639 refused); with 2 MB the same call returns 004Fh | AX = 004Fh: the offset 3000 x 640 = 1,920,000 bytes, start 75300h, is inside the 20-bit register range, so the set is accepted although it lies beyond the installed memory (CR0C = 53h, CR0D = 00h, CR69 bits 3-0 = 7h), and the get returns CX = 0, DX = 3000 |

Written 23 November 2026; emptied with the export of 8d8adeb3 on 25 November 2026; five findings added
on 26 November 2026; checked again with the export of 81c6ea15 on 28 November 2026; nine findings added on 28 November 2026
for the rules of the issue 384 decisions (decisions-milestones-1-4.md), which cross with them; all fourteen
checked again with the export of 6f49759a on 28 November 2026; five findings added the same day for the rules of the
decisions M10F-1, DDC-NONE and VP-A3, which cross with them; eighteen taken out with the export of fd847a9a on
2 December 2026 and two added (POST-23, MODE-127); M10F-1 taken out the same day with the decision
M10F-2; POST-23 kept with the decision MCLK-55 (54.9 MHz), MODE-127 widened and MODE-137 (all modes)
added the same day; checked on the cards with bench run #411 and VBE-65 added on 3 December 2026; MODE-127
taken out with the decision CR31-2 on 4 December 2026.
