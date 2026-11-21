# Clean-room specification, part C: VBE 1.2 and the S3 extensions (Trio64)

Milestones 1-4 provide the reviewed 4F00h, 4F01h queries for 100h/101h, 4F02h set of 101h, 4F05h and its far entry, and general status/index contracts. Other functions and modes are deferred. The ROM is written from scratch.

The register timings of 101h (CRTC, PLL, FIFO) are part B's; the standard INT 10h functions are in
[`docs/bios-rules.md`](../bios-rules.md); the data book rules in [`docs/chip-rules.md`](../chip-rules.md). The rows for the
other functions and modes, the S3 mode numbers and 4F14h, kept for later milestones, are in "Later
milestones" at the end; they are not reviewed for milestones 1-4 and do not cross.

## Conventions

- **Sources.** Short names:

  | Short name | Document |
  | --- | --- |
  | VBE12 | VESA Super VGA BIOS Extension, Standard VS911022, 22 October 1991, VBE version 1.2 ([`standards/vesa/vbe12.txt`](../../standards/vesa/vbe12.txt); extract [`primary-extracts/vbe-1.2-status-and-ah0f.md`](primary-extracts/vbe-1.2-status-and-ah0f.md)); cited by its section numbers (4 mode numbers, 5 windows, 6.1 status, 6.2-6.10 functions 00h-08h) |
  | VBE20 | VESA BIOS Extension Core Functions 2.0, Rev. 1.1 ([`standards/vesa/vbe20.pdf`](../../standards/vesa/vbe20.pdf)), for the shared definitions (4.1 status, 4.3 ModeInfoBlock, 4.7-4.11); never a source of a 2.0-only feature |
  | T32/64 | S3 Trio32/Trio64 data book, March 1995 ([`datasheets/`](../../datasheets/)), by section, table, figure or register |
  | chip-rules | [`docs/chip-rules.md`](../chip-rules.md), by rule ID (CLK-1, T64-MEM-6, ...) |
  | bios-rules | [`docs/bios-rules.md`](../bios-rules.md), by rule ID (B00-4, BDA-14, ...) |
  | VGADOC | Finn Thoegersen's VGADOC 4b, [`standards/thoegersen/`](../../standards/thoegersen/) (VESA.TXT, S3.TXT) |
  | DMT | VESA DMT pixel clocks as published industry figures: 640x480 at 60 Hz 25.175 MHz, 800x600 at 60 Hz 40.000 MHz, 1024x768 at 60 Hz 65.000 MHz, 1280x1024 at 60 Hz 108.000 MHz; 640x400 at 70 Hz is the IBM VGA 400-line timing, 25.175 MHz (bios-rules MODE-11) |
  | Haakenson | B. Haakenson, "Examining the VESA VBE 2.0 Specification", DDJ July 1995 (README "VESA standards") |
  | README | this repository's README, for the behaviour of programs and drivers logged on the cards (VGALOG, S3REGS) |
  | AGENTS | the project's hard rules for the ROM (`AGENTS.md`) |

- **IDs.** `VBE-n` the VBE functions and the mode list, `S3M-n` the S3 mode numbers through AH=00h,
  `OEM-n` the S3 OEM function 4F14h. An ID is never reused for another rule.
- **Strength.** *must*: the standard or the data book requires it, or a test of the project fails
  without it; a violation is a FAIL. *should*: the standard recommends it, or it is a decision of this
  specification that a public source supports; a WARN at most. *note*: information, never a FAIL.
  *observed*: taken from black-box behaviour of BIOS images or of programs, not from a standard
  (every S3M and OEM rule that is not about the VBE principle); WARN or INFO at most.
- **Checked by.** An VALIDATE line, S3ROM line or emulator test ([`src/emu/tests.py`](../../src/emu/tests.py)), or "not checked"
  with the test that would check it.
- **Terms.**
  - *Listed mode*: a mode number of the 4F00h mode list (VBE-10). *Available mode*: a listed mode
    whose 4F01h ModeAttributes bit D0 is 1 in the present memory configuration (VBE-12).
  - *Packed modes*: memory model 04h (8 bits per pixel). *Direct colour modes*: memory model 06h
    (15, 16 and 32 bits per pixel). *Planar modes*: memory model 03h (4 planes, 4 bits per pixel).
  - *Bpp*: bytes per pixel, 1 (8 bpp), 2 (15 and 16 bpp), 4 (32 bpp).
  - *M*: the installed video memory in bytes, TotalMemory x 65536 (1, 2 or 4 MB, sized at POST from
    CR36 bits 7-5, T64-MEM-5). *Plane memory*: M / 4 in the planar modes (bytes per plane), M in the
    others.
  - *Current mode*: the mode of the last successful mode set (AH=00h or 4F02h).
- **General rule.** A register not named in a rule's outputs is returned as the caller gave it, the
  upper halves of the 32-bit registers included (AGENTS "Preserve the registers callers rely on";
  emu t_windows checks it with garbage in the upper halves). The direction flag is kept.
- Values are hexadecimal with an h suffix, offsets of the info blocks in hex.

## General VBE rules (all functions)

| ID | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- |
| VBE-1 | Every VBE call is INT 10h with AH = 4Fh and the function in AL. The status is returned in AX: AL = 4Fh means the function is supported, AH = 00h success, AH = 01h failure. For an implemented function, AX = 004Fh means success and AX = 014Fh failure. An unimplemented function follows VBE-3 and returns AL other than 4Fh. | VBE12 6.1; VBE20 4.1 (02h, 03h added by 2.0) | must (004Fh/014Fh), should (no 024Fh/034Fh) | VALIDATE 'VBE invalid subfunctions refused' (each refusal must not be 004Fh); not checked for 024Fh/034Fh: a test calling each failure case and comparing AX with 014Fh would |
| VBE-2 | A failed call (AX = 014Fh) changes nothing: no register other than AX, no video memory, no BIOS data, no VGA or S3 register | VBE12 6.4 ("If the mode cannot be set, the BIOS should leave the video environment unchanged"); VBE20 4.10 note ("fail the Function call and make no changes"); Project failure atomicity/preserve-state policy (AGENTS Project choices) | must | emu t_errors (refused 4F02h modes: video state unchanged; 4F14h refusals); VALIDATE '4F01/4F02 reject invalid mode 17Fh' (fail 4: current mode unchanged) |
| VBE-3 | Any VBE function outside the implemented milestone set 00h, 01h, 02h, 05h returns AL other than 4Fh and leaves video state unchanged; AX = 0100h is this project's permitted refusal result. This includes 03h, 04h, 06h-FFh. | VBE12 6.1 ("AL != 4Fh: function is not supported"), 6 ("Subfunction numbers ... reserved for future use"); milestone 1-4 scope | must | VALIDATE 'VBE undefined functions 4F0B-4F1F' (fail 1 a 004Fh, 2 the mode changed); VALIDATE '4F14 S3 OEM functions' (INFO when AL is not 4Fh) |
| VBE-4 | Project-chosen contract: the VBE functions do not enable interrupts when the caller called with IF = 0, and return with the caller's IF. Not claimed as a public VBE requirement; needed so INT 10h under a Windows VDM / BIOS emulator with IF clear still returns | project rule (AGENTS.md waits must not depend on IRQ 0 alone; CONV-5); emu t_windows | must (project) | emu t_windows (every call returns with IF = 0 and no timer tick) |
| VBE-5 | For the supported VBE and far-window calls, the ROM's chosen policy preserves touched index registers and restores the S3 lock state it found, subject only to explicitly documented public interface outputs. Attribute-controller behaviour is specified separately (B00-9, B10-4). Mode-set outputs of 4F02h remain those of part B / VBE-44 | AGENTS ("leaves the index registers it touches as it found them"); CONV-8/-9; project design choice | must (3C4h), must (project: locks, as CONV-8), should (3D4h) | S3ROM 'VBE 4F05 regs, SR index, CR6A, planar, LFB' (fail bit 2, 3C4h after 4F05); emu 764_patches (SR index after 4F05 BH = 0 and 1); 3D4h not checked |
| VBE-6 | A function that is valid only in a VESA mode (4F05h, 4F06h, 4F07h) and is called in a standard mode 00h-13h returns 014Fh and changes nothing (see open question 7) | VBE12 6.7 (window parameters come from 4F01h, which covers listed modes only); decision of this specification | should | not checked: a test calling 4F05h-4F07h in modes 03h and 13h and comparing the registers |

## The mode list and the modes (4F00h list, 4F01h, 4F02h)

The two modes of milestones 1-4: 101h, settable, and 100h, queryable only (decision Q100), both
VBE 1.2 packed modes (VBE12 4).

| Mode | Resolution | Memory model | Bits per pixel | Planes | BytesPerScanLine (default) | Picture bytes | Pixel clock | Colour mode (CR67 bits 7-4, T32/64 table 8-1) | Fits |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 100h | 640x400 | 04h packed | 8 | 1 | 640 | 256000 | 25.175 MHz (70 Hz) | 0 (0000b), limit 80 MHz | 1 MB |
| 101h | 640x480 | 04h packed | 8 | 1 | 640 | 307200 | 25.175 MHz | 0, 80 MHz | 1 MB |

| ID | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- |
| VBE-10 | Milestones 1-4 mode list (4F00h VideoModePtr): 101h, then FFFFh. 4F01h for CX=0100h (100h) still succeeds with public 640x400x8 geometry and window fields, but ModeAttributes bit D0 is clear (not supported / not settable in this configuration). 4F02h BX=0100h returns the unsupported-mode failure status and changes nothing. Later milestones may widen the list | VBE12 6.2-6.4; `decisions-milestones-1-4.md` Q100; milestone contract | should (list content), must (FFFFh end; truthful D0) | not checked: 4F00 list; 4F01 100h D0=0; 4F01 101h D0=1; 4F02 100h refused |
| VBE-11 | A mode fits when its picture fits the memory: BytesPerScanLine x YResolution <= the installed memory (VBE terms: one complete image); 100h (256000 bytes) and 101h (307200 bytes) fit 1, 2 and 4 MB. For 100h the explicit Q100 policy overrides the fit: D0 = 0 | VBE12 6.3 (D0 "Mode supported in hardware ... in the present video configuration"); decisions Q100 | must | emu t_errors (bytes per line x lines, x 4 planes in the 16-colour modes, not above the memory, else marked unsupported); S3ROM 'VBE  Mode 0107 (over 1 MB) ... SKIP' on 1 MB |
| VBE-12 | 4F01h and 4F02h treat a listed mode that does not fit as not supported: 4F01h answers 004Fh with D0 = 0 and every other field valid; 4F02h answers 014Fh and changes nothing (VBE-2) | VBE12 6.3, 6.4 | must | emu t_errors ('4F02 BX=... accepted', '(refused) changed the video state') |

### INT 10h AX=4F00h: return Super VGA information

Input ES:DI = a buffer of 256 bytes. The VbeInfoBlock of VBE 1.2: 00h VESASignature (4 bytes), 04h
VESAVersion (word), 06h OEMStringPtr (far pointer), 0Ah Capabilities (4 bytes), 0Eh VideoModePtr (far
pointer), 12h TotalMemory (word), 14h Reserved (236 bytes).

| ID | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- |
| VBE-20 | Output AX = 004Fh; every register other than AX is returned as given (ES and DI included) | VBE12 6.2 ("All other registers are preserved") | must | VALIDATE '4F00 VESA sig' (fail 1 status) |
| VBE-21 | Exactly 256 bytes are written at ES:DI, whatever the caller put in the signature field: a 'VBE2' signature does not make a 1.2 BIOS write 512 bytes. Bytes 14h-FFh (Reserved) are written as 00h | VBE12 6.2 ("The information block size is 256 bytes"); VBE12 6.3 notes (unused fields zero, from 1.1); Haakenson (the 512-byte block and 'VBE2' are 2.0) | must (256), should (zeros) | VALIDATE '4F00 VESA sig' (warn 1 wrote past 256 bytes); VALIDATE '4F00 VBE2 sig, 512 byte block' (fail 1 past 512) |
| VBE-22 | VESASignature = 'VESA' (56h 45h 53h 41h); VESAVersion = 0102h | VBE12 6.2; project design choice ([`docs/clean-room.md`](../clean-room.md) "The parts of the clean ROM", item 3) | must | VALIDATE '4F00 VESA sig' (fail 1: signature, version below 1.2) |
| VBE-23 | OEMStringPtr: a far pointer into the ROM (segment C000h) to an ASCII string ending in 00h, of this BIOS's own wording (open question 3, answered: contain "Trio64" and the vendor name); it is never a string of another BIOS | VBE12 6.2 ("There are no restrictions on the format of the string"); VBE20 function 00h ("may be used to identify the graphics controller chip or OEM product family for hardware specific display drivers"); [`docs/clean-room.md`](../clean-room.md) item 2 ("our own OEM strings") | must (pointer, NUL), should (wording) | VALIDATE 'OEM string:' (INFO, prints it) |
| VBE-24 | Capabilities = 00000000h: bit D0 = 0, the DAC has a fixed width of 6 bits per primary (hardware); D1-D31 reserved = 0 | VBE12 6.2; T32/64 section 8 ("three 256 6-bit word color look-up table (LUT) RAMs"), 14.7 (3C9h: "The least significant 6 bits of each byte") | must | VALIDATE '4F00 capabilities vs 4F08' (fail 1 bit 0 against 4F08h, 2 bit 1 set) |
| VBE-25 | VideoModePtr: a far pointer to the list of VBE-10 as words, ending in FFFFh, kept in the ROM (not built inside the caller's 256-byte block, which a VBE 1.x program may copy or reuse) | VBE12 6.2 (ROM or RAM allowed); VBE20 4.2 note on the Reserved field (2.0 allows the list there) | must (list, FFFFh), should (in ROM) | VALIDATE '4F00 VESA sig' (warn 2 mode list inside the caller's buffer) |
| VBE-26 | TotalMemory = M / 65536: 16 (0010h) with 1 MB, 32 (0020h) with 2 MB, 64 (0040h) with 4 MB, from the memory size found at POST (CR36 bits 7-5) | VBE12 6.2 ("number of 64kb blocks of memory currently installed"); T64-MEM-5 | must | VALIDATE '4F00 VESA sig' (prints the KB); VALIDATE '4F14 S3 OEM functions' compares SI with it; emu tests run with 1, 2 and 4 MB (`vram` tag) |
| VBE-27 | 4F00h works in any current mode and changes no video state | VBE12 6.2 | must | not checked separately: compare the VGA state before and after 4F00h (emu t_errors' vga_state) |

### INT 10h AX=4F01h: return Super VGA mode information

Input CX = mode number, ES:DI = a buffer of 256 bytes. The ModeInfoBlock of VBE 1.2 (offsets from
VBE20 4.3, the same for 1.2; VGADOC VESA.TXT):

| Offset | Field | Value in 100h and 101h | Source |
| --- | --- | --- | --- |
| 00h | ModeAttributes (word) | VBE-31 | VBE12 6.3 |
| 02h | WinAAttributes | 07h (supported, readable, writeable) | VBE12 6.3; VBE12 5.2.1 (single window) |
| 03h | WinBAttributes | 00h (no window B) | VBE12 6.3 |
| 04h | WinGranularity (word, KB) | 64 | VBE12 5.1.2; T32/64 CR6A ("64K pages") |
| 06h | WinSize (word, KB) | 64 | T32/64 CR31 bit 3 ("fixed 64K map at A0000H") |
| 08h | WinASegment | A000h | T32/64 CR31 bit 3 |
| 0Ah | WinBSegment | 0000h (window B not supported; unused fields are zero) | VBE12 6.3 notes |
| 0Ch | WinFuncPtr (far pointer) | the window function in the ROM, never 0 (VBE-50; Project interface choice: VBE 1.2 permits a null pointer) | VBE12 6.3, 6.7 |
| 10h | BytesPerScanLine | 640 (XResolution x 1) | VBE12 6.3 |
| 12h | XResolution | the table | VBE12 4 |
| 14h | YResolution | the table | VBE12 4 |
| 16h | XCharSize | 8 | VBE-33 |
| 17h | YCharSize | VBE-33 | VBE12 6.3 |
| 18h | NumberOfPlanes | 1 | VBE12 6.3 |
| 19h | BitsPerPixel | 8 | VBE12 6.3 |
| 1Ah | NumberOfBanks | 1 | VBE12 6.3 ("For modes that don't have scanline banks ... set to 1") |
| 1Bh | MemoryModel | 04h | VBE12 6.3 |
| 1Ch | BankSize | 0 | VBE12 6.3 |
| 1Dh | NumberOfImagePages | VBE-34 | VBE12 6.3 |
| 1Eh | Reserved | 01h | VBE12 6.3 ("will always be set to one in this version") |
| 1Fh-26h | Red, Green, Blue, Rsvd MaskSize and FieldPosition | VBE-35 | VBE12 6.3; T32/64 figures 8-3 to 8-5 |
| 27h | DirectColorModeInfo | 00h (VBE-36) | VBE12 6.3 |
| 28h-FFh | Reserved | 00h | VBE12 6.3 notes ("zero out all unused fields ... exactly 256 bytes") |

| ID | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- |
| VBE-30 | For CX = 0100h or 0101h, also accepting bit 15 as a project extension, return AX = 004Fh and exactly 256 bytes of the corresponding public ModeInfoBlock; preserve other registers. The 100h query is an explicit project extension to the listed-mode input contract. Other query numbers or reserved bits 9-14 fail with 014Fh and leave the caller's buffer unchanged. | VBE12 6.3; decisions Q100; project query extension | must | VALIDATE '4F01 writes 256 bytes only'; VALIDATE '4F01/4F02 reject invalid mode 17Fh' (fail 1); emu t_errors |
| VBE-31 | For 100h, D0 = 0 regardless of fitted memory. For 101h, D0 = 1 only when it is supported and one full image fits. D1 = 1, D3 = 1, D4 = 1, D5-15 = 0. D2 = 0 unless all standard output functions are implemented for that mode. Thus without banked output 100h reports 001Ah and 101h 001Bh when supported. | VBE12 6.3 (D1 "must be set to a 1"; D2 "If bit D2 is 1 then the BIOS must support all of the standard output functions"; D5-D15 reserved); decisions Q100 | must | VALIDATE 'VESA nnnn' lines (INFO when D0 = 0; fail 1, 4); emu t_errors (D0 against the memory) |
| VBE-32 | Window fields as in the table above: one window A of 64 KB at A000h, readable and writeable, placed on 64 KB boundaries; no window B (WinBAttributes 00h, WinBSegment 0000h) | VBE12 5.1.1, 5.2.1, 6.3; T32/64 CR6A, CR31 bit 3 | must | VALIDATE 'VESA nnnn' lines (fail 2: window A not 64 KB granularity/size at A000h, readable and writable) |
| VBE-33 | XCharSize = 8; YCharSize = 16 in both queryable modes 100h and 101h (the tallest BIOS font that divides YResolution 400 or 480). The same cell is what AH=0Fh's columns (0040:004Ah = XResolution / 8), the rows (0040:0084h = YResolution / YCharSize - 1) and INT 43h use after the mode set (VBE-44) | VBE12 6.3 ("size of the character cell in pixels"); bios-rules B00-16, BDA-12, BDA-13; Project interface choice | should (project interface choice) | not checked: a test comparing 4F01h's cell with 0040:0084h/0085h after 4F02h |
| VBE-34 | NumberOfImagePages = (installed memory / (BytesPerScanLine x YResolution)) rounded down, minus 1, at most 255. Values: 1 MB: 100h 3, 101h 2. 2 MB: 100h 7, 101h 5. 4 MB: 100h 15, 101h 12 | VBE12 6.3 ("number of additional complete display images that will fit into the VGA's memory"); VBE20 4.3 ("total number minus one") | must | VALIDATE 'VESA nnnn' lines (fail 4: (pages + 1) x pitch x lines above the memory) |
| VBE-35 | Direct colour fields (offsets 1Fh-26h) are 0 in 100h and 101h (memory model 04h, packed) | VBE12 6.3 (MaskSize, FieldPosition; "set to 0 in modes using a MemoryModel that does not have pixels with component fields") | must | VALIDATE 'VESA nnnn' lines |
| VBE-36 | DirectColorModeInfo = 00h in every mode: D0 = 0, the direct colour modes bypass the LUT (fixed colour ramp); D1 = 0, the reserved bits are reserved (figure 8-3 shows bit 15 of the 15-bit pixel as 0) | VBE12 6.3; T32/64 8.1.3, 8.1.5 ("LUT Bypass"), figure 8-3 | should | not checked: a test reading offset 27h of every mode |
| VBE-37 | The far pointer at 0Ch is the same in both queryable modes 100h and 101h or differs per mode; a program takes it again after each mode set. It is a valid ROM address in both queryable modes 100h and 101h, whether or not the mode fits | VBE12 6.7 notes ("this function may be different among video modes ... obtained after each set mode"); Project interface choice (VBE 1.2 permits a null pointer) | must (valid, project interface choice), note (per mode) | VALIDATE '4F05 bank set/get + WinFuncPtr' (fail 2 no WinFuncPtr) |

### INT 10h AX=4F02h: set Super VGA video mode

| ID | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- |
| VBE-40 | Input BX only: bits 8-0 the mode, bits 14-9 reserved (0), bit 15 = 1 keeps video memory. CX, DX and the other registers are no input and come back as given; output AX = 004Fh or 014Fh | VBE12 4, 6.4 | must | VALIDATE 'VESA nnnn' (fail 8 4F02 failed) |
| VBE-41 | BX = 0101h (with or without bit 15): the mode is set (timing and registers: part B) and AX = 004Fh. BX = 0100h, any other number from 100h up, or any BX with bits 14-9 not 0 (for example 4101h, 017Fh, 01FFh, 0200h): AX = 014Fh and nothing changes (VBE-2) | VBE12 6.4; VBE12 4 (D9-D14 reserved); decisions Q100 (milestone policy) | must | VALIDATE '4F01/4F02 reject invalid mode 17Fh' (fail 2, 4); emu t_errors (refused modes: AX and the video state) |
| VBE-43 | The clear (BX bit 15 = 0): project choice: all of video memory, M bytes, is written with 00h, not only the first image, so off-screen pages are clean too (the standard clear flag alone does not specify every offscreen byte). Bit 15 = 1: video memory is not written at all. In both cases 0040:0087h bit 7 is set to bit 15 (as AH=00h does with AL bit 7) | VBE12 6.4 ("0 = Clear video memory"); VBE12 6.5 notes (D7 of 0040:0087h "set if the mode was set without clearing memory"); bios-rules B00-4, BDA-14; project choice (all M bytes) | must (cleared/kept), should (all M bytes) | VALIDATE '4F02 clear / D15 keep memory' (marks in bank 0 and the last bank: fail 1 cleared despite D15, 2 not cleared without it); emu rom_patches/764_patches (bank 0 zeroed after 4F02h 101h) |
| VBE-44 | After a successful 4F02h of 101h, the state is (besides the mode's timing of part B): window A at bank 0 (CR6A bits 5-0 = 0 with CR35 bits 3-0 = 0 and CR51 bits 3-2 = 0, so that bank 0 really maps the first 64 KB, VBE-53), CR31 bit 0 = 1 (CPU base address enabled) and CR31 bit 3 = 1 (enhanced mode memory mapping, part B MODE-127); display start 0 (CR0C = CR0D = 0, CR69 bits 3-0 = 0, CR31 bits 5-4 = 0, CR51 bits 1-0 = 0); the default pitch: 640 bytes per line, CR13 = 50h, CR51 bits 5-4 = 0, CR43 bit 2 = 0; DAC width 6 bits (fixed in hardware, VBE-24); the DAC loaded as AH=00h loads it for mode 13h, with the same palette loading and grey summing switches (bios-rules B00-10 to B00-12, B12.31). Attribute-controller accesses follow B00-9; no final flip-flop state is promised. | T32/64 CR6A, CR35, CR51, CR31 bits 0, 3 and 5-4, CR69, CR13, CR43 (offset encoding); part B MODE-125, MODE-127; VBE12 6.10 ("The DAC palette width is assumed to be reset to standard VGA 6-bits per primary during a ... Set Super VGA Mode"); bios-rules B00-9, B00-10 | must | emu rom_patches / 764_patches (CR6A back to 0 after the mode set); VALIDATE 'VESA nnnn' (fail 800 memory mapping: CR31 bit 0 for modes above 64 KB) |
| VBE-45 | BIOS data after 4F02h of a supported listed mode: 0040:004Ah = XResolution / 8; 0040:0084h = YResolution / YCharSize - 1; 0040:0085h = YCharSize; 0040:004Eh = 0; cursor positions 0040:0050h-005Fh = 0; 0040:0062h = 0; 0040:0063h = 3D4h; INT 43h points to the ROM font of YCharSize; 0040:0087h bit 7 = BX bit 15 (VBE-43). After 4F02h of 101h, 0040:0049h = 40h and AH=0Fh returns AL = 40h (bit 7 set when 0040:0087h bit 7 is set). AH=00h with AL = 40h sets that same banked 101h mode again; AL bit 7 keeps memory. 40h is this ROM's number, not a vendor mode id | VBE12 3 (0Fh/00h recommendation); bios-rules B00-16, B00-17, B00-19, B0F-1, BDA-12, BDA-13; `decisions-milestones-1-4.md` Q0F | should (VBE12 recommends), must for 40h, 0087h bit 7 | not checked: after 4F02h 101h, AH=0Fh returns 40h and AH=00h AL=40h sets 101h again |
| VBE-47 | 4F02h sets the mode whatever mode was current before (a standard mode, another VESA mode, the same mode); the result does not depend on the previous mode | bios-rules B00-22 | must | VALIDATE pass 2 ('Mode nnh' after VESA modes); VALIDATE 'VESA nnnn' lines run in list order |

### INT 10h AX=4F05h: CPU video memory window control, and the window function

| ID | Rule | Source | Strength | Checked by |
| --- | --- | --- | --- | --- |
| VBE-50 | Input BH = 00h set, 01h get; BL = window number; DX = window position in granularity units (64 KB) for the set. Only window A exists: BL = 00h. BL other than 00h, or BH other than 00h/01h: AX = 014Fh, nothing changed | VBE12 6.7; VBE-32 (no window B) | must (BH), should (BL = 01h refused) | VALIDATE 'VBE invalid subfunctions refused' (fail 1: 4F05h BH = 02h); emu 764_patches (BH = 2 refused); BL = 01h not checked: a test calling 4F05h BX = 0001h and comparing CR6A |
| VBE-51 | Set (BH = 00h), packed and direct modes: DX = the 64 KB page of video memory that appears at A000:0000h; valid DX = 0 to TotalMemory - 1; CR6A bits 5-0 = DX, CR6A bits 7-6 kept (reserved). Output AX = 004Fh, every other register as given (the INT 10h form) | VBE12 5.1.1, 6.7; T32/64 CR6A ("upper 6 bits (19-14) of the CPU base address ... up to 4 MBytes of display memory via 64K pages"; "Bit 0 of CR31 must be set to 1") | must | VALIDATE '4F05 bank set/get + WinFuncPtr' (fail 1 get bank); S3ROM 'VBE  4F05 set bank 3 / get (004F 0003)'; S3ROM 'VBE  4F05 regs, SR index, CR6A, planar, LFB' (CR6A, registers kept); emu 764_patches |
| VBE-53 | After 4F02h 101h, CR6A bits 5-0, CR35 bits 3-0 and CR51 bits 3-2 are zero. A successful 4F05h set establishes the requested effective 64 KB bank; for bank 0 it must clear the old fields as well as CR6A. The caller may subsequently change CR35 directly. The BIOS does not promise those fields remain zero after client writes. | T32/64 CR31/35/51/6A | must | not checked: a test that sets CR35 to 05h by hand before 4F02h and checks that bank 0 after 4F02h is CR35 = 0 |
| VBE-54 | DX above the valid range (VBE-51): AX = 014Fh, CR6A unchanged (see open question 9 for the far call) | VBE12 6.7 (window position in video memory); VBE-2 | should | not checked: a test of 4F05h DX = TotalMemory with 1, 2 and 4 MB |
| VBE-55 | Get returns the current effective 64 KB page: use CR6A bits 5-0 when nonzero; otherwise use CR35 bits 3-0 with CR51 bits 3-2 as page bits 5-4. Return the page in DX, AX = 004Fh and preserve other registers. | VBE12 6.7; T32/64 CR31/35/51/6A | must | VALIDATE '4F05 bank set/get + WinFuncPtr' (fail 1, 8: get after the far call; the get starts with DX = FFFFh) |
| VBE-56 | The window function (WinFuncPtr, VBE-37) is called with a far CALL and returns with a far RET (RETF), with BH, BL, DX as for 4F05h (AH, AL need not be loaded). It does what 4F05h BH = 00h/01h does. Registers: AX and DX may be changed (VBE 1.2 callers expect them destroyed; returning the status in AX as 4F05h does is allowed), DX holds the position after a get; BX, CX, SI, DI, BP, DS, ES and the upper halves of the 32-bit registers are kept; the 3C4h index and the S3 locks as found (VBE-5). It runs with any DS and ES and does not change IF | VBE 1.2 section 6.7; project preservation policy CONV-4/8/9 and VBE-4/5 | must | VALIDATE '4F05 bank set/get + WinFuncPtr' (fail 4 far call does not switch, 8 get after the far call); emu 764_patches (window function in mode 69h) |
| VBE-57 | 4F05h and the window function work in every listed mode that fits; called in a standard mode they refuse (VBE-6). The window function, called in a standard mode, changes nothing | VBE12 6.3 (window fields only for listed modes); VBE-6 | should | not checked (as VBE-6) |

## Open questions

3. **[Answered - survey of public sources, 14 November 2026]** (#200 E2) OEM string wording (VBE-23): the project's own text. Yes, programs match the OEM string to pick a chip-specific path, and the standard invites it: VBE 2.0, function 00h, OemStringPtr - "This string may be used to identify the graphics controller chip or OEM product family for hardware specific display drivers. There are no restrictions on the format of the string" ([`standards/vesa/vbe20.pdf`](../../standards/vesa/vbe20.pdf), function 00h field description). Two public clients found: the Allegro game library 4.2.2 (`src/dos/vesa.c`, public mirror [github.com/msikma/allegro-4.2.2-xc](https://github.com/msikma/allegro-4.2.2-xc)) runs `if (strstr(oem_string, "Trio64"))` to set VGA mode 13h first, working around a "bug in S3 Trio64 drivers (can't set SVGA without VGA first)"; and SciTech SNAP / Display Doctor (`svgaoem.c` in the public [github.com/kendallb/scitech-snap-graphics](https://github.com/kendallb/scitech-snap-graphics) tree) reads the 4F00h OEM string and matches it against a manufacturer table that includes "S3 Incorporated". HWiNFO for DOS 6.2.6 ([hwinfo.com](https://www.hwinfo.com), surveyed 14 November 2026) reads the 4F00h block and reports the OEM string as "VESA Manufacturer:" (plus the VBE2 vendor/product/revision strings), but detects the chipset by direct register reads ("Checking: S3" reads the S3 chip-ID registers) and the card by ROM strings and PCI IDs, not by matching the OEM string. So the string should contain the word "Trio64" and the vendor name "S3"; the exact wording stays the project's choice (VBE-23 "should").
5. **[Project choice - this specification refuses]** 4F02h with BH = 0 and BL bit 7 set (0083h, 00E9h): AH=00h semantics (mode BL & 7Fh without the
   clear) or a refusal? Haakenson reports that some 1.2 programs used bit 7 as the no-clear flag.
7. **[Project choice - this specification refuses]** 4F05h-4F07h in the standard modes 00h-13h (VBE-6): VBE 1.2 says 4F06h and 4F07h "are also valid in
   text modes", which may mean VESA text modes only. Refuse (this specification) or support them on
   the VGA registers? With
   support, the text mode units: 4F06h CX in pixels = columns x character width; 4F07h DX in pixel
   lines = rows x character height (the start address counts characters).
9. **[Project choice - this specification leaves CR6A unchanged]** The window function cannot report an error (VBE 1.2 far call): with DX out of range, does it leave
   CR6A as it is, or take DX modulo the memory? This specification leaves CR6A unchanged.

## Sources disagree

- **RsvdFieldPosition.** The retyped VBE 1.2 ModeInfoBlock listing has no RsvdFieldPosition, but its
  text describes the field; VGADOC VESA.TXT and VBE20 put it at offset 26h, and only with it do the
  fields and the 216 reserved bytes add up to 256. The table above follows VBE20 and VGADOC.
- **Subfunction range.** VBE12 6 says VS900602 defines subfunctions 00h-07h and "08h through 0FFh are
  reserved", while 6.10 of the same document defines 08h. 08h is a 1.2 function (4F08h, a later milestone).
- **Error codes.** VBE12 6.1 defines AH = 00h and 01h; VBE20 4.1 adds 02h (not supported in the current
  hardware configuration, for example 4F06h too large) and 03h (invalid in the current video mode,
  for example 4F08h in a direct colour mode, 4F05h in a linear mode). This 1.2 BIOS uses 01h for all
  (VBE-1).
- **CR35 units.** T32/64 CR31/35/6A define 64 KB pages for this mapping. The milestone 4 program's
  observed direct CR35 bank writes require CR6A = 0 and the old-field mapping to be active after mode
  set. This is an external compatibility requirement; it prescribes no BIOS or caller routine.
- **The no-clear bit.** VBE12 4 and 6.4 use bit 15; Haakenson reports 1.2 programs that used bit 7.
  VBE-40 follows the standard; bit 7 with BH = 0 is open question 5.
