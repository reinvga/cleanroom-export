; VALIDATE.COM - the clean compatibility and conformance tests for Trio64-family video BIOSes
; (the clean half of the old S3TEST and S3COMPAT, merged into one tool): 386+
;
; EVERY expectation in this tool comes from a public source or is pure observation: the IBM VGA
; standard (VGATEST's published tables, vgaref.inc), the VESA VBE 2.0 specification, VESA DMT, the
; chip data books (docs-s3/chip-rules.md), the PCI specification, or zero-error/observation checks.
; No expected value, tolerance, table or observation comes from a vendor BIOS image. The tolerances
; are project test choices, since no standard gives one: a measured refresh within 1.5 Hz of the IBM
; or DMT rate, a measured refresh within 2 % (at least 1 Hz) of the rate the CRTC and clock registers
; predict, a factor 2 either way a WARN (a doubled or halved scan), and the DAC tolerance per component
; that each DAC check states. This tool IS
; allowed for the clean-room implementation team (docs/cleanroom/allowlist.md); the dirty ROM-of-ours
; tests are in S3ROM.COM, which is NOT allowed there. It runs on any ROM - a stock BIOS, a clean ROM
; or ours - and on every chip of the family.
;
; What runs (one run, two phases):
;   Phase 1 (from S3TEST): the 8-bit checksum of C000:0000-7FFF, the chip ID (INFO; the S3 part number and the CR2F
;     variant line are driver-derived and stay with S3ROM), MCLK vs the datasheet PLL rules and the
;     memory type (INFO; an MCLK above the data book maximum is WARN, not FAIL - stock BIOSes and
;     cards run higher, see t_post; on a chip chipfind does not classify the MCLK line is INFO and
;     the phase-2 MCLK test a SKIP, no chip limit is judged), the VGA mode-set clear, font load, mode 13h/text/planar
;     scrolls, AH=09h, and the INFO timing lines.
;   Phase 2 (from S3COMPAT): the IBM reference comparisons of every VGA mode (62 registers + AH=1Bh
;     blocks per mode, the DAC), the BIOS function tests, every listed VESA mode banked and linear,
;     the VBE 2.0 functions, the datasheet register/clock/memory-mapping rules, the #200 bench
;     observation section, and pass 2 (VGA modes right after a VESA mode: the one prevesa asks for
;     when 4F01h offers it, else the same mode banked, else 0101h; the line names the mode it set,
;     and a 4F02h refusal of a mode 4F01h offered is named on the line and fails with bit 80h, also
;     when it comes on the second mode set of a DAC check; a banked choice needs ModeAttributes
;     D6 clear, windowed access available).
;
; Usage
;   VALIDATE [/Q] [/V] [/S] [/B] [/N s] [/U] [/O reg] > VALIDATE.LOG
;   /H (or /?) prints the parameters and the monitor note.
;   /S  silent: no start notice and monitor warning on stderr, no key press (for batch runs).
;   /Q  skip the 2 MB VRAM test.  /B  CR31 bit 2 for the whole run.  /N s  retention check (1-60 s).
;   /U  SR18 bit 6 stress.  /V  debug log in VALIDATE.DBG.
;   /O  a register override after every VESA mode set (4F02h with a mode number of 100h or more that
;       returns 004Fh) and every S3 extended mode set (AH=00h, AL bits 6-0 above 13h), never in the
;       standard modes 00h-13h: /O CR31+04 sets CR31 bit 2, /O SR15-80 clears SR15 bit 7, /O CR54=18
;       writes CR54 (SRxx, CRxx, GRxx or ARxx, hex; ARxx only with =). Up to 8, repeat /O; one log line
;       names them. A bench switch (#412), not a test: the tests see the overridden registers. It hooks
;       INT 10h for the run (ovi10).
;       /V also runs the DDC wiring probe (ddcprobe: D:DDC records, Trio32/Trio64/Trio64V+ only).
;   When stdout is a file, every test line is written and committed (INT 21h AH=40h then AH=68h)
;   before the next test starts, so after a freeze the last line in the log names the hung test.
;   Exit code 0 = no FAIL, 1 = at least one FAIL.
;   Every test or step left out prints a line with its name, "SKIP:" and the reason, not counted as
;   a result; the summary line counts them ("Skipped: N").
;   Monitor: the test sets line frequencies up to 91 kHz (1280x1024 at 85 Hz in the 4F14 refresh
;   test) and 75 kHz (1600x1200 at 60 Hz), and the DPMS test stops the syncs for a moment. LCDs
;   refuse what they cannot show; an old fixed-frequency or low-end CRT can be damaged by a line
;   frequency above its range. The start notice on stderr says so and waits for a key (Esc
;   cancels); /S skips both.
;
; Result lines:  <category column> <test name> ... <details>  PASS | FAIL xxxx | WARN xx | INFO
;   Categories: ROM (the image), MDA CGA EGA VGA (the IBM BIOS standards), VBE (VESA), S3 (chip).
;
bits 16
org 0x100
%include "version.inc"
%include "vdebug.mac"
%macro PS 1+
        call ps
        db %1,0
%endmacro
; Test categories, printed in front of every result line and counted for the summary by category:
; the standard the expected values come from (IBM MDA/CGA/EGA/VGA BIOS, VESA VBE) or the S3 chip.
; ROM is category 0 (the image itself); NCAT and catnames are in toolbox.inc.
C_MDA   equ 1
C_CGA   equ 2
C_EGA   equ 3
C_VGA   equ 4
C_VBE   equ 5
C_S3    equ 6
BDAMARK equ 0x5A                        ; vmset/vga_one: the value put in 0040:0065h/0066h (B0B-8)
%macro TB 2+                            ; category, title
        mov byte [tcat],%1
        call tbegin
        db %2,0
%endmacro
%macro SKIPL 3                          ; category, line text, reason: a test or step this card does not get
        mov byte [tcat],%1
        call tskip
        db %2,0
        db %3,0
%endmacro
%macro TBK 1+                           ; title; the category is already in [tcat]
        call tbegin
        db %1,0
%endmacro
%macro FAILB 1
        or word [fails],%1
%endmacro
%macro WARNB 1
        or word [warns],%1
%endmacro
%macro RC 1
        mov ax,(%1<<8)|3
        call readreg
%endmacro
%macro RS 1
        mov ax,(%1<<8)|2
        call readreg
%endmacro


start:  cld
        call tickrd
        mov [runt0],eax
        mov word [bp_],obuf
        mov word [lst],obuf
        mov word [vls],obuf
        mov si,0x81                     ; options
.op:    lodsb
        cmp al,13
        je .opd
        cmp al,'/'
        jne .op
        lodsb
        cmp al,'?'
        je .hlp
        and al,0xDF
        cmp al,'H'
        je .hlp
        cmp al,'S'
        jne .o2
        mov byte [silent],1
.o2:    cmp al,'Q'
        jne .o3
        mov byte [quick],1
.o3:    cmp al,'V'
        jne .o4
        mov byte [vreq],1
        jmp .op
.o4:    cmp al,'B'
        jne .o5
        mov byte [busbit],1
        jmp .op
.o5:    cmp al,'U'
        jne .o5o
        mov byte [lutsw],1
        jmp .op
.o5o:   cmp al,'O'                      ; /O CR31+04: a register override after every VESA
        jne .o6                         ; and S3 mode set (ovparse, ovi10)
        call ovparse
        jc .nbad
        jmp .op
.o6:    cmp al,'N'
        jne .op
        mov byte [retsw],1
.ns:    lodsb                           ; the number, after any spaces
        cmp al,' '
        je .ns
        dec si
        xor bx,bx
        xor cx,cx
.nd:    lodsb
        cmp al,'0'
        jb .ne
        cmp al,'9'
        ja .ne
        imul bx,bx,10
        sub al,'0'
        movzx ax,al
        add bx,ax
        inc cx
        cmp cx,2
        ja .nbad
        jmp .nd
.ne:    dec si
        or cl,cl
        jz .nbad
        or bx,bx
        jz .nbad
        cmp bx,60
        ja .nbad
        mov [retsec],bx
        jmp .op
.nbad:  mov dx,s_badarg
        mov ah,9
        int 0x21
        mov ax,0x4C01
        int 0x21
.hlp:   mov dx,s_help                   ; /H, /?: the parameters and the monitor note
        mov ah,9
        int 0x21
        mov ax,0x4C00
        int 0x21
.opd:   mov ax,0x4400                   ; stdout a file? then write + commit after every test step
        mov bx,1
        int 0x21
        jc .nf
        test dl,0x80
        jnz .nf
        mov byte [tofile],1
.nf:    mov ax,cs                        ; screen save segment cs+2000h; with /V also the 64 KB
        add ax,0x2000                   ; debug buffer at cs+3000h (cs+4000h when there is room)
        mov [scrseg],ax
        add ax,0x1000
        cmp ax,[2]
        jbe .mok
        mov dx,s_nomem
        mov ah,9
        int 0x21
        mov ax,0x4C02
        int 0x21
.mok:   cmp byte [silent],1             ; /S: no notice, no key
        je .go
        mov dx,s_start                  ; notice and monitor warning on stderr (not redirected by >)
        mov cx,s_start_len
        mov bx,2
        mov ah,0x40
        int 0x21
        xor ah,ah                       ; wait for a key, Esc cancels
        int 0x16
        cmp al,27
        jne .go
        mov ax,0x4C00
        int 0x21
.go:    call ovhook                     ; /O: the INT 10h hook, under /V's (vinit hooks after it)
        cmp byte [vreq],1               ; /V: debug log in VALIDATE.DBG
        jne .gs
        mov ax,cs
        add ax,0x4000
        cmp ax,[2]
        ja .gm
        sub ax,0x1000
        mov dx,s_vname
        call vinit
        jmp .gs
.gm:    mov dx,s_vnomem
        mov ah,9
        int 0x21
.gs:    call save_screen
        call chipfind                   ; the chip and its datasheet limits (src/tools/common/chip.inc)
        call ddcprobe                   ; /V only: the DDC wiring probe (D:DDC records, no output)
        PS 'VALIDATE ',VERSION,' - VGA/SVGA/VESA conformance test for Trio64-family video BIOSes',13,10
        PS 'Chip: '
        call chipname
        call psd
        PS 13,10
        PS 'Category column: ROM (image), MDA CGA EGA VGA (IBM BIOS standards), VBE (VESA), S3 (chip).',13,10
        PS 'Values in detail lines: REG=actual(expected), masked to the bits under test.',13,10
        PS 'This tool holds only public-source checks; the ROM-of-ours tests are in S3ROM.COM.',13,10
        call ovprint                    ; /O: the overrides, one line
        ; phase1: the S3TEST-derived clean tests
        call phase1
        call compat_run                 ; the S3COMPAT-derived clean sequence
        cmp byte [vflag],1              ; /V keeps PIT mode 2 for its call timing (vdone restores)
        je .pv
        pushf
        cli
        mov al,0x36                     ; PIT ch0 back to mode 3
        out 0x43,al
        xor al,al
        out 0x40,al
        out 0x40,al
        popf
.pv:    mov ax,0x0003
        int 0x10
        PS 13,10,'Passed: '
        movzx eax,word [npass]
        call pdec
        PS '  Failed: '
        movzx eax,word [nfail]
        call pdec
        PS '  Warnings: '
        movzx eax,word [nwarn]
        call pdec
        PS '  Info: '
        movzx eax,word [ninfo]
        call pdec
        PS '  Skipped: '                ; tests and steps not run on this card (SKIP lines)
        movzx eax,word [nskip]
        call pdec
        PS 13,10
        call catsum
        PS 'Time spent: '         ; run time (own line, so logs compare without it)
        call runtime
        PS ' s',13,10
        mov byte [tofile],1             ; console: buffer is printed now, in text mode
        call restore_screen             ; before the console write, so the summary lands below the old screen
        call flush                      ; writes the buffer, commits the log when stdout is a file
        call vdone
        call ovunhook                   ; /O: after vdone, which puts back the vector it found (ovi10)
        mov ah,0x0D                     ; SMARTDRV: the log and VALIDATE.DBG
        int 0x21
        mov ax,0x4C00
        cmp word [nfail],0
        je .x
        mov al,1
.x:     int 0x21

; ddcprobe - /V only: the DDC wiring probe of a Trio32/Trio64 board (and a Trio64V+, either mode).
; Pure observation for the clean-room question on which General Output Port and General Input Port
; bits a board wires to the VGA connector's DDC lines (pins 12 and 15). The data book gives the ports
; (T32/64 10.3, 10.4: a CR5C write strobes STWR and latches GOP bits 7-0 on GD7-0; with CR55 bit 2 = 1
; an I/O read of 3C8h strobes STRD and reads the GIP buffer) but leaves the bits to the board
; (chip-rules T64-DDC-1). The probe toggles one GOP bit at a time around the value found, reads the
; GIP at once after each write, after about 20 us, 1 ms and 10 ms more, and again after the restore,
; and logs the raw bytes; no verdict, no result line, nothing on stdout. A wired open-collector DDC
; line shows as a GIP bit that follows a GOP bit (driven low reads 0, released reads 1 through the
; pull-up) and holds that value at every read time. A board without the buffer reads the DAC write
; index or the floating GD[7:0] lines, and those still carry the value the CR5C write put on them
; (the data book: GD[7:0] carries the BIOS ROM data, the GOP output and the GIP input, and nothing
; else), so a GIP bit can follow its own GOP bit with no wiring at all. The #411 runs showed that
; echo on every board (5 to 8 bits following at once). The four read times tell the two apart where
; the floating line drifts (leakage on a line with no driver) within the 10 ms; a driven input does
; not drift. A bit that still follows at 10 ms stays open; the continuity check of #410 settles it.
; Records (all hex):
;   D:DDC chip=n cr6f=xx cr55=xx cr5c=xx idx=xx gip=xx   as found: chip class (chip.inc), CR6F,
;                       CR55, CR5C, the DAC write index (3C8h with CR55 bit 2 = 0) and one GIP read
;   D:DDCGOP b=n gop=xx g0=xx gip=xx g1m=xx g10m=xx back=xx   GOP bit n toggled: the value written
;                       to CR5C; the GIP read at once (g0, no other access between the write and the
;                       read), after about 20 us (gip), 1 ms more (g1m) and 10 ms more (g10m); the GIP
;                       read about 20 us after CR5C is written back to the value found (back). The
;                       times are counts of port 61h reads (20, 1000, 10000; about 1 us each on the
;                       ISA side), not measured
;   D:DDC end cr55=xx cr5c=xx idx=xx     read back after the restore (must equal the values found)
;   D:DDC skip chip=n   not a Trio32, Trio64 or Trio64V+ (the Trio64V2 and UV+ have the serial port)
; Left as found: CR55, CR5C, the DAC write index, CR38, CR39 and the 3D4h index. Interrupts are off
; while a bit is probed (about 11 ms each); between the bits CR55 is back at the value found and the
; interrupt flag as found, so the timer tick is not held off for the whole probe (about 90 ms). In:
; nothing. Out: nothing. Keeps all registers.
ddcprobe:
        cmp byte [vflag],1
        jne .r0
        pushad
        mov al,[chip]
        cmp al,CHIP_T32
        je .go
        cmp al,CHIP_T64
        je .go
        cmp al,CHIP_T64VP
        je .go
        VS 'D:DDC skip chip='
        call vhex2
        call vnl
        jmp .r
.go:    pushf
        cli
        mov dx,0x3D4
        in al,dx
        mov [.idx3d4],al
        mov al,0x38
        call .rdcr
        mov [.cr38],al
        mov al,0x39
        call .rdcr
        mov [.cr39],al
        mov ax,0x4838                   ; unlock: CR38 = 48h, CR39 = A5h
        out dx,ax
        mov ax,0xA539
        out dx,ax
        mov al,0x55
        call .rdcr
        mov [.cr55],al
        mov al,0x5C
        call .rdcr
        mov [.cr5c],al
        mov dx,0x3C8                    ; the DAC write index (CR55 bit 2 = 0 here)
        in al,dx
        mov [.dacidx],al
        mov ah,[.cr55]                  ; CR55 bit 2 = 1: 3C8h reads the GIP
        or ah,4
        mov al,0x55
        mov dx,0x3D4
        out dx,ax
        mov si,20
        call .gip
        mov [.gip0],al
        VS 'D:DDC chip='
        mov al,[chip]
        call vhex2
        VS ' cr6f='
        mov al,0x6F
        call .rdcr
        call vhex2
        VS ' cr55='
        mov al,[.cr55]
        call vhex2
        VS ' cr5c='
        mov al,[.cr5c]
        call vhex2
        VS ' idx='
        mov al,[.dacidx]
        call vhex2
        VS ' gip='
        mov al,[.gip0]
        call vhex2
        call vnl
        xor cx,cx                       ; CL = bit number 0-7
.bit:   mov ah,1
        shl ah,cl
        xor ah,[.cr5c]
        mov bl,ah                       ; BL = the value written
        mov al,0x5C
        mov dx,0x3D4
        out dx,ax
        mov dx,0x3C8                    ; g0: at once, no access between the write and the read
        in al,dx
        mov [.g0],al
        mov si,20
        call .gip
        mov bh,al                       ; BH = GIP with the bit toggled, after about 20 us
        mov si,1000
        call .gip
        mov [.g1m],al                   ; about 1 ms more
        mov si,10000
        call .gip
        mov [.g10m],al                  ; about 10 ms more
        mov ah,[.cr5c]
        mov al,0x5C
        mov dx,0x3D4
        out dx,ax
        mov si,20
        call .gip
        push ax
        VS 'D:DDCGOP b='
        mov al,cl
        call vhex2
        VS ' gop='
        mov al,bl
        call vhex2
        VS ' g0='
        mov al,[.g0]
        call vhex2
        VS ' gip='
        mov al,bh
        call vhex2
        VS ' g1m='
        mov al,[.g1m]
        call vhex2
        VS ' g10m='
        mov al,[.g10m]
        call vhex2
        VS ' back='
        pop ax
        call vhex2
        call vnl
        mov dx,0x3D4                    ; between the bits: CR55 as found (DAC reads), IF as found
        mov ah,[.cr55]
        mov al,0x55
        out dx,ax
        popf
        pushf
        cli
        mov ah,[.cr55]                  ; CR55 bit 2 = 1 again for the next bit
        or ah,4
        mov al,0x55
        out dx,ax
        inc cl
        cmp cl,8
        jb .bit
        mov dx,0x3D4                    ; restore CR55 (GIP off), CR5C, the DAC write index
        mov ah,[.cr55]
        mov al,0x55
        out dx,ax
        mov ah,[.cr5c]
        mov al,0x5C
        out dx,ax
        mov dx,0x3C8
        mov al,[.dacidx]
        out dx,al
        VS 'D:DDC end cr55='
        mov al,0x55
        call .rdcr
        call vhex2
        VS ' cr5c='
        mov al,0x5C
        call .rdcr
        call vhex2
        VS ' idx='
        mov dx,0x3C8
        in al,dx
        call vhex2
        call vnl
        mov dx,0x3D4                    ; the locks and the index as found
        mov ah,[.cr39]
        mov al,0x39
        out dx,ax
        mov ah,[.cr38]
        mov al,0x38
        out dx,ax
        mov al,[.idx3d4]
        out dx,al
        popf
.r:     popad
.r0:    ret
.rdcr:  ; AL = CR index -> AL = value; DX = 3D4h on return
        mov dx,0x3D4
        out dx,al
        inc dx
        in al,dx
        dec dx
        ret
.gip:   ; SI = number of port 61h reads to wait first (about 1 us each) -> AL = 3C8h read; keeps the rest
        push cx
        push dx
        mov cx,si
.gw:    in al,0x61
        loop .gw
        mov dx,0x3C8
        in al,dx
        pop dx
        pop cx
        ret
.idx3d4 db 0
.cr38   db 0
.cr39   db 0
.cr55   db 0
.cr5c   db 0
.dacidx db 0
.gip0   db 0
.g0     db 0
.g1m    db 0
.g10m   db 0

; ---------------- /O register overrides ----------------
; /O applies register values after every VESA and S3 mode set of the run, for bench runs that look
; at a register the BIOS sets (#412: CR31 bit 2 in the packed and direct colour modes; SR15 bit 7 with
; linear addressing). It is a bench switch, not a test: VALIDATE judges what it reads with the override
; in place, so a register test of an overridden register reports the override, and the mode 03 line
; at the end may show an extended register that the BIOS's mode 03 set leaves as the override left it.
; Without /O nothing here runs and INT 10h is not hooked by it.

; ovparse - one /O token at SI (after the O, spaces skipped): SR, CR, GR or AR, a 1-2 digit hex index,
; then '=' (write the value), '+' (set the value's bits in what the register holds) or '-' (clear
; them), a 1-2 digit hex value, and a space, a tab, '/' or the end of the line. No '|' or '&': DOS's
; COMMAND.COM takes '|' as a pipe. ARxx takes '=' only (reading AR00-0F needs the palette address
; source bit clear, which blanks the screen). Up to 8 tokens, applied in the order given; [ovtab]
; holds kind letter, index, operation and value per token.
; In: SI. Out: SI on the delimiter, CF on a bad token or a ninth one. Keeps the other registers.
ovparse:
        push ax
        push bx
        push cx
        push dx
        push di
.sp:    cmp byte [si],' '
        je .sp1
        cmp byte [si],9
        jne .k
.sp1:   inc si
        jmp .sp
.k:     lodsb                           ; the kind letter
        and al,0xDF
        cmp al,'S'
        je .k1
        cmp al,'C'
        je .k1
        cmp al,'G'
        je .k1
        cmp al,'A'
        jne .bad
.k1:    mov bl,al
        lodsb                           ; 'R'
        and al,0xDF
        cmp al,'R'
        jne .bad
        call ovhex
        jc .bad
        mov bh,al                       ; the index
        lodsb                           ; the operation
        cmp al,'='
        je .o
        cmp bl,'A'
        je .bad
        cmp al,'+'
        je .o
        cmp al,'-'
        jne .bad
.o:     mov cl,al
        call ovhex
        jc .bad
        mov ch,al                       ; the value
        mov al,[si]                     ; a delimiter must follow
        cmp al,' '
        je .st
        cmp al,9
        je .st
        cmp al,'/'
        je .st
        cmp al,13
        jne .bad
.st:    movzx di,byte [ovcnt]
        cmp di,8
        jae .bad
        inc byte [ovcnt]
        shl di,2
        mov [ovtab+di],bl
        mov [ovtab+di+1],bh
        mov [ovtab+di+2],cl
        mov [ovtab+di+3],ch
        clc
        jmp .r
.bad:   stc
.r:     pop di
        pop dx
        pop cx
        pop bx
        pop ax
        ret

; ovhex - 1-2 hex digits at SI -> AL, SI on the byte after them. CF when there is no digit.
; Uses DX; keeps the other registers.
ovhex:  xor dx,dx                       ; DL the value so far, DH the digits seen
.h:     lodsb
        cmp al,'0'
        jb .e
        cmp al,'9'
        jbe .d
        and al,0xDF
        cmp al,'A'
        jb .e
        cmp al,'F'
        ja .e
        sub al,'A'-10
        jmp .n
.d:     sub al,'0'
.n:     shl dl,4
        or dl,al
        inc dh
        cmp dh,2
        jb .h
        mov al,dl
        clc
        ret
.e:     dec si                          ; the byte that ended the number
        or dh,dh
        jz .bad
        mov al,dl
        clc
        ret
.bad:   stc
        ret

; ovprint - /O: one line in the log naming the overrides, before the first test:
; "Register overrides after every VESA and S3 mode set (/O): CR31+04 SR15+80". Keeps all registers.
ovprint:
        cmp byte [ovcnt],0
        je .x
        pusha
        PS 'Register overrides after every VESA and S3 mode set (/O):'
        xor bx,bx
        movzx cx,byte [ovcnt]
.l:     mov al,' '
        call putc
        mov al,[ovtab+bx]
        call putc
        mov al,'R'
        call putc
        mov al,[ovtab+bx+1]
        call phex2
        mov al,[ovtab+bx+2]
        call putc
        mov al,[ovtab+bx+3]
        call phex2
        add bx,4
        loop .l
        PS 13,10
        popa
.x:     ret

; ovhook / ovunhook - /O: hook INT 10h with ovi10, and put the vector back. ovhook runs before vinit,
; so /V's hook sits on top of ovi10 and vdone puts ovi10 back; ovunhook runs after vdone.
; Both do nothing without /O. Keep all registers.
ovhook: cmp byte [ovcnt],0
        je .x
        pusha
        push es
        mov ax,0x3510
        int 0x21
        mov [ovold10],bx
        mov [ovold10+2],es
        mov dx,ovi10
        mov ax,0x2510
        int 0x21
        mov byte [ovhooked],1
        pop es
        popa
.x:     ret

ovunhook:
        cmp byte [ovhooked],1
        jne .x
        pusha
        push ds
        lds dx,[ovold10]
        mov ax,0x2510
        int 0x21
        pop ds
        mov byte [ovhooked],0
        popa
.x:     ret

; ovi10 - /O: the INT 10h hook. Every call goes to the BIOS. After a VESA mode set (AX = 4F02h with
; BX bits 8-0 at least 100h, and AX = 004Fh back) or an S3 extended mode set (AH = 00h with AL bits 6-0
; above 13h) it applies the overrides (ovapply). The standard modes 00h-13h are never overridden.
; A mode set the BIOS makes through INT 10h inside another one (a 4F02h that calls its own AH=00h)
; is not overridden: [ovdepth] counts the mode sets under way, and only the outermost one applies
; the overrides, once the BIOS has finished all of its work.
; The caller gets the BIOS's registers and flags, with its own IF.
ovi10:  cmp ax,0x4F02
        je .v
        or ah,ah
        jnz .ch
        push ax
        and al,0x7F
        cmp al,0x13
        pop ax
        ja .go
.ch:    jmp far [cs:ovold10]
.v:     push bx
        and bx,0x01FF
        cmp bx,0x0100
        pop bx
        jb .ch
.go:    push ax                         ; the function, to judge the result
        inc byte [cs:ovdepth]
        pushf
        call far [cs:ovold10]
        push bp
        mov bp,sp                       ; [bp+2] function, [bp+4] IP, [bp+6] CS, [bp+8] caller's flags
        pushf                           ; [bp-2]: the BIOS's flags
        dec byte [cs:ovdepth]
        jnz .na                         ; inside another mode set: that one applies them
        cmp word [bp+2],0x4F02
        jne .ap
        cmp ax,0x004F
        jne .na
.ap:    call ovapply
.na:    push ax
        mov ax,[bp-2]                   ; the BIOS's flags with the caller's IF
        and ax,0xFDFF
        test byte [bp+9],0x02
        jz .ni
        or ah,0x02
.ni:    mov [bp+8],ax
        pop ax
        add sp,2
        pop bp
        add sp,2
        iret

; ovapply - the overrides of [ovtab] on the current mode, in the order given. SR08 = 06h and CR38 =
; 48h, CR39 = A5h unlock the extended registers for the writes; the locks and the 3C4h, 3CEh and CRTC
; index registers are put back as found. The CRTC is at 3D4h or 3B4h by MISC bit 0. '=' writes the
; value; '+' and '-' read the register, set or clear the value's bits and write it back. ARxx is
; written through the 3C0h flip-flop (reset by an input status read, index bit 5 set so the screen
; stays on); the flip-flop is left at the index. Uses only CS: data (it runs inside INT 10h).
; In: nothing. Out: nothing. Keeps all registers and the flags.
ovapply:
        pushf
        pusha
        mov dx,0x3CC
        in al,dx
        mov dx,0x3B4
        test al,1
        jz .m
        mov dx,0x3D4
.m:     mov [cs:ov_crt],dx
        in al,dx
        mov [cs:ov_cri],al
        mov dx,0x3C4
        in al,dx
        mov [cs:ov_sri],al
        mov dx,0x3CE
        in al,dx
        mov [cs:ov_gri],al
        mov dx,0x3C4
        mov al,8
        out dx,al
        inc dx
        in al,dx
        mov [cs:ov_sr08],al
        mov al,6
        out dx,al                       ; unlock the extended SRs
        mov dx,[cs:ov_crt]
        mov al,0x38
        out dx,al
        inc dx
        in al,dx
        mov [cs:ov_cr38],al
        mov al,0x48
        out dx,al
        dec dx
        mov al,0x39
        out dx,al
        inc dx
        in al,dx
        mov [cs:ov_cr39],al
        mov al,0xA5
        out dx,al                       ; unlock the extended CRs
        xor bx,bx
        movzx cx,byte [cs:ovcnt]
.l:     mov al,[cs:ovtab+bx]
        cmp al,'A'
        je .ar
        mov dx,0x3C4
        cmp al,'S'
        je .w
        mov dx,0x3CE
        cmp al,'G'
        je .w
        mov dx,[cs:ov_crt]
.w:     mov al,[cs:ovtab+bx+1]
        out dx,al
        inc dx
        in al,dx
        mov ah,[cs:ovtab+bx+2]
        cmp ah,'='
        jne .w1
        mov al,[cs:ovtab+bx+3]
        jmp .w3
.w1:    cmp ah,'+'
        jne .w2
        or al,[cs:ovtab+bx+3]
        jmp .w3
.w2:    mov ah,[cs:ovtab+bx+3]
        not ah
        and al,ah
.w3:    out dx,al
        jmp .n
.ar:    mov dx,[cs:ov_crt]
        add dx,6                        ; 3DAh or 3BAh: the flip-flop to the index
        in al,dx
        mov dx,0x3C0
        mov al,[cs:ovtab+bx+1]
        or al,0x20
        out dx,al
        mov al,[cs:ovtab+bx+3]
        out dx,al
.n:     add bx,4
        loop .l
        mov dx,[cs:ov_crt]              ; the locks and the indexes back
        mov al,0x39
        mov ah,[cs:ov_cr39]
        out dx,ax
        mov al,0x38
        mov ah,[cs:ov_cr38]
        out dx,ax
        mov al,[cs:ov_cri]
        out dx,al
        mov dx,0x3C4
        mov al,8
        mov ah,[cs:ov_sr08]
        out dx,ax
        mov al,[cs:ov_sri]
        out dx,al
        mov dx,0x3CE
        mov al,[cs:ov_gri]
        out dx,al
        popa
        popf
        ret

; Phase 1: the clean tests of the old S3TEST.
phase1: call t_rom
        call t_chip
        call t_post
        call t_vclr
        call t_font
        call t_scr13
        call t_txscr
        call t_ah09
        call t_plscr
        call t_time
        ret

; Phase 2: the clean sequence of the old S3COMPAT, as one run. The cut-down emulator
; builds cut this file at the same call lines.
compat_run:
        call setup
        call post_tests
        cmp byte [busbit],1              ; /B: CR31 bit 2 for the whole run, restored by cleanup
        jne .nb
        call cr31_bset
        PS 'CR31 bit 2 (16-bit VGA bus) set for this run (/B); cleanup restores it.',13,10
.nb:
        mov byte [pass],1
        PS 13,10,'--- VGA BIOS modes vs IBM reference tables (VGATEST, IBM parameter table) ---',13,10
        call vga_pass
        call modex_all
        PS 13,10,'--- VGA BIOS functions ---',13,10
        call bios_tests
        call bios_more
        PS 13,10,'--- VESA BIOS ---',13,10
        call vesa_global
        PS 13,10,'--- VESA modes (every listed mode, banked and linear) ---',13,10
        call rskips                     ; the register rules of other chips, named once
        call vesa_modes
        PS 13,10,'--- S3 SVGA modes via INT 10h AH=00 (same registers as the VESA set) ---',13,10
        call svga_modes
        PS 13,10,'--- VESA functions ---',13,10
        call vesa_func
        call vesa_more
        call bench_more                 ; the #200 bench observations
        mov byte [pass],2
        PS 13,10,'--- Pass 2: VGA modes set right after a VESA mode (leftover state) ---',13,10
        call vga_pass
        call modex_all
        call cleanup
        ret

; ---------------- ROM checksum ----------------
; The 8-bit sum of C000:0000-7FFF (PCI 2.3 6.3.3.1.3, spec A ROM-1). VALIDATE reads no version text:
; the ROM's identification string is the ROM's own choice (spec A ROM-8), and a search for a vendor's
; sign-on convention stays on the dirty side (leak review of 21 November 2026).

t_rom:  push ds
        mov ax,0xC000
        mov ds,ax
        xor si,si
        xor bl,bl
        mov cx,0x8000
.s:     lodsb
        add bl,al
        loop .s
        pop ds
        mov dx,s_cks
        call puts
        mov al,bl
        call phex2
        cmp bl,0
        sete al
        call result
        ret

; ---------------- chip identification (INFO) ----------------
; CR2D/CR2E = device ID (89h 01h on the V2), CR2F = revision ID (varies with stepping, datasheet
; section 4.1; equals PCI configuration byte 08h), CR30 = chip ID (E1h), then the PCI device and
; revision from chipfind and the chip's market name from chipname. Values come from
; src/tools/common/chip.inc (chipfind already ran chipidregs).
; Prints one line ending in INFO; it is not a test and not counted.
t_chip: mov dx,s_chip
        call puts
        call chipfind                   ; refreshes PCI + chipidregs (CR2D-30, CR6F)
        mov al,[chipcr2d]
        call phex2
        call sp1
        mov al,[chipcr2e]
        call phex2
        call sp1
        mov al,[chipcr2f]
        call phex2
        call sp1
        mov al,[chipcr30]
        call phex2
        mov dx,s_pci
        call puts
        cmp byte [chip],CHIP_NONE
        je .np
        mov ax,[chipdev]
        call phex4
        mov dx,s_rev
        call puts
        mov al,[chiprev]
        call phex2
        call sp1
        call chipname
        call puts
        jmp .e
.np:    mov dx,s_na
        call puts
.e:     mov al,2
        call ccount
        mov dx,s_info
        call puts
        ret

; ---------------- POST state: MCLK vs the datasheet PLL rules, memory type ----------------
; SR10/SR11 set MCLK from the reference clock and the M, N and R fields (PLL-1, PLL-2).
; Project test policy: FAIL if the calculated VCO is outside 135 MHz to [mvcomax].
; WARN 01 for a reserved SR10 bit 7 or an N/M field below the documented range.
; WARN 02 for MCLK above [mclkmax] for the chip and strapped memory type (MEM-1, V2-MEM-1).
; No chip classified (CHIP_NONE): the values are printed, the limit as n/a, and the line is INFO;
; no chip limit is judged (chip.inc). Report the memory type as INFO.

; resultw: the result of a phase-1 line that can warn: AL = 1 PASS, 0 FAIL, 2 WARN (AH = the warn
; bits). PASS/FAIL go through result (a FAIL line keeps ending in "FAIL"); a WARN is counted in
; [tcat]'s category and printed like tend's WARN, with the same /V line copy as result.
resultw: cmp al,2
        jne result
        push ax
        push bx
        movzx bx,byte [tcat]
        shl bx,3                        ; catcnt: 4 words per category (PASS, FAIL, WARN, INFO)
        inc word [catcnt+bx+4]
        inc word [nwarn]
        pop bx
        pop ax
        push ax
        PS '  WARN '
        mov al,ah
        call phex2
        PS 13,10
        cmp byte [vflag],1              ; /V: copy the result line, register dump, flush
        jne .nv
        pusha
        mov si,[vls]
        mov cx,[bp_]
        sub cx,si
        call vcopy
        mov ax,[bp_]
        mov [vls],ax
        popa
        call vregs
        call vflush
.nv:    pop ax
        ret

t_post: call unlock
        mov al,0x59                     ; the real LFB base, as the system BIOS assigned it (PCI BAR0)
        call rdcr
        mov [base],ah
        mov dx,s_mclk
        call puts
        mov al,0x10
        call rdsr
        mov bl,ah
        mov al,ah
        call phex2
        call sp1
        mov al,0x11
        call rdsr
        mov bh,ah
        mov al,ah
        call phex2
        call sp1
        movzx eax,bh                    ; VCO kHz = 14318 x (M+2) / (N+2)
        and al,0x7F
        add eax,2
        imul eax,eax,14318
        movzx ecx,bl
        and cl,0x1F
        add ecx,2
        xor edx,edx
        div ecx
        mov [mvco],eax
        mov cl,bl
        shr cl,5
        and cl,3
        shr eax,cl                      ; f = VCO / 2^R
        mov [mkhz],eax
        call pdec
        mov al,'/'
        call putc
        call mclklim                    ; EAX = the limit (kHz), FFFFFFFFh = not assessed
        mov [mlim],eax
        cmp eax,0xFFFFFFFF
        jne .lim
        mov dx,s_na                     ; no chip limit: 'n/a'
        call puts
        jmp .lk
.lim:   call pdec
.lk:    mov dx,s_khz
        call puts
        mov byte [tcat],C_S3
        cmp byte [chip],CHIP_NONE       ; no chip classified: no chip limit is judged, the
        jne .judge                      ; line is INFO (chip.inc)
        mov al,2
        call ccount
        mov dx,s_info
        call puts
        jmp .mem
.judge:
        xor dx,dx                       ; DH = warn bits, DL = verdict (EAX is used for the limits)
        mov dl,1                        ; PASS unless the VCO is out of range
        test bl,0x80                    ; SR10 bit 7 reserved (V2-PLL-3): WARN
        jz .c1
        or dh,1
.c1:    test bl,0x1F                    ; N in the data book range 1-31: WARN when 0
        jnz .c2
        or dh,1
.c2:    test bh,0x7F                    ; M in the data book range 1-127: WARN when 0
        jnz .c3
        or dh,1
.c3:    cmp dword [mvco],135000         ; VCO hard range 135 MHz to [mvcomax] (PLL-1, PLL-2):
        jb .mf                          ; outside it the PLL cannot lock: FAIL
        mov eax,[mvcomax]
        cmp [mvco],eax
        ja .mf
        mov eax,[mkhz]
        cmp eax,[mlim]
        jbe .mr
        or dh,2                         ; above the data book maximum (MEM-1/V2-MEM-1): WARN,
        jmp .mr                         ; stock BIOSes and cards run higher, see the header
.mf:    xor dl,dl
.mr:    cmp dl,1                        ; a warning with an otherwise valid PLL is a WARN line,
        jne .go                         ; not a PASS
        test dh,dh
        jz .go
        mov dl,2
.go:    mov ax,dx                       ; resultw: AL = verdict, AH = warn bits
        call resultw
.mem:   mov dx,s_edo                    ; memory type: INFO
        call puts
        mov al,0x36
        call rdcr
        mov al,ah
        call phex2
        call sp1
        shr ah,2
        and ah,3
        movzx bx,ah
        shl bx,1
        mov dx,[memnames+bx]
        cmp byte [chip],CHIP_T64        ; Trio32/64: 10b is EDO (one EDO mode), 00b/01b reserved
        je .t64
        cmp byte [chip],CHIP_T32
        jne .mn
.t64:   mov dx,[memn64+bx]
.mn:    call puts
        mov al,2
        call ccount
        mov dx,s_info
        call puts
        ret

; mclklim: EAX = the MCLK limit (kHz) for [chip] and the strapped memory type: [mclkmax], on the
; Trio64V2 60 MHz for 1-cycle EDO (CR36 bits 3-2 = 00b) and 66.67 MHz otherwise (MEM-1, V2-MEM-1).
; FFFFFFFFh = not assessed: no chip classified (CHIP_NONE) or no row in the chip rules (Trio3D,
; Trio3D/2X). Keeps every register except EAX and flags.
mclklim:
        push bx
        mov eax,0xFFFFFFFF              ; no chip classified: not assessed (chip.inc)
        cmp byte [chip],CHIP_NONE
        je .r
        mov eax,[mclkmax]
        cmp byte [chip],CHIP_T64V2      ; Trio64V2: by the memory type (V2-MEM-1)
        jne .r
        push eax
        mov al,0x36
        call rdcr
        mov bl,ah
        pop eax
        test bl,0x0C
        jnz .r                          ; SGRAM, 2-cycle EDO, fast page: 66.67 MHz
        mov eax,60000                   ; 1-cycle EDO
.r:     pop bx
        ret

; The video memory CR36 bits 7-5 report (the BIOS writes them at POST after testing the memory;
; datasheets: 000b 4 MB, 100b 2 MB, 110b 1 MB, 111b 0.5 MB on the Trio32): AL = 1, 2 or 4 (0.5 MB
; gives 1). Keeps the other registers.

t_vclr: VS 'D:TEST vga clear'
        call vnl
        call vflush
        push es
        mov byte [tmp],0
        mov ax,0x0013
        int 0x10
        mov ax,0xA000
        mov es,ax
        xor di,di
        mov cx,0x8000
        mov ax,0x5555
        rep stosw
        mov ax,0x0013
        int 0x10
        xor di,di
        mov cx,0x8000
        xor ax,ax
        repe scasw
        je .m12
        or byte [tmp],1
.m12:   mov ax,0x0012
        int 0x10
        xor di,di                       ; write mode 0, map mask 0Fh: all planes
        mov cx,0x8000
        mov ax,0xAAAA
        rep stosw
        mov ax,0x0012
        int 0x10
        mov bl,0
.pl:    mov dx,0x3CE
        mov al,0x04
        mov ah,bl
        out dx,ax                       ; read map = plane BL
        xor di,di
        mov cx,0x8000
        xor ax,ax
        repe scasw
        je .pn
        or byte [tmp],2
.pn:    inc bl
        cmp bl,4
        jb .pl
        mov ax,0x0003
        int 0x10
        mov ax,0xB800
        mov es,ax
        xor di,di
        mov cx,0x4000
        mov ax,0x55AA
        rep stosw
        mov ax,0x0003
        int 0x10
        xor di,di
        mov cx,0x4000
        mov ax,0x0720
        repe scasw
        je .e
        or byte [tmp],4
.e:     pop es
        mov dx,s_vclr
        jmp bits_result

; ---------------- font load (p12: 32-bit) ----------------
; Mode 03h with AX=1114h: plane 2 holds the 8x16 font of AX=1130h BH=06h at 32 bytes per character;
; after AX=1112h the 8x8 font of BH=03h (8 bytes per character). The mode set loads the font with the
; same routine, plus the 9x16 alternates in 9-dot modes, which is why 1114h is used for the check. Plane 2 is read with SR04 = 06h, GR04 = 02h,
; GR05 = 00h, GR06 = 04h; the next mode set puts them back. Fail bits: 1 8x16, 2 8x8.

t_font: VS 'D:TEST font load'
        call vnl
        call vflush
        mov byte [tmp],0
        mov ax,0x0003
        int 0x10
        mov ax,0x1114                   ; 8x16 (the mode set adds the 9x16 alternates in 9-dot modes)
        xor bl,bl
        int 0x10
        mov bh,6
        mov cx,16
        call fchk
        jz .f8
        or byte [tmp],1
.f8:    mov ax,0x1112
        xor bl,bl
        int 0x10
        mov bh,3
        mov cx,8
        call fchk
        jz .e
        or byte [tmp],2
.e:     mov ax,0x0003
        int 0x10
        mov dx,s_font
        jmp bits_result

; Plane 2 against the BIOS font table BH (AX=1130h), CX bytes per character -> ZF=1 when equal.

fchk:   push ds
        push es
        push cx
        mov ax,0x1130
        int 0x10                        ; ES:BP = table
        pop cx
        push es
        pop ds
        mov si,bp
        push cx
        mov dx,0x3C4
        mov ax,0x0604
        out dx,ax
        mov dx,0x3CE
        mov ax,0x0204
        out dx,ax
        mov ax,0x0005
        out dx,ax
        mov ax,0x0406
        out dx,ax
        pop cx
        mov ax,0xA000
        mov es,ax
        xor di,di
        mov bx,256
.c:     push cx
        push di
        repe cmpsb
        pop di
        pop cx
        jne .r
        add di,32
        dec bx
        jnz .c
.r:     pop es
        pop ds
        ret

; ---------------- mode 13h scroll ----------------
; A000 is filled with (7x + 13y) mod 256, then each case is checked pixel by pixel against the same
; formula: A AH=06h AL=1 full screen, fill 1Fh; B AH=06h AL=2 rows 3-10, columns 5-20, fill 05h;
; C AH=07h AL=1 the same window, fill 44h; D AH=06h AL=0 rows 1-3, columns 2-4, fill 33h; E an
; AH=0Eh line feed on the last row, which scrolls the screen too: EAX bits 31-16 must come back as the
; caller had them (5A5Ah), as in the other cases (the caller's registers are kept, project design choice).
; Fail bits 1 A, 2 B, 4 C, 8 D, 10h E.

t_scr13:
        VS 'D:TEST mode 13h scroll'
        call vnl
        call vflush
        mov byte [tmp],0
        mov si,scrtab
.n:     cmp word [si],0
        je .e
        push si
        mov ax,0x0013
        int 0x10
        call fill13
        mov ax,[si]
        mov bx,[si+2]
        mov cx,[si+4]
        mov dx,[si+6]
        int 0x10
        pop si
        push si
        call chk13
        pop si
        jz .ok
        mov al,[si+19]                  ; fail bit (the byte after the 0 at +18)
        or [tmp],al
.ok:    add si,20
        jmp .n
.e:     mov ax,0x0013                   ; E: AH=0Eh line feed on the last row keeps EAX bits 31-16
        int 0x10
        mov ah,0x02
        xor bh,bh
        mov dx,0x1827
        int 0x10
        mov eax,0x5A5A0E0A
        mov bx,0x0007
        int 0x10
        shr eax,16
        cmp ax,0x5A5A
        je .ee
        or byte [tmp],0x10
.ee:    mov dx,s_scr
        jmp bits_result

fill13: push es
        mov ax,0xA000
        mov es,ax
        xor di,di
        xor dx,dx                       ; y
.y:     mov ax,dx
        imul ax,ax,13
        mov cx,320
.x:     stosb
        add al,7
        loop .x
        inc dx
        cmp dx,200
        jb .y
        pop es
        ret

; SI = case: +8 x0, +10 x1, +12 y0, +14 y1, +16 shift (lines, + = up, - = down), +3 fill (BH). ZF=1 when
; every pixel is as expected.

chk13:  push es
        mov ax,0xA000
        mov es,ax
        xor di,di
        xor bp,bp                       ; y
.y:     xor cx,cx                       ; x
.x:     mov bx,bp                       ; BX = source line for an unchanged pixel
        cmp cx,[si+8]
        jb .p
        cmp cx,[si+10]
        ja .p
        cmp bp,[si+12]
        jb .p
        cmp bp,[si+14]
        ja .p
        mov ax,[si+16]
        or ax,ax
        js .dn
        mov bx,[si+14]                  ; up: lines y0..y1-shift come from y+shift, the rest is fill
        sub bx,ax
        cmp bp,bx
        jg .fl
        mov bx,bp
        add bx,ax
        jmp .p
.dn:    neg ax                          ; down: lines y0+shift..y1 come from y-shift
        mov bx,[si+12]
        add bx,ax
        cmp bp,bx
        jl .fl
        mov bx,bp
        sub bx,ax
.p:     mov ax,bx                       ; expected (7x + 13 * source line) mod 256
        imul ax,ax,13
        mov dx,cx
        imul dx,dx,7
        add ax,dx
        jmp .c
.fl:    mov al,[si+3]
.c:     cmp al,[es:di]
        jne .r
        inc di
        inc cx
        cmp cx,320
        jb .x
        inc bp
        cmp bp,200
        jb .y
        xor ax,ax                       ; ZF=1
.r:     pop es
        ret

scrtab: ;   AX      BX      CX      DX      x0  x1   y0  y1   shift  -   bit
        dw 0x0601, 0x1F00, 0x0000, 0x1827, 0,  319, 0,  199,  8
        db 0, 1
        dw 0x0602, 0x0500, 0x0305, 0x0A14, 40, 167, 24, 87,   16
        db 0, 2
        dw 0x0701, 0x4400, 0x0305, 0x0A14, 40, 167, 24, 87,   -8
        db 0, 4
        dw 0x0600, 0x3300, 0x0102, 0x0304, 16, 39,  8,  31,   24
        db 0, 8
        dw 0

; ---------------- text scroll (p13: 32-bit fills and window moves) ----------------
; Mode 03h. B800 is filled with the cell word P(c, r) = (7c + 13r) mod 256 | ((5c + 11r) mod 128) << 8,
; then each case is checked cell by cell against the same formula (fill: 20h with attribute BH):
; A AH=06h AL=1 full screen, fill 1Fh; B AH=07h AL=2 full screen, fill 07h; C AH=06h AL=2 rows 3-10,
; columns 5-20 (even width), fill 70h; D AH=07h AL=1 rows 3-10, columns 5-21 (odd width), fill 4Eh;
; E AH=06h AL=0 rows 1-3, columns 2-4, fill 33h; F AH=06h AL=0 full screen, fill 07h; G AH=07h AL=3
; rows 2-9, column 1 (one cell wide), fill 2Ah. Fail bits 1 A, 2 B, 4 C, 8 D, 10h E, 20h F, 40h G.

t_txscr:
        VS 'D:TEST text scroll'
        call vnl
        call vflush
        mov byte [tmp],0
        mov si,txstab
.n:     cmp word [si],0
        je .e
        push si
        mov ax,0x0003
        int 0x10
        call filltx
        mov ax,[si]
        mov bx,[si+2]
        mov cx,[si+4]
        mov dx,[si+6]
        int 0x10
        pop si
        push si
        call chktx
        pop si
        jz .ok
        mov al,[si+19]                  ; fail bit (the byte after the 0 at +18)
        or [tmp],al
.ok:    add si,20
        jmp .n
.e:     mov ax,0x0003
        int 0x10
        mov dx,s_txs
        jmp bits_result

; B800:0000 = P(c, r) for 80 x 25 cells.

filltx: push es
        mov ax,0xB800
        mov es,ax
        xor di,di
        xor dx,dx                       ; r
.r:     xor cx,cx                       ; c
.c:     call ptx
        stosw
        inc cx
        cmp cx,80
        jb .c
        inc dx
        cmp dx,25
        jb .r
        pop es
        ret

; AX = P(CX, DX) (column CX, row DX)

ptx:    push bx
        mov ax,cx
        imul ax,ax,7
        mov bx,dx
        imul bx,bx,13
        add al,bl                       ; character
        mov bx,cx
        imul bx,bx,5
        push dx
        imul dx,dx,11
        add bl,dl
        pop dx
        and bl,0x7F
        mov ah,bl                       ; attribute
        pop bx
        ret

; SI = case: +8 c0, +10 c1, +12 r0, +14 r1, +16 shift (rows, + = up, - = down, 99 = clear), +3 fill
; attribute (BH). ZF=1 when every cell is as expected.

chktx:  push es
        mov ax,0xB800
        mov es,ax
        xor di,di
        xor dx,dx                       ; r
.r:     xor cx,cx                       ; c
.c:     push dx                         ; DX = source row for an unchanged cell
        cmp cx,[si+8]
        jb .p
        cmp cx,[si+10]
        ja .p
        cmp dx,[si+12]
        jb .p
        cmp dx,[si+14]
        ja .p
        mov ax,[si+16]
        or ax,ax
        js .dn
        mov bx,[si+14]                  ; up: rows r0..r1-shift come from r+shift, the rest is fill
        sub bx,ax
        cmp dx,bx
        jg .fl
        add dx,ax
        jmp .p
.dn:    neg ax                          ; down: rows r0+shift..r1 come from r-shift
        mov bx,[si+12]
        add bx,ax
        cmp dx,bx
        jl .fl
        sub dx,ax
.p:     call ptx
        jmp .k
.fl:    mov al,0x20
        mov ah,[si+3]
.k:     pop dx
        cmp ax,[es:di]
        jne .x
        add di,2
        inc cx
        cmp cx,80
        jb .c
        inc dx
        cmp dx,25
        jb .r
        xor ax,ax                       ; ZF=1
.x:     pop es
        ret

txstab: ;   AX      BX      CX      DX      c0  c1  r0  r1  shift  -   bit
        dw 0x0601, 0x1F00, 0x0000, 0x184F, 0,  79, 0,  24, 1
        db 0, 1
        dw 0x0702, 0x0700, 0x0000, 0x184F, 0,  79, 0,  24, -2
        db 0, 2
        dw 0x0602, 0x7000, 0x0305, 0x0A14, 5,  20, 3,  10, 2
        db 0, 4
        dw 0x0701, 0x4E00, 0x0305, 0x0A15, 5,  21, 3,  10, -1
        db 0, 8
        dw 0x0600, 0x3300, 0x0102, 0x0304, 2,  4,  1,  3,  99
        db 0, 0x10
        dw 0x0600, 0x0700, 0x0000, 0x184F, 0,  79, 0,  24, 99
        db 0, 0x20
        dw 0x0703, 0x2A00, 0x0201, 0x0901, 1,  1,  2,  9,  -3
        db 0, 0x40
        dw 0

; ---------------- AH=09h in text modes (p13: 32-bit stores) ----------------
; Mode 03h, B800 filled with P(c, r) as in the text scroll test. AH=09h 'Q' attribute 1Eh at row 5,
; column 10 with CX = 1, 2, 3, 5 and 80 (fail bits 1, 2, 4, 8, 10h), and on page 1 (B800:1000) with
; CX = 3 (fail bit 20h, the BIOS's code path for pages above 0): CX cells become 1E51h, every other
; cell keeps P(c, r) (the cells of a count running past the row continue on the next rows, as on
; the IBM BIOS).

t_ah09: VS 'D:TEST AH=09h text'
        call vnl
        call vflush
        mov byte [tmp],0
        mov si,ah09tab
.n:     cmp word [si],0
        je .e
        push si
        mov ax,0x0003
        int 0x10
        call filltx
        mov ax,[si+4]                   ; page
        mov ah,0x05
        int 0x10
        mov ah,0x02
        mov bh,[si+4]
        mov dx,0x050A
        int 0x10
        mov ax,0x0951
        mov bl,0x1E
        mov bh,[si+4]
        mov cx,[si]
        int 0x10
        mov ax,0x0500
        int 0x10
        pop si
        push si
        call chk09
        pop si
        jz .ok
        mov al,[si+2]
        or [tmp],al
.ok:    add si,6
        jmp .n
.e:     mov ax,0x0003
        int 0x10
        mov dx,s_ah09
        jmp bits_result

; SI = case: +0 count, +4 page. Page 0 cells are P(c, r) except the CX cells from (10, 5); page 1
; (filltx only filled B800:0000-0F9F, page 1 starts at 1000h): its CX cells from (10, 5) are 1E51h.

chk09:  push es
        mov ax,0xB800
        mov es,ax
        cmp byte [si+4],0
        jne .pg1
        xor di,di
        xor dx,dx
.r:     xor cx,cx
.c:     mov ax,dx                       ; cell index r * 80 + c
        imul ax,ax,80
        add ax,cx
        sub ax,5 * 80 + 10
        jb .p
        cmp ax,[si]
        jae .p
        mov ax,0x1E51
        jmp .k
.p:     call ptx
.k:     cmp ax,[es:di]
        jne .x
        add di,2
        inc cx
        cmp cx,80
        jb .c
        inc dx
        cmp dx,25
        jb .r
        xor ax,ax
        jmp .x
.pg1:   mov di,0x1000 + (5 * 80 + 10) * 2
        mov cx,[si]
.q:     cmp word [es:di],0x1E51
        jne .x
        add di,2
        loop .q
        xor ax,ax
.x:     pop es
        ret

ah09tab: ;  count, fail bit, 0, page
        dw 1
        db 1, 0
        dw 0
        dw 2
        db 2, 0
        dw 0
        dw 3
        db 4, 0
        dw 0
        dw 5
        db 8, 0
        dw 0
        dw 80
        db 0x10, 0
        dw 0
        dw 3
        db 0x20, 0
        dw 1
        dw 0

; ---------------- planar scroll (p13: 32-bit set/reset fills) ----------------
; Modes 12h (80 bytes x 480 lines, 16-line characters) and 0Dh (40 x 200, 8-line characters), with
; the geometry taken from the BIOS data area (44Ah columns, 485h character height, 484h rows - 1).
; Every plane p is filled with Q(p, x, y) = (7x + 13y + 85p) mod 256 (x byte column, y scan line), then
; each case is checked byte by byte in all four planes (fill: FFh in the planes of the colour BH, else
; 00h). Mode 12h: A AH=06h AL=1 full screen, colour 0Eh; B AH=07h AL=2 full screen, 05h; C AH=06h
; AL=3 rows 3-10, columns 5-20, 0Ah; D AH=07h AL=1 rows 3-10, columns 5-22 (18 bytes, not a multiple of
; 4), 03h; E AH=06h AL=0 rows 1-3, columns 2-4, 0Fh; F AH=06h AL=0 full screen, 09h. Mode 0Dh: G AH=06h
; AL=1 full screen, 0Ch; H AH=07h AL=1 rows 3-10, columns 5-22, 06h. Fail bits 1 A, 2 B, 4 C, 8 D,
; 10h E, 20h F, 40h G, 80h H.

t_plscr:
        VS 'D:TEST planar scroll'
        call vnl
        call vflush
        mov si,plstab
        mov dx,s_pls
        call plrun
.s6:    VS 'D:TEST planar scroll 6Ah'
        call vnl
        call vflush
        mov si,plst6a
        mov dx,s_pl6a
; SI = table, DX = result text

plrun:  mov byte [tmp],0
        push dx
.n:     cmp word [si],0
        je .e
        push si
        mov ax,[si+20]                  ; mode
        int 0x10
        push es
        xor ax,ax
        mov es,ax
        mov ax,[es:0x44A]
        mov [plbpl],ax
        movzx ax,byte [es:0x485]
        mov [plchh],ax
        movzx bx,byte [es:0x484]
        inc bx
        mul bx
        mov [pllines],ax
        pop es
        call fillpl
        mov ax,[si]
        mov bx,[si+2]
        mov cx,[si+4]
        mov dx,[si+6]
        int 0x10
        pop si
        push si
        call chkpl
        pop si
        jz .ok
        mov al,[si+19]                  ; fail bit (the byte after the 0 at +18)
        or [tmp],al
.ok:    add si,22
        jmp .n
.e:     mov ax,0x0003
        int 0x10
        pop dx
        jmp bits_result

; Q(p, x, y) into AL: plane [plp], CX = x, DX = y

qpl:    push bx
        mov ax,cx
        imul ax,ax,7
        mov bx,dx
        imul bx,bx,13
        add al,bl
        mov bl,[plp]
        imul bx,bx,85
        add al,bl
        pop bx
        ret

; Fill the four planes with Q: write mode 0, no set/reset, bit mask FFh, one plane at a time.

fillpl: push es
        mov ax,0xA000
        mov es,ax
        mov dx,0x3CE
        mov ax,0x0005
        out dx,ax
        mov ax,0x0001
        out dx,ax
        mov ax,0x0003
        out dx,ax
        mov ax,0xFF08
        out dx,ax
        mov byte [plp],0
.p:     mov dx,0x3C4
        mov ah,1
        mov cl,[plp]
        shl ah,cl
        mov al,0x02
        out dx,ax
        xor di,di
        xor dx,dx                       ; y
.y:     xor cx,cx                       ; x
.x:     call qpl
        stosb
        inc cx
        cmp cx,[plbpl]
        jb .x
        inc dx
        cmp dx,[pllines]
        jb .y
        inc byte [plp]
        cmp byte [plp],4
        jb .p
        mov dx,0x3C4
        mov ax,0x0F02
        out dx,ax
        pop es
        ret

; SI = case (as txstab, in character cells; +3 colour). ZF=1 when every byte of every plane is as
; expected. Uses read map select (GR04) per plane and puts it back to 0.

chkpl:  push es
        push bp
        mov ax,0xA000
        mov es,ax
        mov byte [plp],0
.p:     mov dx,0x3CE
        mov ah,[plp]
        mov al,0x04
        out dx,ax
        xor di,di
        xor dx,dx                       ; y
.y:     mov ax,dx                       ; BP = character row of y
        push dx
        xor dx,dx
        div word [plchh]
        mov bp,ax
        pop dx
        xor cx,cx                       ; x
.x:     push dx                         ; DX = source line for an unchanged byte
        cmp cx,[si+8]
        jb .q
        cmp cx,[si+10]
        ja .q
        cmp bp,[si+12]
        jb .q
        cmp bp,[si+14]
        ja .q
        mov ax,[si+16]
        or ax,ax
        js .dn
        mov bx,[si+14]                  ; up: rows r0..r1-shift come from r+shift, the rest is fill
        sub bx,ax
        cmp bp,bx
        jg .fl
        imul ax,[plchh]
        add dx,ax
        jmp .q
.dn:    neg ax                          ; down: rows r0+shift..r1 come from r-shift
        mov bx,[si+12]
        add bx,ax
        cmp bp,bx
        jl .fl
        imul ax,[plchh]
        sub dx,ax
.q:     call qpl
        jmp .k
.fl:    mov bl,[si+3]
        mov al,0
        push cx
        mov cl,[plp]
        shr bl,cl
        pop cx
        test bl,1
        jz .k
        mov al,0xFF
.k:     pop dx
        cmp al,[es:di]
        jne .x0
        inc di
        inc cx
        cmp cx,[plbpl]
        jb .x
        inc dx
        cmp dx,[pllines]
        jb .y
        inc byte [plp]
        cmp byte [plp],4
        jb .p
        xor ax,ax                       ; ZF=1
.x0:    pushf
        mov dx,0x3CE
        mov ax,0x0004
        out dx,ax
        popf
        pop bp
        pop es
        ret

plstab: ;   AX      BX      CX      DX      c0  c1  r0  r1  shift  -   bit  mode
        dw 0x0601, 0x0E00, 0x0000, 0x1D4F, 0,  79, 0,  29, 1
        db 0, 1
        dw 0x12
        dw 0x0702, 0x0500, 0x0000, 0x1D4F, 0,  79, 0,  29, -2
        db 0, 2
        dw 0x12
        dw 0x0603, 0x0A00, 0x0305, 0x0A14, 5,  20, 3,  10, 3
        db 0, 4
        dw 0x12
        dw 0x0701, 0x0300, 0x0305, 0x0A16, 5,  22, 3,  10, -1
        db 0, 8
        dw 0x12
        dw 0x0600, 0x0F00, 0x0102, 0x0304, 2,  4,  1,  3,  99
        db 0, 0x10
        dw 0x12
        dw 0x0600, 0x0900, 0x0000, 0x1D4F, 0,  79, 0,  29, 99
        db 0, 0x20
        dw 0x12
        dw 0x0601, 0x0C00, 0x0000, 0x1827, 0,  39, 0,  24, 1
        db 0, 0x40
        dw 0x0D
        dw 0x0701, 0x0600, 0x0305, 0x0A16, 5,  22, 3,  10, -1
        db 0, 0x80
        dw 0x0D
        dw 0
; S3 mode 6Ah (800x600x4, 100 bytes a line, 16-line characters, all in the first 64 KB of each plane)

plst6a: dw 0x0601, 0x0E00, 0x0000, 0x2463, 0,  99, 0,  36, 1
        db 0, 1
        dw 0x6A
        dw 0x0702, 0x0500, 0x0305, 0x1440, 5,  64, 3,  20, -2
        db 0, 2
        dw 0x6A
        dw 0x0600, 0x0B00, 0x0102, 0x0503, 2,  3,  1,  5,  99
        db 0, 4
        dw 0x6A
        dw 0

t_time: VS 'D:TEST timings'
        call vnl
        call vflush
        mov byte [vquiet],1
        pushf
        cli
        mov al,0x34
        out 0x43,al
        xor al,al
        out 0x40,al
        out 0x40,al
        popf
        mov dx,s_t03
        mov bx,tm_03
        call time3
        mov dx,s_t101
        mov bx,tm_101
        call time3
        mov ax,0x4F02
        mov bx,0x0101
        int 0x10
        mov dx,s_t05
        mov bx,tm_05
        call time3
        mov ax,0x0013
        int 0x10
        mov dx,s_tscr
        mov bx,tm_scr
        call time3
        mov ax,0x0003
        int 0x10
        mov dx,s_ttcl
        mov bx,tm_tcl
        call time3
        mov ax,0x0012
        int 0x10
        mov dx,s_tpcl
        mov bx,tm_pcl
        call time3
        mov ax,0x0003
        int 0x10
        mov byte [vquiet],0
        cmp byte [vflag],1              ; /V keeps mode 2 for its call timing (vdone restores)
        je .r
        pushf
        cli
        mov al,0x36
        out 0x43,al
        xor al,al
        out 0x40,al
        out 0x40,al
        popf
.r:     ret

; DX = line text, BX = routine to time. Prints "text <ms or us with one decimal>  INFO".

time3:  push dx
        mov dword [tmin],0xFFFFFFFF
        mov cx,3
.l:     push cx
        push bx
        call tstamp
        mov [tst],eax
        call bx
        call tstamp
        sub eax,[tst]
        cmp eax,[tmin]
        jae .n
        mov [tmin],eax
.n:     pop bx
        pop cx
        loop .l
        pop dx
        call puts
        mov eax,[tmin]                  ; tenths: counts * 10000 / 1193182
        mov ecx,10000
        mul ecx
        mov ecx,1193182
        div ecx
        call pdec10
        mov al,2
        call ccount
        mov dx,s_tinfo
        call puts
        ret

; EAX = BIOS tick * 65536 + PIT channel 0 counts elapsed in this tick (mode 2: counts down by 1).

tstamp: push es
        push bx
        push dx
        xor ax,ax
        mov es,ax
.r:     mov bx,[es:0x46C]
        call rdcnt
        mov dx,ax
        cmp bx,[es:0x46C]
        jne .r
        mov ax,bx
        shl eax,16
        mov ax,0xFFFF
        sub ax,dx
        pop dx
        pop bx
        pop es
        ret

tm_03:  mov ax,0x0003
        int 0x10
        ret

tm_101: mov ax,0x4F02
        mov bx,0x0101
        int 0x10
        ret

tm_05:  mov cx,1000
.l:     push cx
        mov ax,0x4F05
        xor bx,bx
        mov dx,cx
        and dx,7
        int 0x10
        pop cx
        loop .l
        ret

tm_scr: mov ax,0x0601
        mov bx,0x0700
        xor cx,cx
        mov dx,0x1827
        int 0x10
        ret

tm_tcl: mov ax,0x0600
        mov bx,0x0700
        xor cx,cx
        mov dx,0x184F
        int 0x10
        ret

tm_pcl: mov ax,0x0600
        mov bx,0x0100
        xor cx,cx
        mov dx,0x1D4F
        int 0x10
        ret

; Unlock the S3 extended registers: SR08 = 06h, CR38 = 48h, CR39 = A5h.

; ======================================================================
; Phase 2: the routines moved from S3COMPAT
post_tests:
        call unlock
; MCLK PLL check: FAIL 01 for a VCO outside [vcodsmin] to [mvcomax] (PLL-1, PLL-2).
; WARN 01 for SR10 bit 7 set or N/M below the specified field ranges.
; WARN 02 for MCLK above the chip and memory rating (MEM-1, V2-MEM-1).
; No chip classified (CHIP_NONE): a SKIP line, no chip limit is judged (chip.inc).
        cmp byte [chip],CHIP_NONE       ; no chip classified: no chip limit is judged (chip.inc)
        jne .mck
        SKIPL C_S3,'MCLK PLL (SR10/SR11) vs datasheet','no chip classified, MCLK not assessed'
        jmp .nok
.mck:   TB C_S3,'MCLK PLL (SR10/SR11) vs datasheet'
        call tdots
        RS 0x10
        mov [pn],al
        RS 0x11
        mov [pm],al
        mov al,[pn]
        and al,0x7F                     ; SR10 bit 7 is reserved, not an R bit (V2-PLL-3)
        mov ah,[pm]
        call pllcalc                    ; -> [vco],[fout] kHz
        PS 'MCLK '
        mov eax,[fout]
        call pkhz
        PS ' VCO '
        mov eax,[vco]
        call pkhz
        mov eax,[vcodsmin]
        cmp [vco],eax
        jb .f1                          ; VCO out of the hard range: FAIL
        mov eax,[mvcomax]
        cmp [vco],eax
        ja .f1
        jmp .c1
.f1:    FAILB 1
.c1:    test byte [pn],0x80             ; reserved bit set: WARN
        jz .c1b
        WARNB 1
.c1b:   test byte [pn],0x1F             ; WARN 01 for N below its documented range
        jnz .c1c
        WARNB 1
.c1c:   test byte [pm],0x7F             ; M below the data book range 1-127: WARN
        jnz .c2
        WARNB 1
.c2:    RC 0x36
        mov [tmpb],al
        PS ' CR36='
        mov al,[tmpb]
        call phex2
        call mclklim                    ; the chip's and memory type's maximum (MEM-1, V2-MEM-1)
        cmp [fout],eax
        jbe .ok
        WARNB 2                         ; above the data book maximum (MEM-1/V2-MEM-1): WARN,
                                        ; not FAIL - stock BIOSes and cards run a higher MCLK
.ok:    call tend
.nok:   cmp byte [chip],CHIP_T64V2      ; SR1A exists on the Trio64V2 only
        je .s1a
        SKIPL C_S3,'SR1A bit 4 (FCTD) set at POST','SR1A is a Trio64V2 register'
        SKIPL C_S3,'PCI subsystem ID: ROM 40h, CR81-84','CR81-CR84 are Trio64V2 registers'
        jmp .x
.s1a:   call unlock
        TB C_S3,'SR1A bit 4 (FCTD) set at POST'
        call tdots
        RS 0x1A
        mov [tmpb],al
        PS 'SR1A='
        mov al,[tmpb]
        call phex2
        test byte [tmpb],0x10
        jnz .s1
        FAILB 1
.s1:    call tend
        call unlock
        TB C_S3,'PCI subsystem ID: ROM 40h, CR81-84'
        call tdots
        push es
        mov ax,0xC000
        mov es,ax
        mov eax,[es:0x40]
        pop es
        mov [subrom],eax
        mov si,subcr                    ; CR81-CR84 -> subcr, low byte first
        mov ah,0x81
.sc:    mov al,3
        push ax
        call readreg
        mov [si],al
        pop ax
        inc si
        inc ah
        cmp ah,0x85
        jb .sc
        mov ax,0xB10A                   ; PCI configuration dword 2Ch
        mov bx,[chipbx]
        mov di,0x2C
        int 0x1A
        mov [subpci],ecx
        RC 0x37
        mov [tmpb],al
        PS 'ROM '
        mov eax,[subrom]
        call phex8
        PS ' CR '
        mov eax,[subcr]
        call phex8
        PS ' PCI '
        mov eax,[subpci]
        call phex8
        PS ' CR37='
        mov al,[tmpb]
        call phex2
        test byte [tmpb],0x04
        jz .p1
        FAILB 1
.p1:    mov eax,[subrom]
        cmp eax,[subcr]
        je .p2
        FAILB 2
.p2:    cmp eax,[subpci]
        je .p3
        FAILB 4
.p3:    call tend
.x:     ret

phex8:  push eax                        ; print EAX as 8 hex digits
        shr eax,16
        call phex4
        pop eax
        push eax
        call phex4
        pop eax
        ret

; AL = SR12 (DCLK N and R) -> CF=1 when it holds a reserved R code: on the Trio64V2 ([r3bit]) bit 7 is
; the third R bit and only 100b (divide by 16) of the codes with bit 7 set is defined (Trio64V2
; datasheet section 3.6, V2-PLL-3). Keeps every register.

rcheck: cmp byte [r3bit],1
        jne .ok
        test al,0x80
        jz .ok
        test al,0x60
        jz .ok
        stc
        ret
.ok:    clc
        ret

; AL = N byte (SR10/SR12 style), AH = M byte -> [vco], [fout] in kHz

; PLL: f = 14.31818 MHz * (M+2) / ((N+2) * 2^R); R is 2 bits, plus bit 7 of the N byte on the Trio64V2.

pllcalc:
        push ebx
        push ecx
        push edx
        movzx ecx,al
        and cl,0x1F
        add ecx,2
        movzx ebx,ah
        and bl,0x7F
        add ebx,2
        mov dl,al
        shr dl,5
        and dl,3
        test al,0x80
        jz .r
        cmp byte [r3bit],1              ; bit 7 is R bit 2 on the Trio64V2 only
        jne .r
        or dl,4
.r:     mov [prr],dl
        mov eax,14318
        imul eax,ebx
        xor edx,edx
        div ecx
        mov [vco],eax
        mov cl,[prr]
        shr eax,cl
        mov [fout],eax
        pop edx
        pop ecx
        pop ebx
        ret

psd:    push si                         ; print the '$' string at DX to the log
        push ax
        mov si,dx
.l:     lodsb
        cmp al,'$'
        je .e
        call putc
        jmp .l
.e:     pop ax
        pop si
        ret

pkhz:   push eax                        ; print EAX kHz as MHz with 2 decimals
        push edx
        push ebx
        xor edx,edx
        mov ebx,1000
        div ebx
        push edx
        call pdec
        mov al,'.'
        call putc
        pop eax
        xor edx,edx
        mov ebx,10
        div ebx
        cmp eax,10
        jae .t
        push eax
        mov al,'0'
        call putc
        pop eax
.t:     call pdec
        PS 'MHz'
        pop ebx
        pop edx
        pop eax
        ret


; ======================================================================
; known starting point and clean exit
SCRSAVE equ 0x8000                      ; DOS screen copy at scrseg:8000 (state buffers use 0-7FFF)

; Remember the DOS screen (mode, cursor, font height, text pages) so it can be put back at the end.

save_screen:
        mov ah,0x0F
        int 0x10
        and al,0x7F
        mov [omode],al
        mov [opage],bh
        mov ah,3
        int 0x10
        mov [ocur],dx
        mov [oshape],cx
        push ds
        push es
        xor ax,ax
        mov ds,ax
        mov al,[0x484]
        mov ah,[0x485]
        mov si,[0x44E]
        pop es
        pop ds
        mov [orows],ax
        mov [ostart],si
        cmp byte [omode],3
        ja .x
        push ds
        push es
        mov es,[scrseg]
        mov di,SCRSAVE
        mov ax,0xB800
        mov ds,ax
        xor si,si
        mov cx,0x4000                   ; all 32 KB of text pages
        rep movsw
        pop es
        pop ds
.x:     ret

restore_screen:
        cmp byte [omode],3
        jbe .t
        mov ax,3
        int 0x10
        ret
.t:     movzx ax,byte [omode]
        int 0x10
        mov ah,[orows+1]                ; font height the prompt had
        cmp ah,8
        jne .f14
        mov ax,0x1112
        xor bl,bl
        int 0x10
        jmp .c
.f14:   cmp ah,14
        jne .c
        mov ax,0x1111
        xor bl,bl
        int 0x10
.c:     push ds
        push es
        mov ax,0xB800
        mov es,ax
        xor di,di
        mov ds,[cs:scrseg]
        mov si,SCRSAVE
        mov cx,0x4000
        rep movsw
        pop es
        pop ds
        mov al,[opage]
        mov ah,5
        int 0x10
        mov ah,1
        mov cx,[oshape]
        int 0x10
        mov ah,2
        mov bh,[opage]
        mov dx,[ocur]
        int 0x10
        ret

; Known starting point. INFO: the registers as found. Then mode 03, a baseline snapshot of the
; registers in statelist, and all of VRAM zeroed through the 64 KB window (fail bit 1: 4F02 101h failed).

setup:  ; log what the card looked like, then put it into a known state
        call unlock
        TB C_VGA,'Initial state: mode '
        mov al,[omode]
        call phex2
        PS ' rows '
        movzx eax,byte [orows]
        inc eax
        call pdec
        call sp1
        mov si,showlist
.l:     lodsw
        cmp ax,0xFFFF
        je .d
        push ax
        call pname
        mov al,'='
        call putc
        pop ax
        call readreg
        call phex2
        call sp1
        cmp byte [col],70
        jb .l
        PS 13,10,'      '
        jmp .l
.d:     mov byte [infoflag],1
        call tend
        TB C_VGA,'Setup: mode 03, baseline, VRAM zeroed'
        call flush
        mov ax,3
        int 0x10
        call unlock
        mov si,statelist
        mov cx,STATEN
        mov di,basesnap
        call snap
        mov dword [vbeinfo],'VESA'
        mov ax,0x4F00
        mov di,vbeinfo
        int 0x10
        cmp ax,0x004F
        jne .nv
        mov ax,[vbeinfo+0x12]
        mov [banks],ax
        mov ax,[vbeinfo+4]              ; VBE version: the VBE 2.0 functions are tested from 2.0 on
        mov [vbever],ax
.nv:    call zero_vram
        jnc .z
        FAILB 1
.z:     mov ax,3
        int 0x10
        call unlock
        call tdots
        movzx eax,word [banks]
        shl eax,6
        call pdec
        PS 'KB zeroed'
        call tend
        ret

zero_vram:                              ; all banks to 0 through the 64K window, CF if 4F02 failed
        mov ax,0x4F02
        mov bx,0x0101
        int 0x10
        cmp ax,0x004F
        jne .f
        xor si,si
.b:     call setbank
        push es
        mov ax,0xA000
        mov es,ax
        xor di,di
        xor eax,eax
        mov cx,0x4000
        rep stosd
        pop es
        inc si
        cmp si,[banks]
        jb .b
        clc
        ret
.f:     stc
        ret

; Leave the card in a known state. Mode 03 must give the same registers as the baseline from setup
; (WARN 01 if not, the differences are printed), the S3 extensions must be off (fail 4), then VRAM is
; zeroed again (fail 1) and mode 03 set.

cleanup:
        call cr31_brestore              ; /B: CR31 back before the mode 03 comparison (state list)
        PS 13,10,'--- Final state ---',13,10
        TB C_VGA,'Mode 03 after all tests vs baseline'
        call flush
        mov ax,3
        int 0x10
        call unlock
        call tdots
        mov si,statelist
        mov cx,STATEN
        mov di,snapA
        call snap
        mov si,statelist
        mov cx,STATEN
        mov bx,snapA
        mov di,basesnap
        mov dx,0
        call cmpsnap
        cmp byte [mm_n],0
        je .s
        PS 'leftover from the tests'
        WARNB 1
.s:     mov si,vgaext
        mov dx,4
        call extchk
        call tend
        TB C_VGA,'Cleanup: VRAM zeroed, mode 03'
        call flush
        call zero_vram
        jnc .z
        FAILB 1
.z:     mov ax,3
        int 0x10
        call tdots
        call tend
        ret

; registers shown in the initial state line

showlist: db 0,0, 2,0x10, 2,0x11, 2,0x12, 2,0x13, 2,0x15, 2,0x18, 2,0x1A
        db 3,0x31, 3,0x36, 3,0x3A, 3,0x42, 3,0x50, 3,0x51, 3,0x58, 3,0x59, 3,0x5A
        db 3,0x5D, 3,0x5E, 3,0x67, 3,0x69, 3,0x6A, 3,0x6D, 3,0x90, 3,0x91
        dw 0xFFFF
; registers compared between the start and the end (mode 03 both times). SR12/SR13 (DCLK PLL) are
; left out: mode 03 uses clock select 1 (28 MHz), so they only hold whatever the last VESA mode set

statelist: db 0,0, 2,1, 2,2, 2,3, 2,4, 2,0x0A, 2,0x0B, 2,0x0D, 2,0x10, 2,0x11
        db 2,0x15, 2,0x18, 2,0x1A
%assign i 0
%rep 25
        db 3,i
%assign i i+1
%endrep
        db 3,0x31, 3,0x32, 3,0x33, 3,0x35, 3,0x3A, 3,0x3C, 3,0x40, 3,0x42
        db 3,0x43, 3,0x50, 3,0x51, 3,0x53, 3,0x54, 3,0x58, 3,0x59, 3,0x5A, 3,0x5D
        db 3,0x5E, 3,0x60, 3,0x65, 3,0x66, 3,0x67, 3,0x69, 3,0x6A, 3,0x6B, 3,0x6C
        db 3,0x90
        db 5,5, 5,6, 4,0x10
STATEN  equ ($-statelist)/2

; ======================================================================
; VGA pass
VENT    equ 114

; All entries of vgaref: modes 00h-06h, 0Dh, 0Eh, 10h-13h at 400/480 lines, then 07h and 0Fh last (a
; mono mode changes the 0065h/0066h the next mode set leaves). VGATEST has no 350-line variants, so
; vgaref has none since the leak review of 21 November 2026 (a memtype with bit 7 set would still be
; set at 350 lines below). Run twice: pass 1 from a clean state, pass 2 right after a VESA mode (prevesa).

vga_pass:
        mov word [vi],0
.l:     mov ax,[vi]
        cmp ax,VGAN
        jae .d
        imul si,ax,VENT
        add si,vgaref
        mov [ent],si
        call vga_one
        inc word [vi]
        jmp .l
.d:     ret

prevesa dw 0x4101,0x0111,0x0105,0x0103,0x4111,0x0101,0x0112,0x0107,0x4103,0x0131,0x0133,0x0102,0x0120
        dw 0x0101,0x0101                   ; 07h and 0Fh (the last two entries)

; pvset: pass 2 picks the VESA mode it sets before a VGA mode and prints it. In: AX = the
; wanted mode (prevesa, or 4101h before Mode X). Out: [pvmode] = the mode to set: the wanted one when
; 4F01h reports it as supported (ModeAttributes bit 0; with bit 14, a linear request, also bit 7, linear
; frame buffer available, without it bit 6 clear, windowed access available, VBE 2.0), else the same mode banked, else 0101h, else 0 (none: the VGA mode
; is then set from the state it is in). Prints " after <mode>", " after <mode> (<wanted> not
; offered)" or " after no VESA mode (<wanted> not offered)". Earlier versions of pass 2 set the wanted mode
; without looking at the 4F02h result, so on a BIOS without a linear frame buffer or the S3 mode
; numbers (such as a VBE 1.2 BIOS) a line said "after 4101" when 4F02h had refused it. Keeps all
; registers.

pvset:  pusha
        mov [pvwant],ax
        mov cx,ax
        call pvok
        jnc .y
        and cx,0xBFFF                   ; the same mode banked
        call pvok
        jnc .y
        mov cx,0x0101
        call pvok
        jnc .y
        xor cx,cx
.y:     mov [pvmode],cx
        PS ' after '
        jcxz .none
        mov ax,cx
        call phex4
        cmp cx,[pvwant]
        je .x
        jmp .nl
.none:  PS 'no VESA mode'
.nl:    PS ' ('
        mov ax,[pvwant]
        call phex4
        PS ' not offered) '             ; the space: a long line runs past the dots
.x:     popa
        ret

; pvok: CX = mode (bit 14 = linear) -> CF clear when 4F01h returns 004Fh with ModeAttributes bit 0
; set, and for a linear request bit 7 set too, for a banked request bit 6 clear (D6 = 1: windowed
; memory mode not available, VBE 2.0 Function 01h; a VBE 1.2 BIOS returns the bit as 0). Keeps all
; registers. Earlier, a banked request did not look at D6, so the banked fallback could pick a
; mode that has only a linear frame buffer.

pvok:   pusha
        mov dx,cx
        and cx,0x01FF
        mov di,mibuf
        mov byte [di],0
        mov ax,0x4F01
        int 0x10
        cmp ax,0x004F
        jne .no
        test byte [mibuf],1
        jz .no
        test dh,0x40
        jz .bk
        test byte [mibuf],0x80
        jz .no
        jmp .ok
.bk:    test byte [mibuf],0x40          ; banked: D6 = 1 is no windowed access
        jnz .no
.ok:    popa
        clc
        ret
.no:    popa
        stc
        ret

; pvmset: in pass 2, 4F02h with BX = [pvmode], the mode pvset chose (no call when it is 0). Out:
; [pvax] = the AX of the first refused 4F02h call since pvclr, 004Fh while none was refused: a
; mode line sets the VESA mode again for the second try of a DAC check (dac_mode), and earlier
; a refusal there was overwritten or never checked. Keeps all registers.

pvmset: pusha
        cmp byte [pass],2
        jne .x
        mov bx,[pvmode]
        or bx,bx
        jz .x
        mov ax,0x4F02
        int 0x10
        cmp ax,0x004F
        je .x
        cmp word [pvax],0x004F
        jne .x                          ; keep the first refusal of the line
        mov [pvax],ax
.x:     popa
        ret

; pvclr: at the start of a VGA or Mode X line: no refusal yet, none reported. Keeps all registers.

pvclr:  mov word [pvax],0x004F
        mov byte [pvrep],0
        ret

; pvchk: after pvmset, fail bit 80h when 4F02h refused a mode that 4F01h had reported as supported
; (pvok: ModeAttributes D0, and D7 for a linear request or D6 clear for a banked one; VBE 2.0
; functions 01h and 02h, status 004Fh): prints " 4F02h AX=<status>", once per line (pvrep), so it
; can run again after the DAC check. Keeps all registers.

pvchk:  cmp word [pvax],0x004F
        je .x
        cmp byte [pvrep],0
        jne .x
        mov byte [pvrep],1
        push ax
        PS ' 4F02h AX='
        mov ax,[pvax]
        call phex4
        PS ' '
        pop ax
        FAILB 0x80
.x:     ret

; One VGA mode against the IBM reference. Fail bits:
;   1  MISC, FEAT or CRTC register (CR00-18) differs from IBM: the 27 places vgamask marks, the
;      registers VGATEST's tables give (detail lines show which); VGATEST gives no sequencer,
;      attribute or graphics controller values, so those are not compared (leak review, 21 Nov 2026)
;   2  AH=1Bh state block differs from IBM (bit 4 of +2Dh ignored), or AH=0Fh mode/columns/page wrong;
;      in 0Dh-13h offsets 20h and 21h (0040:0065h, 0040:0066h) must hold the marker BDAMARK that vmset
;      puts in before the mode set: a mode set of those modes leaves both bytes as they were (B0B-8).
;      Source: VGATEST itself; its colour and mono runs give different values for the same modes
;      there (1Eh/3Fh, set by 06h, the mode before 0Dh in DSTATE.COL; 29h/30h, set by 07h, in DSTATE.MON)
;   4  an S3 extension is still on (vgaext: clock select, CR31, CR58, CR67, CR51, CR43, CR5D, CR5E,
;      CR69, SR15, SR18; which of these a mode set clears is the data books' register meaning, not a
;      per-mode choice of a BIOS)
;   8  measured refresh more than 1.5 Hz from the reference (70 Hz, 60 Hz for 11h/12h)
;   10 memory test of the mode's video memory failed
;   20 default DAC not loaded as IBM does: 256-colour table (13h), CGA palette (04h-06h, 0Dh, 0Eh),
;      EGA palette (all others, also in 350-line text); the same entry wrong on a second read and
;      again after the mode set is made a second time (dac_mode)
;   40 measured refresh does not match the rate predicted from the CRTC and clock registers
;   80 pass 2: 4F02h refused the VESA mode set before, which 4F01h reported as supported (pvchk)
; Warn bit 1: mode 10h and 0Fh report 21 rows / 16 lines in AH=1Bh because the 8x14 font is missing
;   (known; IBM's MODE-5 text grid of the 350-line graphics modes is 25 rows / 14 lines).
; Warn bit 2: a default DAC entry read wrong once, right on the second read (a port read glitch).
; Warn bit 4: a default DAC entry wrong on two reads, right after the mode set again (a DAC write
;   that did not land once). Neither is the BIOS's table: it loaded the right value the second time.
; An entry with memtype bit 7 would select 350 scan lines with AH=12h BL=30h AL=01h first (none now).
; Expect PASS for every entry (WARN 01 for mode 10h and 0Fh).

vga_one:
        mov si,[ent]
        mov al,[si]
        call modecat
        TBK 'Mode '
        mov si,[ent]
        mov al,[si]
        call phex2
        PS 'h'
        test byte [si+1],0x80
        jz .s1
        PS ' 350'
.s1:    cmp byte [pass],2
        jne .s2
        mov si,[vi]
        shl si,1
        mov ax,[prevesa+si]
        call pvset                      ; the VESA mode it sets before (4F01 list), printed
.s2:    call flush
        call pvclr
        call vmset
        call pvchk
        call tdots
        ; standard registers vs IBM
        mov si,vgalist
        mov cx,62
        mov di,snapA
        call snap
        mov si,vgalist
        mov cx,62
        mov bx,snapA
        mov di,[ent]
        add di,5
        mov dx,1
        mov bp,vgamask                  ; only the places VGATEST establishes
        call cmpsnapm
        ; AH=1B dynamic state vs IBM
        mov di,dsbuf
        mov cx,32
        xor ax,ax
        rep stosw
        mov di,dsbuf
        xor bx,bx
        mov ah,0x1B
        int 0x10
        mov dword [vtag],'1B  '         ; /V: the state block
        mov si,dsbuf
        mov cx,64
        call vblk
        mov si,dsbuf+4
        mov di,[ent]
        add di,67
        mov cx,47
        mov bl,4
.dl:    mov al,[si]
        mov ah,[di]
        cmp bl,0x20                     ; 20h/21h (0040:0065h/0066h) in 0Dh-13h: the marker vmset
        jb .dk                          ; put in before the mode set, kept (B0B-8); VGATEST's
        cmp bl,0x21                     ; records there are what the mode before them left
        ja .dk
        push si
        mov si,[ent]
        cmp byte [si],0x0D
        pop si
        jb .dk
        mov ah,BDAMARK
.dk:    cmp bl,0x2D
        jne .dc
        and ax,0xEFEF                   ; bit 4 cursor emulation flag: reporting detail
.dc:    cmp al,ah
        je .dn
        push si
        mov si,[ent]
        cmp byte [si],0x10
        je .d10
        cmp byte [si],0x0F
        pop si
        jne .dfl
        jmp .dfont
.d10:   pop si
.dfont: cmp bl,0x22
        je .dkn
        cmp bl,0x23
        jne .dfl
.dkn:   WARNB 1                         ; mode 10h and 0Fh: the 8x14 font of the 350-line modes
        jmp .dn                          ; is missing, the 8x16 font gives 21 rows / 16 lines (known)
.dfl:   push bx
        mov ah,bl
        mov bl,al
        mov bh,[di]
        mov al,6
        call mm_add
        pop bx
        FAILB 2
.dn:    inc si
        inc di
        inc bl
        loop .dl
        ; AH=0F
        mov ah,0x0F
        int 0x10
        mov si,[ent]
        mov cl,[si+68]                  ; columns from AH=1B reference
        cmp al,[si]
        jne .f0
        cmp ah,cl
        jne .f0
        or bh,bh
        jz .ext
.f0:    FAILB 2
        mov bl,al
        mov bh,[si]
        mov ax,0x0007
        call mm_add
        ; S3 extensions must be inactive in VGA modes
.ext:   mov si,vgaext
        mov dx,4
        call extchk
        ; refresh
        call measure
        mov [hz],ax
        mov si,[ent]
        movzx bx,byte [si+2]
        imul bx,bx,10
        sub ax,bx
        jns .p
        neg ax
.p:     cmp ax,15
        jbe .m1
        FAILB 8
.m1:    call predict
        mov [phz],ax
        call cmphz                      ; -> fail 40 / warn
        jnc .m2
        FAILB 0x40
.m2:    PS 'Hz '
        movzx eax,word [hz]
        call pdec10
        mov al,'/'
        call putc
        movzx eax,word [phz]
        call pdec10
        xor ax,ax
        call lineinfo
        ; default DAC loaded by the mode set, as the IBM VGA BIOS does it:
        ; 13h the 256-colour table, 04h-06h/0Dh/0Eh (200 lines) the CGA palette, 07h/0Fh the mono grayscale
        ; palette (dac_mon; a mono display takes the green output; another palette is warned, not failed),
        ; all others the EGA palette
        mov si,[ent]
        mov al,[si]
        cmp al,0x13
        jne .d0
        call dac_256
        jmp .mem
.d0:    cmp al,0x07
        je .dm
        cmp al,0x0F
        je .dm
.dg:    mov byte [cgapal],0
        cmp al,4
        jb .de
        cmp al,6
        jbe .dcg
        cmp al,0x0D
        jb .de
        cmp al,0x0E
        ja .de
.dcg:   mov byte [cgapal],1
.de:    call dac_ega
        jmp .mem
.dm:    call dac_mono
        test word [fails],0x20
        jz .mem
        and word [fails],0xFFDF        ; another mono palette: WARN, not FAIL
        WARNB 1                         ; modes, not VGATEST's DAC.MON ramp (dac_mon): known, warn not fail
.mem:   mov si,[ent]
        mov al,[si+1]
        and al,0x7F
        mov cx,[si+3]
        call memtest
        jnc .e
        FAILB 0x10
.e:     call pvchk                      ; a refusal of the DAC check's second mode set
        mov si,[ent]
        test byte [si+1],0x80
        jz .e5
        mov ax,0x1202                   ; back to 400 scan lines for the following modes
        mov bl,0x30
        int 0x10
.e5:    call tend
        ret

; Mode set of the current entry [ent], as vga_one makes it: in pass 2 first the VESA mode pvset
; chose ([pvmode], none when 0), for a 350-line entry AH=12h BL=30h AL=01h, then AH=00h, then the
; S3 unlock. Also the second try of a DAC check (dac_mode). In: [ent], [pass], [pvmode]. Keeps all
; registers.

vmset:  pusha
        call pvmset                     ; pass 2: the VESA mode pvset chose, its 4F02h result in [pvax]
        mov si,[ent]
        test byte [si+1],0x80
        jz .s400
        mov ax,0x1201                   ; 350-line variant: alternate select 350 scan lines
        mov bl,0x30
        int 0x10
        mov si,[ent]
.s400:  push es                          ; B0B-8: put the marker in 0040:0065h and 0040:0066h, which
        push word 0x40                  ; a mode set of 00h-07h writes and one of 0Dh-13h leaves as
        pop es                          ; it was; vga_one compares state block 20h/21h with it there
        mov word [es:0x65],BDAMARK*0x101
        pop es
        movzx ax,byte [si]
        int 0x10
        call unlock
        popa
        ret

; DAC 0-63 after the mode set. [cgapal]=0: EGA 64-colour palette, colour bits 5-0 = r g b R G B,
; component = 2Ah * (R, G or B bit 2-0) + 15h * (r, g or b bit 5-3).
; [cgapal]=1: CGA palette of the 200-line modes, bits 2-0 = R G B, bit 4 = intensity (+15h on all
; three), bits 3 and 5 ignored, and colour 6 is brown (green 15h instead of 2Ah).
; Builds the 64 expected entries in dacexp, then dac_mode checks them (fail 20, warn 2/4).

dac_ega:
        xor bx,bx
        mov di,dacexp
.l:     mov ax,0x2004                   ; red: 2Ah if bit 2, 15h if bit 5
        call dexp
        mov [di],dl
        mov ax,0x1002                   ; green: bits 1 and 4
        call dexp
        cmp byte [cgapal],1
        jne .g
        mov cl,bl
        and cl,0x17
        cmp cl,6
        jne .g
        mov dl,0x15                     ; CGA brown
.g:     mov [di+1],dl
        mov ax,0x0801                   ; blue: bits 0 and 3
        call dexp
        mov [di+2],dl
        add di,3
        inc bx
        cmp bx,64
        jb .l
        mov si,dacexp
        mov cx,64
        jmp dac_mode

; Modes 07h/0Fh: the mono default palette (VGATEST DAC.MON, dac_mon in vgaref.inc), a grayscale ramp
; R=G=B; a mono display takes the green output (the data book mono signal). Entries 0-63, as dac_ega does.

dac_mono:
        mov si,dac_mon
        mov cx,64
        jmp dac_mode

; Mode 13h: DAC 0-247 must equal IBM's default table (248-255 are 0 in IBM and not compared).

dac_256:
        mov si,dac_col
        mov cx,248
        ; fall through

; Default DAC of the mode just set against the expected table (vga_one, bit 20 and warn 2/4).
; In: SI -> expected entries (R, G, B), CX = number of entries from 0. dacconf reads the DAC; a
; mismatch is read a second time and, if still there, the mode is set again (vmset) and read once
; more. Only a mismatch on all three reads is a FAIL: then the BIOS loaded a wrong value twice. A
; byte wrong once (a port read or a DAC write that did not land, seen on the cards once per run at
; most, docs/765-rom.md) is WARN 2 (right on the second read) or WARN 4 (right after the mode set
; again). The first mismatch is printed: " DAC#xx=rr,gg,bb exp rr,gg,bb" and the outcome (dacrep);
; on a FAIL of the EGA/CGA check " not EGA" or " not CGA" follows.

dac_mode:
        push bp
        xor dl,dl
        mov bp,vmset
        call dacconf
        pop bp
        or al,al
        jz .r
        call dacrep
        cmp al,1
        jne .n1
        WARNB 2
        ret
.n1:    cmp al,2
        jne .n2
        WARNB 4
        ret
.n2:    FAILB 0x20
        mov si,[ent]
        cmp byte [si],0x13
        je .r
        cmp byte [cgapal],1
        je .bc
        PS ' not EGA'
        ret
.bc:    PS ' not CGA'
.r:     ret

; Compare DAC entries 0 to CX-1 with an expected table, one read through 3C7h/3C9h.
; In: SI -> expected (R, G, B per entry), CX = entries (at most 256), DL = tolerance per component.
; Out: CF clear when every component is within DL; CF set: BX = first entry outside, dacbuf holds
; the read. Keeps SI, CX, DX and DI; changes AX and BX.

dacchk: push cx
        push di
        mov di,dacbuf
        xor al,al
        call dacread
        pop di
        pop cx
        push cx
        imul cx,cx,3
        xor bx,bx
.l:     mov al,[dacbuf+bx]
        sub al,[si+bx]                  ; 6-bit values: the difference fits in a signed byte
        jns .p
        neg al
.p:     cmp al,dl
        ja .bad
        inc bx
        loop .l
        pop cx
        clc
        ret
.bad:   mov ax,bx
        mov bl,3
        div bl
        movzx bx,al
        pop cx
        stc
        ret

; Check the DAC (dacchk) and confirm a mismatch before it counts as the BIOS's: read again, then
; repeat the BIOS call (BP -> a routine that keeps all registers) and check a third time.
; In: SI, CX, DL as dacchk, BP. Out: AL = 0 all within DL on the first read, 1 right on the second
; read, 2 right after the call again, 3 still wrong. AL nonzero: [dacbad] = first read's entry,
; [dacv1] its R, G, B; for 3 also [dacbad2] and dacbuf = the third read. Keeps SI, CX, DX, BP.
; /V: one D:DAC record per read (try=n, "ok" or the entry with got= and exp=).

dacconf:
        push bx
        mov al,1
        call .try
        jnc .ok0
        mov [dacbad],bl
        imul bx,bx,3
        mov ax,[dacbuf+bx]
        mov [dacv1],ax
        mov al,[dacbuf+bx+2]
        mov [dacv1+2],al
        mov al,2
        call .try
        mov al,1
        jnc .r
        call bp
        mov al,3
        call .try
        mov al,2
        jnc .r
        mov [dacbad2],bl
        mov al,3
        jmp .r
.ok0:   xor al,al
.r:     pop bx
        ret
.try:   VS 'D:DAC try='                 ; AL = try number -> CF, BX as dacchk
        call vhex2
        call dacchk
        jc .tb
        VS ' ok'
        call vnl
        clc
        ret
.tb:    pushf
        push ax
        push di
        VS ' i='
        mov al,bl
        call vhex2
        VS ' got='
        imul di,bx,3
        push di
        add di,dacbuf
        call .v3
        VS ' exp='
        pop di
        add di,si
        call .v3
        call vnl
        pop di
        pop ax
        popf
        ret
.v3:    mov al,[di]                     ; DI -> 3 bytes, logged as "rr gg bb"
        call vhex2
        VS ' '
        mov al,[di+1]
        call vhex2
        VS ' '
        mov al,[di+2]
        jmp vhex2

; Print the outcome of dacconf: " DAC#xx=rr,gg,bb exp rr,gg,bb" for the first read's entry, then
; AL=1 " ok on 2nd read", AL=2 " ok after the call again", AL=3 " again same" when the third read is
; wrong at the same entry with the same value, else " again DAC#yy=rr,gg,bb".
; In: AL (1-3), SI -> expected table, dacconf's results. Keeps all registers.

dacrep: pusha
        mov dl,al
        PS ' DAC#'
        mov al,[dacbad]
        call phex2
        PS '='
        mov di,dacv1
        call .p3
        PS ' exp '
        movzx di,byte [dacbad]
        imul di,di,3
        add di,si
        call .p3
        cmp dl,1
        jne .n1
        PS ' ok on 2nd read'
        jmp .r
.n1:    cmp dl,2
        jne .n2
        PS ' ok after the call again'
        jmp .r
.n2:    PS ' again '
        movzx di,byte [dacbad2]
        imul di,di,3
        add di,dacbuf
        mov al,[dacbad2]
        cmp al,[dacbad]
        jne .d
        mov ax,[di]
        cmp ax,[dacv1]
        jne .d
        mov al,[di+2]
        cmp al,[dacv1+2]
        jne .d
        PS 'same'
        jmp .r
.d:     PS 'DAC#'
        mov al,[dacbad2]
        call phex2
        PS '='
        call .p3
.r:     popa
        ret
.p3:    mov al,[di]                     ; DI -> 3 bytes, printed as "rr,gg,bb"
        call phex2
        mov al,','
        call putc
        mov al,[di+1]
        call phex2
        mov al,','
        call putc
        mov al,[di+2]
        jmp phex2

; expected component for DAC entry BL: AL = bit worth 2Ah, AH = bit worth 15h (EGA); CGA uses bit 4 for 15h

dexp:   mov dl,0
        test bl,al
        jz .1
        add dl,0x2A
.1:     cmp byte [cgapal],1
        jne .2
        mov ah,0x10
.2:     test bl,ah
        jz .3
        add dl,0x15
.3:     ret

; Read CX DAC entries from index AL into DI (R, G, B, 6 bit each).

dacread:                                ; AL = first, CX = count, DI = dest
        push dx
        mov dx,0x3C7
        out dx,al
        mov dx,0x3C9
        imul cx,cx,3
.l:     in al,dx
        stosb
        loop .l
        pop dx
        ret

; Video memory test of a VGA mode: write an address-derived pattern and read it back.
; Text and CGA modes at B800 (the mode's page size), planar modes plane by plane at A000, chain-4 64 KB.

memtest:                                ; AL type, CX bytes -> CF on error
        cmp al,1
        je .lin8
        cmp al,2
        je .lin8
        cmp al,3
        je mplan
        cmp al,5
        je .linB
        mov ax,0xA000
        xor cx,cx                       ; 65536
        jmp mlin
.lin8:  mov ax,0xB800
        jmp mlin
.linB:  mov ax,0xB000                   ; mono text mode 07h: the window is B000h, 32 KB
        jmp mlin

mlin:   push es
        mov es,ax
        mov [mlen],cx
        xor di,di
.w:     mov ax,di
        xor al,ah
        add al,0x5B
        stosb
        dec word [mlen]
        jnz .w
        mov [mlen],cx
        xor di,di
.r:     mov ax,di
        xor al,ah
        add al,0x5B
        cmp al,[es:di]
        jne .bad
        inc di
        dec word [mlen]
        jnz .r
        pop es
        clc
        ret
.bad:   pushad                          ; /V: first mismatch
        movzx ebx,al
        movzx ecx,byte [es:di]
        mov ax,es
        movzx eax,ax
        shl eax,4
        movzx edx,di
        add eax,edx
        call vmem
        popad
        pop es
        stc
        ret

mplan:  push es
        mov ax,0xA000
        mov es,ax
        mov dx,0x3CE
        mov ax,0x0005
        out dx,ax
        mov ax,0x0003
        out dx,ax
        mov ax,0xFF08
        out dx,ax
        mov ax,0x0001
        out dx,ax
        xor bx,bx
.wp:    mov dx,0x3C4
        mov ah,1
        mov cl,bl
        shl ah,cl
        mov al,2
        out dx,ax
        xor di,di
.w:     mov ax,di
        xor al,ah
        add al,bl
        add al,0x37
        stosb
        or di,di
        jnz .w
        inc bx
        cmp bx,4
        jb .wp
        mov dx,0x3C4
        mov ax,0x0F02
        out dx,ax
        xor bx,bx
.rp:    mov dx,0x3CE
        mov al,4
        mov ah,bl
        out dx,ax
        xor di,di
.r:     mov ax,di
        xor al,ah
        add al,bl
        add al,0x37
        cmp al,[es:di]
        jne .bad
        inc di
        jnz .r
        inc bx
        cmp bx,4
        jb .rp
        mov dx,0x3CE
        mov ax,0x0004
        out dx,ax
        pop es
        clc
        ret
.bad:   pushad                          ; /V: first mismatch, address = plane:offset
        movzx ecx,byte [es:di]
        movzx edx,bx                    ; plane
        movzx ebx,al                    ; expected
        mov eax,edx
        shl eax,16
        mov ax,di
        call vmem
        popad
        mov dx,0x3CE
        mov ax,0x0004
        out dx,ax
        pop es
        stc
        ret

; ======================================================================
; Mode X family: misc, hz10, count, regs...

mxtab:  db 0x63
        dw 701
        db 2
        dw 0x0014,0xE317
        db 'Mode Y 320x200 unchained$'
        db 0xE3
        dw 599
        db 10
        dw 0x0D06,0x3E07,0x4109,0xEA10,0xAC11,0xDF12,0x0014,0xE715,0x0616,0xE317
        db 'Mode X 320x240$'
        db 0x63
        dw 701
        db 3
        dw 0x4009,0x0014,0xE317
        db 'Mode X 320x400$'
        db 0xE7
        dw 602
        db 17                           ; 17 register writes (the 0 word after them is padding)
        dw 0x6B00,0x5901,0x5A02,0x8E03,0x5E04,0x8A05,0x0D06,0x3E07,0x4109,0xEA10,0xAC11,0xDF12,0x2D13,0x0014,0xE715,0x0616,0xE317
        dw 0x0000
        db 'Mode X 360x240$'
        db 0xE7
        dw 602
        db 17
        dw 0x6B00,0x5901,0x5A02,0x8E03,0x5E04,0x8A05,0x0D06,0x3E07,0x4009,0xEA10,0xAC11,0xDF12,0x2D13,0x0014,0xE715,0x0616,0xE317
        dw 0x0000
        db 'Mode X 360x480$'
        db 0

mxtext: db 'Text 80x50 (AX=1112)$'

; Mode X family (unchained 256-colour modes made from 13h by register writes, as games do) and
; 80x50 text (AX=1112h). Fail bits: 1 font height (CR09) wrong in 80x50, 2 BIOS data rows/height
; wrong, 4 S3 extension left on, 8 refresh off by more than 1.5 Hz, 10 planar memory test,
; 40 refresh vs register prediction, 80 pass 2: 4F02h refused the VESA mode set before, which 4F01h
; reported as supported (pvchk). Expect PASS.

modex_all:
        mov si,mxtab
.l:     cmp byte [si],0
        je .t
        mov [ent],si
        call modex_one
        mov si,[ent]
        movzx cx,byte [si+3]
        add si,4
        shl cx,1
        add si,cx
.s:     lodsb
        cmp al,'$'
        jne .s
        jmp .l
.t:     ; 80x50 text
        TB C_VGA,'Text 80x50 (AX=1112)'
        cmp byte [pass],2
        jne .t1
        PS ' (pass 2)'
.t1:    call flush
        mov ax,3
        int 0x10
        mov ax,0x1112
        xor bl,bl
        int 0x10
        call unlock
        call tdots
        push es
        xor ax,ax
        mov es,ax
        mov al,[es:0x484]
        mov ah,[es:0x485]
        pop es
        cmp ax,0x0831
        je .t2
        FAILB 2
.t2:    RC 9
        and al,0x1F
        cmp al,7
        je .t3
        FAILB 1
.t3:    mov si,vgaext
        mov dx,4
        call extchk
        call measure
        mov [hz],ax
        sub ax,701
        jns .t4
        neg ax
.t4:    cmp ax,15
        jbe .t5
        FAILB 8
.t5:    PS 'Hz '
        movzx eax,word [hz]
        call pdec10
        call tend
        mov ax,3
        int 0x10
        ret

; One Mode X variant: mode 13h, then sequencer/misc/CRTC writes from mxtab, measure, memory test.

modex_one:
        call tbeginx
        mov si,[ent]
        movzx cx,byte [si+3]
        add si,4
        shl cx,1
        add si,cx
        cmp word [si],0
        jne .n
        add si,2
.n:     mov dx,si
        call puts
        cmp byte [pass],2
        jne .n2
        mov ax,0x4101
        call pvset                      ; 4101h, or the mode the 4F01 list offers instead
.n2:    call flush
        call pvclr
        call pvmset                     ; pass 2: the VESA mode pvset chose, its 4F02h result in [pvax]
        mov ax,0x13
        int 0x10
        call unlock
        mov si,[ent]
        mov dx,0x3C4
        mov ax,0x0604
        out dx,ax
        mov ax,0x0100
        out dx,ax
        mov dx,0x3C2
        mov al,[si]
        out dx,al
        mov dx,0x3C4
        mov ax,0x0300
        out dx,ax
        mov dx,0x3D4
        mov al,0x11
        out dx,al
        inc dx
        in al,dx
        and al,0x7F
        out dx,al
        dec dx
        movzx cx,byte [si+3]
        add si,4
.r:     lodsw
        out dx,ax
        loop .r
        call pvchk
        call tdots
        mov si,vgaext
        mov dx,4
        call extchk
        call measure
        mov [hz],ax
        mov si,[ent]
        sub ax,[si+1]
        jns .p
        neg ax
.p:     cmp ax,15
        jbe .q
        FAILB 8
.q:     call predict
        mov [phz],ax
        call cmphz
        jnc .q2
        FAILB 0x40
.q2:    PS 'Hz '
        movzx eax,word [hz]
        call pdec10
        mov al,'/'
        call putc
        movzx eax,word [phz]
        call pdec10
        xor ax,ax
        call lineinfo
        call mplan
        jnc .m
        FAILB 0x10
.m:
        call tend
        ret

; ======================================================================
; VGA BIOS function tests (after VGATEST)

; VGA BIOS functions, after VGATEST tests 2-12. Each test is one result line; fail bits per test:
;   AH=01/02/03 cursor   1 CR0A/CR0B not 0D/0E for shape 0607h (emulation), 2 AH=03 shape,
;                        4 CR0E/CR0F or AH=03 position, 8 emulation off (AH=12 BL=34) not honoured
;   AH=04 light pen      1 a light pen reported (the VGA has none)
;   AH=05 pages          1 CR0C/CR0D start address not 40:4E, 2 40:62 not the page or 40:4E not page *
;                        page size of the IBM BIOS (mode 03h: 1000h, 0Dh: 2000h), so a call that does
;                        nothing fails too

bios_tests:
        ; ---- cursor
        mov ax,3
        int 0x10
        TB C_CGA,'AH=01/02/03 cursor + emulation'
        call tdots
        mov ah,1
        mov cx,0x0607
        int 0x10
        RC 0x0A
        and al,0x1F
        mov bl,al
        mov bh,0x0D
        cmp bl,bh
        je .c1
        mov ax,0x0A03
        call mm_add
        FAILB 1
.c1:    RC 0x0B
        and al,0x1F
        mov bl,al
        mov bh,0x0E
        cmp bl,bh
        je .c2
        mov ax,0x0B03
        call mm_add
        FAILB 1
.c2:    mov ah,3
        xor bh,bh
        int 0x10
        cmp cx,0x0607
        je .c3
        FAILB 2
.c3:    mov ah,2
        xor bh,bh
        mov dx,0x0510
        int 0x10
        RC 0x0E
        mov ah,al
        push ax
        RC 0x0F
        pop bx
        mov bl,al
        cmp bx,5*80+16
        je .c4
        FAILB 4
.c4:    mov ah,3
        xor bh,bh
        int 0x10
        cmp dx,0x0510
        je .c5
        FAILB 4
.c5:    mov ax,0x1201                   ; emulation off
        mov bl,0x34
        int 0x10
        cmp al,0x12
        je .c6
        FAILB 8
.c6:    mov ah,1
        mov cx,0x0607
        int 0x10
        RC 0x0A
        and al,0x1F
        cmp al,6
        jne .c7
        RC 0x0B
        and al,0x1F
        cmp al,7
        je .c8
.c7:    FAILB 8
.c8:    mov ax,0x1200
        mov bl,0x34
        int 0x10
        call tend
        ; ---- light pen
        TB C_CGA,'AH=04 light pen not present'
        call tdots
        mov ah,4
        int 0x10
        or ah,ah
        jz .l1
        FAILB 1
.l1:    call tend
        ; ---- pages
        TB C_CGA,'AH=05 pages (mode 03 p3, mode 0D p7)'
        call tdots
        mov ax,3
        int 0x10
        mov ax,0x0503
        int 0x10
        mov ax,0x0003                   ; page 3, start 3 * 1000h
        mov cx,0x3000
        call pgchk
        mov ax,0x0D
        int 0x10
        mov ax,0x0507
        int 0x10
        mov ax,0x0007                   ; page 7, start 7 * 2000h
        mov cx,0xE000
        call pgchk
        mov ax,0x0500
        int 0x10
        call tend
        ; ---- scroll
        call scroll_test
        ; ---- text I/O
        call textio
        ; ---- pixels
        call pixels
        ; ---- palette
        call palette_tests
        ; ---- save/restore
        call saverest
        ; ---- fonts
        call fonts
        ; ---- alternate select
        call altsel
        ; ---- DCC, static table, EGA info
        call misc_bios
        ; ---- AH=0Bh, PEL mask, text font loads
        call bios_gaps
        ret

; Functions no other test checks (each one turned into a call that does nothing passed every test at
; the time). Expected values from the IBM PC AT/PS/2 BIOS interface and the cleared rules of
; docs/bios-rules.md (mode 04h: AR00 00h, AR01-03 13h/15h/17h = palette 1 with intensity, B0B-5 and
; B0B-6; BDA 466h 30h, B0B-8).
;   AH=0Bh CGA colours    mode 04h: 1 BH=1 BL=0: AR01-03 = 12h/14h/16h (palette 0, intensity kept),
;                         2 BDA 466h bit 5 = 0, 4 BH=1 BL=1: AR01-03 = 13h/15h/17h and bit 5 = 1,
;                         8 BH=0 BL=01h: background AR00 = 01h, 10h border AR11 = 01h, 20h BDA 466h
;                         = 21h (colour 1, palette 1, BL bit 4 = 0: intensity off) and AR01-03 =
;                         03h/05h/07h; mode 03h: 40h BH=0 BL=04h: border AR11 = 04h
;   AX=1018h/1019h PEL    1 AX=1018h BL=0Fh: 3C6h = 0Fh, 2 AX=1019h returns BL = 0Fh, 4 BL=FFh back
;   AX=1100h/1101h fonts  mode 03h: 1 AX=1100h (ES:BP glyph, CX=1, DX=41h, BL=0, BH=16): plane 2 at
;                         41h * 32 holds the glyph, 2 AX=1101h BL=0: 'A' there is the glyph of the
;                         8x14 table of AX=1130h BH=2 (CX bytes; this BIOS has no 8x14 font and gives
;                         the 8x16 one, the known WARN of the font tests; 'A' is overwritten with AAh
;                         first, so a call that does nothing fails), 4 AX=1102h: the 8x8 glyph of
;                         AX=1130h BH=3, 8 AX=1104h: the 8x16 glyph of BH=6, 10h AX=1110h (8x8 user
;                         glyph): in plane 2, 20h and recalculated: BDA 485h = 8, 484h = 49, CR09 = 7,
;                         40h AX=1103h: SR03 = the block specifier BL (05h, then 00h)
;   AH=12h BL=20h         WARN 1 INT 05h (cleared first) does not point into the video BIOS image:
;                         its linear address must lie above C0000h (the 55AAh signature) and below
;                         C0000h + 512 * the size byte at C000:0002h. The INT 10h vector is not
;                         used: VALIDATE's own /V hook (#381) or a resident program (#417) may own it

bios_gaps:
        mov ax,4
        int 0x10
        TB C_CGA,'AH=0B CGA background, border, palette'
        call tdots
        mov ax,0x0B00                   ; palette 0 (intensity of the mode set kept)
        mov bx,0x0100
        int 0x10
        mov si,cgap0
        call ar13
        je .a1
        FAILB 1
.a1:    call rd466
        test al,0x20
        jz .a2
        FAILB 2
.a2:    mov ax,0x0B00                   ; palette 1
        mov bx,0x0101
        int 0x10
        mov si,cgap1
        call ar13
        jne .a3
        call rd466
        test al,0x20
        jnz .a4
.a3:    FAILB 4
.a4:    mov ax,0x0B00                   ; background blue, BL bit 4 = 0: intensity off
        mov bx,0x0001
        int 0x10
        mov ax,0x0004                   ; AR00
        call readreg
        cmp al,0x01
        je .a5
        FAILB 8
.a5:    mov ax,0x1104                   ; AR11 overscan
        call readreg
        cmp al,0x01
        je .a6
        FAILB 0x10
.a6:    call rd466
        and al,0x3F
        cmp al,0x21
        jne .a7
        mov si,cgap1n
        call ar13
        je .a8
.a7:    FAILB 0x20
.a8:    mov ax,3
        int 0x10
        mov ax,0x0B00
        mov bx,0x0004
        int 0x10
        mov ax,0x1104
        call readreg
        cmp al,0x04
        je .a9
        FAILB 0x40
.a9:    mov ax,3
        int 0x10
        call tend
        TB C_VGA,'AX=1018/1019 PEL mask'
        call tdots
        mov ax,0x1018
        mov bl,0x0F
        int 0x10
        mov dx,0x3C6
        in al,dx
        cmp al,0x0F
        je .p1
        FAILB 1
.p1:    mov ax,0x1019
        xor bx,bx
        int 0x10
        cmp bl,0x0F
        je .p2
        FAILB 2
.p2:    mov ax,0x1018
        mov bl,0xFF
        int 0x10
        mov dx,0x3C6
        in al,dx
        cmp al,0xFF
        je .p3
        FAILB 4
.p3:    call tend
        TB C_EGA,'AX=1100-1104, 1110 text fonts'
        call tdots
        mov ax,3
        int 0x10
        mov bp,g16                      ; ES:BP = our glyph
        call ld1
        mov si,g16
        mov cx,16
        call pl2cmp
        je .f1
        FAILB 1
.f1:    mov bp,aa16                     ; 'A' = AAh, then the ROM 8x14 font into block 0
        call ld1
        mov ax,0x1101
        xor bl,bl
        int 0x10
        mov bh,6                        ; no 8x14 font (known): AX=1130h BH=2 gives the 8x16 table
        call fptr
        push dx                         ; (not in [tmpd]: fptr uses it)
        push ax
        mov bh,2
        call fptr
        pop bx
        pop si
        mov cx,14
        cmp ax,bx
        jne .f1b
        cmp dx,si
        jne .f1b
        mov cx,16
.f1b:   mov bh,2
        call romglyph
        je .f2
        FAILB 2
.f2:    mov bp,aa16                     ; AX=1102h: the 8x8 font
        call ld1
        mov ax,0x1102
        xor bl,bl
        int 0x10
        mov bh,3
        mov cx,8
        call romglyph
        je .f3
        FAILB 4
.f3:    mov bp,aa16                     ; AX=1104h: the 8x16 font
        call ld1
        mov ax,0x1104
        xor bl,bl
        int 0x10
        mov bh,6
        mov cx,16
        call romglyph
        je .f4
        FAILB 8
.f4:    push cs                         ; AX=1110h: a user 8x8 glyph with recalculation
        pop es
        mov bp,g8
        mov ax,0x1110
        mov bx,0x0800
        mov cx,1
        mov dx,0x41
        int 0x10
        mov si,g8
        mov cx,8
        call pl2cmp
        je .f5
        FAILB 0x10
.f5:    push es
        xor ax,ax
        mov es,ax
        mov ax,[es:0x484]               ; 484h rows - 1, 485h height
        pop es
        cmp ax,0x0831                   ; 400 lines / 8 = 50 rows
        jne .f6
        RC 9
        and al,0x1F
        cmp al,7
        je .f7
.f6:    FAILB 0x20
.f7:    mov ax,3
        int 0x10
        mov ax,0x1103                   ; AX=1103h: block specifier into SR03
        mov bl,0x05
        int 0x10
        RS 3
        cmp al,0x05
        jne .f8
        mov ax,0x1103
        xor bl,bl
        int 0x10
        RS 3
        or al,al
        jz .f9
.f8:    FAILB 0x40
.f9:    mov ax,3
        int 0x10
        call tend
        TB C_EGA,'AH=12 BL=20 alternate print screen'
        call tdots
        push es
        xor ax,ax
        mov es,ax
        mov eax,[es:0x14]               ; INT 05h, cleared for the test
        mov [tmpd],eax
        mov dword [es:0x14],0
        mov ah,0x12
        mov bl,0x20
        int 0x10
        xor ax,ax                       ; ES = 0 again for the vector reads
        mov es,ax
        movzx eax,word [es:0x16]        ; INT 05h as a linear address: a routine in the video BIOS
        shl eax,4                       ; image, above its 55AAh signature at C0000h and below C0000h
        movzx edx,word [es:0x14]        ; + 512 * the size byte at C000:0002h (the option ROM
        add eax,edx                     ; header). Not the segment of the INT 10h vector: VALIDATE's
        sub eax,0xC0000                 ; /V hook (#381) or a resident program (#417) may own it
        jbe .r1                         ; at or below C0000h
        push fs
        mov dx,0xC000
        mov fs,dx
        movzx edx,byte [fs:2]           ; the image size in 512-byte units
        pop fs
        shl edx,9
        cmp eax,edx
        jb .r2
.r1:    PS 'not implemented (IBM sets INT 05h)'  ; (a reference-ROM remark removed in the split)
        WARNB 1
.r2:    mov eax,[tmpd]
        mov [es:0x14],eax
        pop es
        call tend
        ret

; BH = AX=1130h font, CX = its bytes per character (AX=1130h returns the current height in CX, not
; the font's): 'A' in plane 2 (block 0) must be its glyph -> ZF

romglyph:
        mov [tmpw],cx
        call fptr                       ; DX:AX table
        mov cx,[tmpw]
        push ds
        mov ds,dx
        imul si,cx,0x41
        add si,ax
        mov di,palbuf2
        push cs
        pop es
        rep movsb
        pop ds
        mov si,palbuf2
        mov cx,[tmpw]
        call pl2cmp
        ret

; AX=1100h: one glyph (ES:BP, 16 bytes) for 'A' in block 0

ld1:    push cs
        pop es
        mov ax,0x1100
        mov bx,0x1000
        mov cx,1
        mov dx,0x41
        int 0x10
        ret

; BDA 466h (CGA palette register value) -> AL

rd466:  push es
        xor ax,ax
        mov es,ax
        mov al,[es:0x466]
        pop es
        ret

; AR01-AR03 against the 3 bytes at SI -> ZF

ar13:   mov ah,1
.l:     mov al,4
        push ax
        call readreg
        mov bl,al
        pop ax
        cmp bl,[si]
        jne .x
        inc si
        inc ah
        cmp ah,4
        jb .l
.x:     ret

; plane 2 at 41h * 32 (the font of 'A' in block 0) against CX bytes at SI -> ZF

pl2cmp: push es
        mov dx,0x3C4
        mov ax,0x0402
        out dx,ax
        mov ax,0x0704
        out dx,ax
        mov dx,0x3CE
        mov ax,0x0204
        out dx,ax
        mov ax,0x0005
        out dx,ax
        mov ax,0x0406
        out dx,ax
        mov ax,0xA000
        mov es,ax
        mov di,0x41*32
        repe cmpsb
        pushf
        mov dx,0x3C4                    ; back to text mode access
        mov ax,0x0302
        out dx,ax
        mov ax,0x0304
        out dx,ax
        mov dx,0x3CE
        mov ax,0x0004
        out dx,ax
        mov ax,0x1005
        out dx,ax
        mov ax,0x0E06
        out dx,ax
        popf
        pop es
        ret

cgap0   db 0x12,0x14,0x16
cgap1   db 0x13,0x15,0x17
cgap1n  db 0x03,0x05,0x07
aa16    times 16 db 0xAA

; AL = page, CX = its start (IBM page size): 40:62 and 40:4E must say so (FAILB 2), and the start in
; CR0C/CR0D must equal 40:4E (halved in word mode; FAILB 1).

pgchk:  push es
        push ax
        xor ax,ax
        mov es,ax
        pop ax
        cmp al,[es:0x462]
        jne .bd
        cmp cx,[es:0x44E]
        je .bk
.bd:    FAILB 2
.bk:
        mov bl,[es:0x462]
        mov cx,[es:0x44E]
        pop es
        mov [tmpw],cx
        RC 0x0C
        mov ah,al
        push ax
        RC 0x0D
        pop dx
        mov dl,al                       ; DX = start register
        RC 0x17
        mov cx,[tmpw]
        test al,0x40
        jnz .b
        shr cx,1                        ; word mode
.b:     cmp dx,cx
        je .ok
        FAILB 1
        PS ' start='
        mov ax,dx
        call phex4
        PS '('
        mov ax,cx
        call phex4
        PS ')'
.ok:    ret

; fill text rows with 'A'+row

tfill:  push es
        mov ax,0xB800
        mov es,ax
        xor di,di
        mov dl,0
.r:     mov cx,80
        mov al,'A'
        add al,dl
        mov ah,7
        rep stosw
        inc dl
        cmp dl,25
        jb .r
        pop es
        ret

tget:   ; DH row DL col -> AX char/attr
        push es
        push bx
        mov ax,0xB800
        mov es,ax
        movzx bx,dh
        imul bx,bx,80
        movzx ax,dl
        add bx,ax
        shl bx,1
        mov ax,[es:bx]
        pop bx
        pop es
        ret

texp:   ; DX pos, BX expected
        call tget
        cmp ax,bx
        je .ok
        FAILB 1
        PS ' @'
        mov ax,dx
        call phex4
.ok:    ret

; More VGA BIOS functions, after bios_tests. Expected values from the IBM PC AT and PS/2 BIOS interface
; (IBM PS/2 Technical Reference, INT 10h): string output, CGA graphics scroll layout, XOR characters,
; the font functions AX=1120h-1124h and the video save pointer table at 0040:00A8.
;   AH=13h write string        1 AL=0 characters and attribute BL (CR, LF, BS act as in AH=0Eh, BEL is
;                              not written), 2 AL=0 left the cursor moved, 4 AL=1 cursor not after the
;                              string, 8 AL=2/AL=3 attributes not taken from the string (a control
;                              character has no attribute byte there, as in the IBM BIOS), 10h wrap at the
;                              line end, 20h the last line not scrolled up at the end of the screen,
;                              40h page 1: not written there, its cursor not moved, or page 0 touched,
;                              80h mode 12h: the character does not read back with AH=08h
;   CGA scroll 04h/06h         every byte of B800 (even lines at 0000h, odd at 2000h, 80 bytes a line,
;                              8 lines a row; 2 bytes a column in 04h, 1 in 06h) after AH=06h/07h, full
;                              screen and windows, fill = BH: 1 mode 04h AH=06h full, 2 04h AH=07h
;                              window, 4 06h AH=06h window, 8 06h AH=07h AL=0 full screen
;   AH=09h/0Ah graphics XOR    per mode 04h, 06h, 0Dh, 12h: the glyph of AX=1130h written with AH=09h
;                              (pixels by AH=0Dh: colour where the font bit is set, 0 elsewhere), the
;                              same with BL bit 7 set leaves the cell 0 (XOR), AH=0Ah writes the
;                              glyph too: fail bits 1, 2, 4, 8 (one per mode)
;   AX=1120h-1124h fonts       1 1120h: INT 1Fh vector (put back as found after the check, #420),
;                              2 1121h: INT 43h, BDA 485h height, 484h rows-1
;                              for BL=1-3 (14, 25, 43 rows), 4 BL=0 rows from DL, 8 1122h/1123h/1124h:
;                              INT 43h = the 8x14/8x8/8x16 table of AX=1130h, height 14/8/16 and 25
;                              rows; WARN 01: 1122h gives height 16 with the 8x16 table (no 8x14 font)
;   Video save pointer table   a copy of the table with: 1 a dynamic save area that the mode set fills
;                              with AR00-0Fh and the overscan (AR11h) of the mode, 2 an alphanumeric
;                              character set override (2 user glyphs of 16 lines, mode 03h at 400 lines;
;                              the BIOS skips 14-line alphanumeric overrides in 400-line modes, they are
;                              for 350 lines) loaded into plane 2, 4 its character height in BDA 485h,
;                              8 a graphics character
;                              set override (mode 12h): INT 43h = the user table, 10h its height and
;                              rows in BDA 485h/484h. The original pointer is put back

bios_more:
        call t13
        call tcgas
        call txor
        call tfont
        call tsave
        mov ax,3
        int 0x10
        ret

; ---------------------------------------------------------------- AH=13h

t13:    mov ax,3
        int 0x10
        TB C_CGA,'AH=13h write string'
        call tdots
        call tfill
        mov ah,2                        ; cursor at (5,10)
        xor bh,bh
        mov dx,0x050A
        int 0x10
        mov ax,0x1300                   ; AL=0: BL attribute, cursor not moved
        mov bx,0x001E
        mov cx,s13a_n
        mov dx,0x050A
        mov bp,s13a
        int 0x10
        mov si,e13a
        call texps
        jz .a1
        FAILB 1
.a1:    mov ah,3
        xor bh,bh
        int 0x10
        cmp dx,0x050A
        je .a2
        FAILB 2
.a2:    mov ax,0x1301                   ; AL=1: cursor after the string
        mov bx,0x001E
        mov cx,s13a_n
        mov dx,0x050A
        mov bp,s13a
        int 0x10
        mov ah,3
        xor bh,bh
        int 0x10
        cmp dx,0x0603
        je .a3
        FAILB 4
.a3:    call tfill                      ; AL=2 and AL=3: character, attribute pairs
        mov ax,0x1302
        xor bx,bx
        mov cx,3
        mov dx,0x0A05
        mov bp,s13b
        int 0x10
        mov ax,0x1303
        xor bx,bx
        mov cx,3
        mov dx,0x0B05
        mov bp,s13b
        int 0x10
        mov si,e13b
        call texps
        jz .a4
        FAILB 8
.a4:    mov ax,0x1301                   ; wrap at the line end
        mov bx,0x0007
        mov cx,4
        mov dx,0x034E
        mov bp,s13c
        int 0x10
        mov si,e13c
        call texps
        jz .a5
        FAILB 0x10
.a5:    call tfill                      ; the end of the screen: the screen scrolls up one line
        mov ax,0x1301
        mov bx,0x0007
        mov cx,2
        mov dx,0x184F
        mov bp,s13d
        int 0x10
        mov si,e13d
        call texps
        jz .a6
        FAILB 0x20
.a6:    call tfill                      ; page 1
        push es
        mov ax,0xB800
        mov es,ax
        mov di,0x1000
        mov ax,0x0720
        mov cx,2000
        rep stosw
        pop es
        mov ax,0x1301
        mov bx,0x0170
        mov cx,2
        mov dx,0x0203
        mov bp,s13e
        int 0x10
        push es
        mov ax,0xB800
        mov es,ax
        cmp word [es:0x1000+(2*80+3)*2],0x7050
        jne .a7
        cmp word [es:0x1000+(2*80+4)*2],0x7047
        jne .a7
        pop es
        push es
        xor ax,ax
        mov es,ax
        cmp word [es:0x452],0x0205      ; page 1 cursor
        pop es
        jne .a7
        mov dx,0x0203                   ; page 0 not touched
        mov bx,0x0743
        call texp1
        jz .a8
.a7:    FAILB 0x40
.a8:    mov ax,0x12                     ; graphics
        int 0x10
        mov ax,0x1301
        mov bx,0x000E
        mov cx,1
        mov dx,0x0304
        mov bp,s13f
        int 0x10
        mov ah,2
        xor bh,bh
        mov dx,0x0304
        int 0x10
        mov ah,8
        xor bh,bh
        int 0x10
        cmp al,'Q'
        je .a9
        FAILB 0x80
.a9:    mov ax,3
        int 0x10
        call tend
        ret

; SI = list of (row, column, char, attr) ended by FFh; ZF=1 when all cells match

texps:  lodsb
        cmp al,0xFF
        je .ok
        mov dh,al
        lodsb
        mov dl,al
        lodsw
        mov bx,ax
        call texp1
        jz texps
        ret
.ok:    xor al,al
        ret

texp1:  call tget                       ; DX position, BX expected; ZF=1 when equal
        cmp ax,bx
        ret

s13a    db 'AB',13,'C',10,'D',8,'E',7,'F'
s13a_n  equ $-s13a
e13a    db 5,10,'A',0x1E, 5,11,'B',0x1E, 5,0,'C',0x1E, 6,1,'E',0x1E, 6,2,'F',0x1E, 6,3,'G',7, 0xFF
s13b    db 'X',0x1F,13,'Y',0x2E          ; control characters carry no attribute byte (IBM)
e13b    db 10,5,'X',0x1F, 10,0,'Y',0x2E, 11,5,'X',0x1F, 11,0,'Y',0x2E, 0xFF
s13c    db 'WXYZ'
e13c    db 3,78,'W',7, 3,79,'X',7, 4,0,'Y',7, 4,1,'Z',7, 0xFF
s13d    db 'PQ'
e13d    db 23,79,'P',7, 24,0,'Q',7, 23,0,'Y',7, 0,0,'B',7, 0xFF
s13e    db 'PG'
s13f    db 'Q'

; ---------------------------------------------------------------- CGA graphics scroll

tcgas:  TB C_CGA,'AH=06/07 CGA graphics scroll 04h/06h'
        call tdots
        mov si,cgatab
.n:     cmp word [si],0
        je .e
        push si
        mov ax,[si+20]                  ; mode
        int 0x10
        call cgafill
        pop si
        push si
        mov ax,[si]
        mov bx,[si+2]
        mov cx,[si+4]
        mov dx,[si+6]
        int 0x10
        pop si
        push si
        call cgachk
        pop si
        jz .ok
        mov al,[si+19]
        xor ah,ah
        or [fails],ax
.ok:    add si,22
        jmp .n
.e:     call tend
        ret

; B800 line y (0-199), byte x (0-79): (y & 1) * 2000h + (y >> 1) * 80 + x; Q(x, y) = (7x + 13y) mod 256

cgafill:
        push es
        mov ax,0xB800
        mov es,ax
        xor dx,dx
.y:     xor cx,cx
.x:     call cgaadr
        mov al,cl
        imul ax,ax,7
        mov bl,dl
        imul bx,bx,13
        add al,bl
        mov [es:di],al
        inc cx
        cmp cx,80
        jb .x
        inc dx
        cmp dx,200
        jb .y
        pop es
        ret

cgaadr: mov di,dx                       ; CX = x, DX = y -> DI
        shr di,1
        imul di,di,80
        add di,cx
        test dl,1
        jz .r
        add di,0x2000
.r:     ret

; SI = case: +8 c0, +10 c1, +12 r0, +14 r1 (character cells), +16 shift (rows, + up, - down, 99 clear),
; +3 fill (BH), +18 bytes per column, +19 fail bit, +20 mode. ZF=1 when every byte is as expected.

cgachk: push es
        push bp
        mov ax,0xB800
        mov es,ax
        xor dx,dx                       ; y
.y:     mov bp,dx                       ; BP = character row
        shr bp,3
        xor cx,cx                       ; x (byte)
.x:     push dx
        mov ax,cx                       ; character column of the byte
        cmp byte [si+18],2
        jne .c1
        shr ax,1
.c1:    cmp ax,[si+8]
        jb .q
        cmp ax,[si+10]
        ja .q
        cmp bp,[si+12]
        jb .q
        cmp bp,[si+14]
        ja .q
        mov ax,[si+16]
        or ax,ax
        js .dn
        mov bx,[si+14]
        sub bx,ax
        cmp bp,bx
        jg .fl
        shl ax,3
        add dx,ax
        jmp .q
.dn:    neg ax
        mov bx,[si+12]
        add bx,ax
        cmp bp,bx
        jl .fl
        shl ax,3
        sub dx,ax
.q:     mov al,cl                       ; Q(x, source line)
        imul ax,ax,7
        mov bl,dl
        imul bx,bx,13
        add al,bl
        jmp .k
.fl:    mov al,[si+3]
.k:     pop dx
        push ax
        call cgaadr
        pop ax
        cmp al,[es:di]
        jne .x0
        inc cx
        cmp cx,80
        jb .x
        inc dx
        cmp dx,200
        jb .y
        xor ax,ax
.x0:    pop bp
        pop es
        ret

cgatab: ;   AX      BX      CX      DX      c0  c1  r0  r1  shift / bytes per column, bit / mode
        dw 0x0601, 0x5500, 0x0000, 0x1827, 0,  39, 0,  24, 1
        db 2, 1
        dw 0x04
        dw 0x0702, 0xAA00, 0x0305, 0x0A14, 5,  20, 3,  10, -2
        db 2, 2
        dw 0x04
        dw 0x0603, 0xFF00, 0x020A, 0x0C32, 10, 50, 2,  12, 3
        db 1, 4
        dw 0x06
        dw 0x0700, 0x0000, 0x0000, 0x184F, 0,  79, 0,  24, 99
        db 1, 8
        dw 0x06
        dw 0

; ---------------------------------------------------------------- AH=09h/0Ah XOR in graphics modes

txor:   TB C_CGA,'AH=09/0A graphics glyph and XOR'
        call tdots
        mov si,xortab
.m:     cmp byte [si],0
        je .e
        push si
        mov ah,[si+1]
        mov [tmpb],ah                   ; colour
        mov al,[si]
        xor ah,ah
        int 0x10
        push es
        xor ax,ax
        mov es,ax
        movzx ax,byte [es:0x485]
        pop es
        mov [tmpb2],al                  ; character height
        mov [xh],ax
        mov bh,3                        ; 8x8 font, or 8x16 for 16-line modes
        cmp al,16
        jne .f
        mov bh,6
.f:     push es
        push bp
        mov ax,0x1130
        int 0x10
        mov [xfont],bp
        mov [xfont+2],es
        pop bp
        pop es
        mov dx,0x0202                   ; AH=09h 'M' at row 2, column 2
        mov al,'M'
        mov ah,0x09
        call xwrite
        call xcheck                     ; ZF=1: the glyph is there
        jnz .bad
        or byte [tmpb],0x80             ; the same with XOR: cell 0
        mov dx,0x0202
        mov al,'M'
        mov ah,0x09
        call xwrite
        and byte [tmpb],0x7F
        mov dx,0x0202
        mov al,0                        ; glyph of char 0: empty
        call xcheckc
        jnz .bad
        mov dx,0x0204                   ; AH=0Ah at column 4
        mov al,'M'
        mov ah,0x0A
        call xwrite
        mov dx,0x0204
        mov al,'M'
        call xcheckc
        jz .ok
.bad:   pop si
        push si
        mov al,[si+2]                   ; the mode's fail bit
        xor ah,ah
        or [fails],ax
.ok:    pop si
        add si,3
        jmp .m
.e:     call tend
        ret

; AH=09h/0Ah: AH function, AL char at DX, colour [tmpb], count 1

xwrite: push ax
        mov ah,2
        xor bh,bh
        int 0x10
        pop ax
        mov bl,[tmpb]
        xor bh,bh
        mov cx,1
        int 0x10
        ret

; pixels of the cell at row 2, column 2 against the glyph of 'M': ZF=1 when equal

xcheck: mov dx,0x0202
        mov al,'M'
; AL = char, DX = cell: every pixel (AH=0Dh) is the colour [tmpb] where the glyph bit is set, else 0

xcheckc:
        push es
        movzx si,al
        movzx ax,byte [tmpb2]
        imul si,ax
        les bx,[xfont]
        add bx,si                       ; ES:BX = glyph
        movzx cx,dh
        imul cx,ax                      ; first line of the cell
        mov [xy0],cx
        movzx cx,dl
        shl cx,3
        mov [xx0],cx
        xor si,si                       ; line in the cell
.l:     mov ah,[es:bx+si]
        mov [xbits],ah
        xor di,di
.p:     push bx
        mov cx,[xx0]
        add cx,di
        mov dx,[xy0]
        add dx,si
        mov ah,0x0D
        xor bh,bh
        push es
        int 0x10
        pop es
        pop bx
        xor ah,ah
        shl byte [xbits],1
        jnc .z
        mov ah,[tmpb]
        and ah,0x7F
.z:     cmp al,ah
        jne .x
        inc di
        cmp di,8
        jb .p
        inc si
        cmp si,[xh]
        jb .l
        xor ax,ax
.x:     pop es
        ret

xortab: db 0x04,3,1, 0x06,1,2, 0x0D,0x0C,4, 0x12,0x0E,8, 0
i1fsave: dd 0                          ; tfont: the INT 1Fh vector as found (#420)

; ---------------------------------------------------------------- AX=1120h-1124h

tfont:  TB C_EGA,'AX=1120-1124 graphics fonts'
        call tdots
        mov ax,0x12
        int 0x10
        push es
        xor ax,ax
        mov es,ax
        mov eax,[es:0x7C]               ; INT 1Fh as found: put back after the check (#420; a mode
        mov [i1fsave],eax               ; set does not reset INT 1Fh, and fntuser is freed at exit)
        pop es
        push es                         ; 1120h: INT 1Fh = ES:BP
        push bp
        mov bp,fntuser
        mov ax,0x1120
        int 0x10
        pop bp
        pop es
        push es
        xor ax,ax
        mov es,ax
        mov ax,[es:0x7C]
        mov dx,[es:0x7E]
        mov ebx,[i1fsave]               ; INT 1Fh back
        mov [es:0x7C],ebx
        pop es
        cmp ax,fntuser
        jne .f1
        mov ax,ds
        cmp dx,ax
        je .b
.f1:    FAILB 1
.b:     mov si,f21tab                   ; 1121h BL=1-3
.b1:    lodsw                           ; AL = BL, AH = rows
        or al,al
        jz .c
        push ax
        mov bl,al
        mov cx,8
        mov bp,fntuser
        mov ax,0x1121
        int 0x10
        pop ax
        call f43chk
        jz .b1
        FAILB 2
        jmp .b1
.c:     mov bl,0                        ; BL=0: rows from DL
        mov dl,20
        mov cx,8
        mov bp,fntuser
        mov ax,0x1121
        int 0x10
        mov ax,0x1400
        call f43chk
        jz .d
        FAILB 4
.d:     mov si,f2xtab                   ; 1122h, 1123h, 1124h with BL=2 (25 rows)
.d1:    lodsw                           ; AL = function, AH = AX=1130h BH
        or al,al
        jz .e
        mov [tmpw],ax
        lodsb
        mov [xh],al                     ; the height of that ROM font (IBM: 14, 8, 16)
        push es
        push bp
        mov bh,ah
        mov ax,0x1130
        int 0x10
        mov [xfont],bp
        mov [xfont+2],es
        pop bp
        pop es
        mov al,[tmpw]
        mov ah,0x11
        mov bl,2
        int 0x10
        push es
        xor ax,ax
        mov es,ax
        mov ax,[es:0x10C]
        mov dx,[es:0x10E]
        mov bl,[es:0x485]
        mov bh,[es:0x484]
        pop es
        cmp ax,[xfont]
        jne .d2
        cmp dx,[xfont+2]
        jne .d2
        cmp bh,24
        jne .d2
        cmp bl,[xh]
        je .d1
        cmp byte [tmpw],0x22            ; 1122h with the 8x16 table: the known missing 8x14 font
        jne .d2
        cmp bl,16
        jne .d2
        WARNB 1
        jmp .d1
.d2:    FAILB 8
        jmp .d1
.e:     mov ax,3
        int 0x10
        call tend
        ret

; AH = rows expected: INT 43h = DS:fntuser, BDA 485h = 8, 484h = rows - 1. ZF=1 when so.

f43chk: push es
        push ax
        xor ax,ax
        mov es,ax
        pop ax
        cmp word [es:0x10C],fntuser
        jne .r
        mov dx,ds
        cmp [es:0x10E],dx
        jne .r
        cmp byte [es:0x485],8
        jne .r
        dec ah
        cmp [es:0x484],ah
.r:     pop es
        ret

f21tab: db 1,14, 2,25, 3,43, 0,0

f2xtab: db 0x22,2,14, 0x23,3,8, 0x24,6,16, 0,0

; ---------------------------------------------------------------- video save pointer table

tsave:  TB C_EGA,'Video save pointer table 0040:00A8'
        call tdots
        push es
        xor ax,ax
        mov es,ax
        mov eax,[es:0x4A8]
        mov [svold],eax
        push ds
        lds si,[es:0x4A8]               ; copy the 7 pointers
        mov di,svtab
        push cs
        pop es
        mov cx,14
        rep movsw
        pop ds
        mov word [svtab+4],svdyn        ; 1: dynamic save area
        mov [svtab+6],ds
        mov word [svtab+8],svalpha      ; 2: alphanumeric character set override
        mov [svtab+10],ds
        mov word [svtab+12],svgfx       ; 3: graphics character set override
        mov [svtab+14],ds
        mov [svalpha+8],ds              ; segment of the user glyphs
        mov [svgfx+5],ds
        mov di,svdyn
        mov cx,128
        xor ax,ax
        rep stosw
        xor ax,ax
        mov es,ax
        mov word [es:0x4A8],svtab
        mov [es:0x4AA],ds
        pop es
        mov ax,3
        int 0x10
        mov si,svdyn                    ; palette registers and overscan of mode 03h
        mov di,palbuf2
        mov cx,16
        xor bl,bl
.p:     push cx
        mov ax,0x1007
        int 0x10
        pop cx
        mov [di],bh
        inc di
        inc bl
        loop .p
        mov ax,0x1008
        int 0x10
        mov [di],bh
        mov si,svdyn
        mov di,palbuf2
        mov cx,17
        repe cmpsb
        je .s1
        FAILB 1
.s1:    push es                         ; plane 2: the user glyph of 'A' (char 41h, 32 bytes each)
        mov dx,0x3C4
        mov ax,0x0402
        out dx,ax
        mov ax,0x0704
        out dx,ax
        mov dx,0x3CE
        mov ax,0x0204
        out dx,ax
        mov ax,0x0005
        out dx,ax
        mov ax,0x0406
        out dx,ax
        mov ax,0xA000
        mov es,ax
        mov si,svglyph
        mov di,0x41*32
        mov cx,16
        repe cmpsb
        mov dx,0x3C4                    ; back to text mode access
        mov ax,0x0302
        out dx,ax
        mov ax,0x0304
        out dx,ax
        mov dx,0x3CE
        mov ax,0x0004
        out dx,ax
        mov ax,0x1005
        out dx,ax
        mov ax,0x0E06
        out dx,ax
        pop es
        je .s2
        FAILB 2
.s2:    push es
        xor ax,ax
        mov es,ax
        cmp byte [es:0x485],16
        pop es
        je .s3
        FAILB 4
.s3:    mov ax,0x12
        int 0x10
        push es
        xor ax,ax
        mov es,ax
        cmp word [es:0x10C],svglyph
        jne .s4
        mov ax,ds
        cmp [es:0x10E],ax
        je .s5
.s4:    FAILB 8
.s5:    cmp byte [es:0x485],16
        jne .s6
        cmp byte [es:0x484],29
        je .s7
.s6:    FAILB 0x10
.s7:    mov eax,[svold]                 ; the original table back
        mov [es:0x4A8],eax
        pop es
        mov ax,3
        int 0x10
        call tend
        ret

svold   dd 0
svtab   times 14 dw 0
svdyn   times 256 db 0
; alphanumeric override: bytes per char, block, count, first char, font (far), rows (FFh: from the
; table), modes (FFh ends the list)
svalpha db 16, 0
        dw 2, 0x41
        dw svglyph, 0
        db 0xFF, 0x03, 0xFF
; graphics override: rows, bytes per char, font (far), modes
svgfx   db 30
        dw 16
        dw svglyph, 0
        db 0x12, 0xFF
svglyph db 0x81,0x42,0x24,0x18,0x18,0x24,0x42,0x81,0xFF,0x00,0xFF,0x00,0x3C,0x3C,0x00,0x7E
        db 0x7E,0x00,0x3C,0x3C,0x00,0xFF,0x00,0xFF,0x81,0x42,0x24,0x18,0x18,0x24,0x42,0x81
fntuser times 8 db 0x55
xfont   dd 0
xx0     dw 0
xy0     dw 0
xh      dw 0
xbits   db 0

; AH=06/07 scroll up/down, whole screen and a window. Fail bit 1: a character/attribute at a checked
; position differs (blank lines must carry the fill attribute).

scroll_test:
        mov ax,3
        int 0x10
        TB C_CGA,'AH=06/07 scroll full and window'
        call tdots
        call tfill
        mov ax,0x0601
        mov bh,0x1E
        xor cx,cx
        mov dx,0x184F
        int 0x10
        mov dx,0x0000
        mov bx,0x0742
        call texp
        mov dx,0x174F
        mov bx,0x0759
        call texp
        mov dx,0x1800
        mov bx,0x1E20
        call texp
        mov ax,0x0701
        mov bh,0x07
        xor cx,cx
        mov dx,0x184F
        int 0x10
        mov dx,0x0000
        mov bx,0x0720
        call texp
        mov dx,0x0105
        mov bx,0x0742
        call texp
        call tfill
        mov ax,0x0602
        mov bh,0x70
        mov cx,0x0505
        mov dx,0x0A0A
        int 0x10
        mov dx,0x0505
        mov bx,0x0748
        call texp
        mov dx,0x0504
        mov bx,0x0746
        call texp
        mov dx,0x090A
        mov bx,0x7020
        call texp
        mov dx,0x0B05
        mov bx,0x074C
        call texp
        call tend
        ret

; AH=08/09/0A/0E in text modes 01h and 03h. Fail bits: 1 AH=09 char+attribute or count,
; 2 AH=0A keeps the attribute, 4 AH=0Eh teletype position. Graphics modes 04h, 0Dh, 12h, 13h:
; AH=09 then AH=08 must read the same character back (fail 1).

textio: mov byte [tmpb],1
.m:     mov al,[tmpb]
        call modecat
        TBK 'AH=08/09/0A/0E text I/O mode '
        mov al,[tmpb]
        call phex2
        call flush
        movzx ax,byte [tmpb]
        int 0x10
        call tdots
        mov ah,2
        xor bh,bh
        mov dx,0x0203
        int 0x10
        mov ax,0x0951
        mov bx,0x001E
        mov cx,3
        int 0x10
        mov dx,0x0205
        call rdch
        cmp ax,0x1E51
        je .a
        FAILB 1
.a:     mov dx,0x0206
        call rdch
        cmp ax,0x0720
        je .b
        FAILB 1
.b:     mov ah,2
        xor bh,bh
        mov dx,0x0206
        int 0x10
        mov ax,0x0A52
        xor bh,bh
        mov cx,1
        int 0x10
        mov dx,0x0206
        call rdch
        cmp ax,0x0752
        je .c
        FAILB 2
.c:     mov ah,2
        xor bh,bh
        mov dx,0x0300
        int 0x10
        mov ax,0x0E5A
        xor bx,bx
        int 0x10
        mov ah,3
        xor bh,bh
        int 0x10
        cmp dx,0x0301
        je .d
        FAILB 4
.d:     mov dx,0x0300
        call rdch
        cmp al,'Z'
        je .e
        FAILB 4
.e:     call tend
        add byte [tmpb],2
        cmp byte [tmpb],5
        jb .m
        ; graphics modes: write char, read back via font match
        mov si,gtmodes
.g:     lodsb
        or al,al
        jz .gd
        mov [tmpb],al
        push si
        call modecat
        TBK 'AH=09/08 graphics char mode '
        mov al,[tmpb]
        call phex2
        call flush
        movzx ax,byte [tmpb]
        int 0x10
        call tdots
        mov ah,2
        xor bh,bh
        mov dx,0x0101
        int 0x10
        mov ax,0x0941
        mov bx,0x0003
        mov cx,1
        int 0x10
        mov dx,0x0101
        call rdch
        cmp al,'A'
        je .g1
        FAILB 1
.g1:    call tend
        pop si
        jmp .g
.gd:    ret
gtmodes db 4,0x0D,0x12,0x13,0

rdch:   mov ah,2
        xor bh,bh
        int 0x10
        mov ah,8
        xor bh,bh
        int 0x10
        ret

; ---- pixels: mode, colours, maxx, maxy

pxtab:  db 4,4
        dw 319,199
        db 6,2
        dw 639,199
        db 0x0D,16
        dw 319,199
        db 0x0E,16
        dw 639,199
        db 0x10,16
        dw 639,349
        db 0x11,2
        dw 639,479
        db 0x12,16
        dw 639,479
        db 0x13,0
        dw 319,199
        db 0xFF

; AH=0C/0D in modes 04h, 06h, 0Dh, 0Eh, 10h, 11h, 12h, 13h at corners and inner points.
; Fail bits: 1 read back differs, 2 XOR write (colour bit 7) did not clear the pixel,
; 4 mode 13h pixel not at A000:y*320+x.

pixels: mov si,pxtab
.m:     cmp byte [si],0xFF
        je .d
        mov [ent],si
        mov al,[si]
        call modecat
        TBK 'AH=0C/0D pixels mode '
        mov si,[ent]
        mov al,[si]
        call phex2
        call flush
        mov si,[ent]
        movzx ax,byte [si]
        int 0x10
        call tdots
        mov word [vi],0
.p:     cmp word [vi],6
        jae .x
        call pxy
        call pcol
        mov [tmpb],al
        mov ah,0x0C
        xor bh,bh
        int 0x10
        call pxy
        mov ah,0x0D
        xor bh,bh
        int 0x10
        cmp al,[tmpb]
        je .n
        FAILB 1
.n:     inc word [vi]
        jmp .p
.x:     mov si,[ent]
        cmp byte [si+1],0
        je .m13
        mov word [vi],2                 ; XOR the same colour onto point 2 -> 0
        call pcol
        or al,0x80
        push ax
        call pxy
        pop ax
        mov ah,0x0C
        xor bh,bh
        int 0x10
        call pxy
        mov ah,0x0D
        xor bh,bh
        int 0x10
        or al,al
        jz .e
        FAILB 2
        jmp .e
.m13:   push es                         ; mode 13: pixel (100,50) lives at A000:50*320+100
        mov ax,0xA000
        mov es,ax
        mov al,[es:50*320+100]
        pop es
        mov [tmpb],al
        mov word [vi],5
        call pcol
        cmp al,[tmpb]
        je .e
        FAILB 4
.e:     call tend
        mov si,[ent]
        add si,6
        jmp .m
.d:     ret

pcol:   mov al,[vi]                     ; -> AL colour for point [vi]
        mov ah,5
        mul ah
        add al,3
        mov si,[ent]
        mov ah,[si+1]
        or ah,ah
        jz .r
        dec ah
        and al,ah
.r:     ret

pxy:    mov si,[ent]                    ; -> CX,DX for point [vi]
        mov bx,[vi]
        xor cx,cx
        xor dx,dx
        cmp bx,0
        je .r
        mov cx,1
        cmp bx,1
        je .r
        mov cx,2
        mov dx,1
        cmp bx,2
        je .r
        mov cx,[si+2]
        mov dx,[si+4]
        cmp bx,3
        je .r
        dec cx
        cmp bx,4
        je .r
        mov cx,100
        mov dx,50
.r:     ret

; Palette and DAC functions. Fail bits per test:
;   1000/1007   1 AR register not written, 2 read back wrong
;   1001/1008   1 overscan AR11 not written, 2 read back wrong
;   1002/1009   1 the 17 registers read back differ
;   1003        1 blink off not in AR10 bit 3, 2 blink on not set
;   1010/1015, 1012/1017   1 single DAC entry, 2 block read back, 4 hardware readback via 3C7/3C9
;   3C6/3C7     1 pixel mask not FFh, 2 status not 3 after a read index, 4 status not 0 after write index
;   1013/101A   1 colour page select not read back
;   101B        1 grey value of an entry more than 1 off (30R+59G+11B)/100 of IBM's default, on a
;                 second read and after mode 13h and AX=101Bh again too (dacconf)
;               warn 2 such an entry right on the second read, warn 4 right after the call again

palette_tests:
        mov ax,0x12
        int 0x10
        TB C_EGA,'AX=1000/1007 palette register'
        call tdots
        mov ax,0x1000
        mov bx,0x0502
        int 0x10
        mov ax,0x0204
        call readreg
        cmp al,5
        je .a
        FAILB 1
.a:     mov ax,0x1007
        mov bl,2
        int 0x10
        cmp bh,5
        je .b
        FAILB 2
.b:     call tend
        TB C_EGA,'AX=1001/1008 overscan'
        call tdots
        mov ax,0x1001
        mov bh,0x0F
        int 0x10
        mov ax,0x1104
        call readreg
        cmp al,0x0F
        je .c
        FAILB 1
.c:     mov ax,0x1008
        int 0x10
        cmp bh,0x0F
        je .d
        FAILB 2
.d:     mov ax,0x1001
        xor bh,bh
        int 0x10
        call tend
        TB C_EGA,'AX=1002/1009 all palette regs'
        call tdots
        mov ax,0x1002
        mov dx,paltab
        int 0x10
        mov di,palrd
        mov ax,0x1009
        mov dx,di
        int 0x10
        mov si,paltab
        mov di,palrd
        mov cx,17
        repe cmpsb
        je .e
        FAILB 1
.e:     call tend
        mov ax,3
        int 0x10
        TB C_EGA,'AX=1003 blink/intensity'
        call tdots
        mov ax,0x1003
        xor bl,bl
        int 0x10
        mov ax,0x1004
        call readreg
        test al,8
        jz .f
        FAILB 1
.f:     mov ax,0x1003
        mov bl,1
        int 0x10
        mov ax,0x1004
        call readreg
        test al,8
        jnz .g
        FAILB 2
.g:     call tend
        TB C_VGA,'AX=1010/1015, 1012/1017 DAC'
        call tdots
        mov ax,0x1010
        mov bx,5
        mov dh,0x11
        mov cx,0x2233
        int 0x10
        mov ax,0x1015
        mov bx,5
        int 0x10
        cmp dh,0x11
        jne .h1
        cmp cx,0x2233
        je .h
.h1:    FAILB 1
.h:     mov di,dacpat                   ; block of 16 at index 0x20
        mov cx,48
        xor al,al
.hp:    stosb
        add al,7
        and al,0x3F
        loop .hp
        mov ax,0x1012
        mov bx,0x20
        mov cx,16
        mov dx,dacpat
        int 0x10
        mov ax,0x1017
        mov bx,0x20
        mov cx,16
        mov dx,dacbuf
        int 0x10
        mov si,dacpat
        mov di,dacbuf
        mov cx,48
        repe cmpsb
        je .i
        FAILB 2
.i:     mov di,dacbuf                   ; hardware readback
        mov al,0x20
        mov cx,16
        call dacread
        mov si,dacpat
        mov di,dacbuf
        mov cx,48
        repe cmpsb
        je .j
        FAILB 4
.j:     call tend
        TB C_VGA,'DAC mask/status regs 3C6/3C7'
        call tdots
        mov dx,0x3C6
        in al,dx
        cmp al,0xFF
        je .k
        FAILB 1
.k:     mov dx,0x3C7
        xor al,al
        out dx,al
        in al,dx
        and al,3
        cmp al,3
        je .k2
        FAILB 2
.k2:    mov dx,0x3C8
        xor al,al
        out dx,al
        mov dx,0x3C7
        in al,dx
        and al,3
        jz .k3
        FAILB 4
.k3:    call tend
        mov ax,0x12
        int 0x10
        TB C_VGA,'AX=1013/101A colour paging'
        call tdots
        mov ax,0x1013
        mov bx,0x0100
        int 0x10
        mov ax,0x1013
        mov bx,0x0301
        int 0x10
        mov ax,0x101A
        mov bx,0xFFFF                   ; a call that does nothing must not pass
        int 0x10
        cmp bx,0x0301
        je .l
        FAILB 1
.l:     mov ax,0x1013
        mov bx,0x0000
        int 0x10
        mov ax,0x1013
        mov bx,0x0001
        int 0x10
        call tend
        TB C_VGA,'AX=101B grey summing vs IBM'
        call tdots
        mov di,dac_col                  ; expected: the grey of each IBM entry in all three components
        mov bx,dacexp
        mov cx,248                      ; entries 0-247 (248-255 are 0 in IBM)
.gy:    call greyof
        mov [bx],al
        mov [bx+1],al
        mov [bx+2],al
        add di,3
        add bx,3
        loop .gy
        call grey13
        mov si,dacexp
        mov cx,248
        mov dl,1                        ; each component within 1 of the formula
        push bp
        mov bp,grey13
        call dacconf
        pop bp
        or al,al
        jz .m2
        call dacrep
        cmp al,1
        jne .m0
        WARNB 2                         ; right on the second read
        jmp .m2
.m0:    cmp al,2
        jne .m1
        WARNB 4                         ; right after mode 13h and AX=101Bh again
        jmp .m2
.m1:    FAILB 1
.m2:    call tend
        ret

; Mode 13h (IBM's 256-colour table), then AX=101Bh on all 256 entries: the BIOS call of the
; 'AX=101B grey summing vs IBM' line, also its second try in dacconf. Keeps all registers.

grey13: pusha
        mov ax,0x13
        int 0x10
        mov ax,0x101B
        xor bx,bx
        mov cx,256
        int 0x10
        popa
        ret

; IBM grey summing formula for one DAC entry of dac_col.

greyof: ; DI -> component inside dac_col: AL = (30R+59G+11B+50)/100 of that entry
        push bx
        push dx
        push di
        mov ax,di
        sub ax,dac_col
        mov bl,3
        div bl
        movzx ax,al
        imul ax,ax,3
        add ax,dac_col
        mov di,ax
        movzx ax,byte [di]
        imul ax,ax,30
        mov bx,ax
        movzx ax,byte [di+1]
        imul ax,ax,59
        add bx,ax
        movzx ax,byte [di+2]
        imul ax,ax,11
        add ax,bx
        add ax,50
        mov bl,100
        div bl
        pop di
        pop dx
        pop bx
        ret
paltab  db 0,1,2,3,4,5,0x14,7,0x38,0x39,0x3A,0x3B,0x3C,0x3D,0x3E,0x3D,0

; AH=1Ch save state in mode 03 (cursor 5,5, DAC entry 1 changed), mode 13h, restore. Fail bits:
; 1 AH=1Ch not supported, 2 registers after restore differ from the same 62 registers read just before
; the save (a self-comparison: the restore must give back the state the save took, RBIL INT 10/AH=1Ch),
; 4 BIOS mode byte not 03, 8 DAC entry 1 not restored.

saverest:
        mov ax,3
        int 0x10
        TB C_VGA,'AH=1C save/restore video state'
        call tdots
        mov ax,0x1C00
        mov cx,7
        int 0x10
        cmp al,0x1C
        je .a
        FAILB 1
        jmp .x
.a:     mov [tmpw],bx
        PS 'size '
        movzx eax,word [tmpw]
        shl eax,6
        call pdec
        mov ah,2
        xor bh,bh
        mov dx,0x0505
        int 0x10
        mov ax,0x1010
        mov bx,1
        mov dh,1
        mov cx,0x0203
        int 0x10
        call unlock
        mov si,vgalist                  ; the state before the save: what the restore must give back
        mov cx,62
        mov di,snapB
        call snap
        push es
        mov es,[scrseg]
        xor bx,bx
        mov ax,0x1C01
        mov cx,7
        int 0x10
        pop es
        mov ax,0x13
        int 0x10
        push es
        mov es,[scrseg]
        xor bx,bx
        mov ax,0x1C02
        mov cx,7
        int 0x10
        pop es
        call unlock
        mov si,vgalist
        mov cx,62
        mov di,snapA
        call snap
        mov si,vgalist
        mov cx,62
        mov bx,snapA
        mov di,snapB
        mov dx,2
        call cmpsnap
        push es
        xor ax,ax
        mov es,ax
        mov al,[es:0x449]
        pop es
        cmp al,3
        je .b
        FAILB 4
.b:     mov ax,0x1015
        mov bx,1
        int 0x10
        cmp dh,1
        jne .c
        cmp cx,0x0203
        je .x
.c:     FAILB 8
.x:     call tend
        ret

; Font information and loading. Fail bits per test:
;   1130 BH=3   1 CX/DL wrong (16 / 24 rows), 2 glyph 1 not the IBM 8x8 smiley
;   1130 BH=4   1 upper-half 8x8 table blank at glyph 80h; WARN 02 glyph 80h not the IBM design (a
;               BIOS with another font)
;   1130 BH=6   2 glyph 1 not the IBM 8x16 smiley
;   1130 BH=2   WARN 01 when the 8x14 pointer equals the 8x16 one (known: no 8x14 font in this ROM)
;   1130 BH=1   1 INT 43h in mode 13h not the 8x8 font
;   1111/1112/1114 load   1 BIOS rows/height wrong, 2 CR09 character height wrong

fonts:  mov ax,3
        int 0x10
        TB C_EGA,'AX=1130 BH=3 8x8 font'
        call tdots
        mov bh,3
        call fptr
        mov [f8],ax
        mov [f8+2],dx
        cmp cx,16
        jne .f1
        cmp bl,24
        je .f1b
.f1:    FAILB 1
.f1b:   mov si,g8
        mov bx,8
        mov cx,8
        call fcmp
        jz .f2
        FAILB 2
.f2:    call tend
        TB C_EGA,'AX=1130 BH=4 8x8 upper half'
        call tdots
        mov bh,4
        call fptr
        mov si,g8u
        xor bx,bx
        mov cx,8
        call fcmp
        jz .u2
        push ds                         ; not IBM's glyph 80h: blank is a wrong table (FAIL), another
        mov ds,dx                       ; font design WARN 02
        mov si,ax
        lodsd
        or eax,[si]
        pop ds
        jnz .u1
        FAILB 1
        jmp .u2
.u1:    PS 'glyph 80h not the IBM design'
        WARNB 2
.u2:    call tend
        TB C_EGA,'AX=1130 BH=6 8x16 font'
        call tdots
        mov bh,6
        call fptr
        mov [f16],ax
        mov [f16+2],dx
        mov si,g16
        mov bx,16
        mov cx,16
        call fcmp
        jz .f3
        FAILB 2
.f3:    call tend
        TB C_EGA,'AX=1130 BH=2 8x14 font'
        call tdots
        mov bh,2
        call fptr
        cmp ax,[f16]
        jne .f4
        PS 'same as 8x16 (known, no 8x14 font)'
        WARNB 1
        call tend
        SKIPL C_EGA,'8x14 glyphs (AX=1101h, 1111h, 1122h)','no 8x14 font in this ROM: the 8x16 font is checked'
        jmp .f4b
.f4:    call tend
.f4b:
        mov ax,0x13
        int 0x10
        TB C_EGA,'AX=1130 BH=1 INT43 in mode 13'
        call tdots
        mov bh,1
        call fptr
        cmp ax,[f8]
        jne .f5
        cmp dx,[f8+2]
        je .f6
.f5:    FAILB 1
.f6:    call tend
        ; font loads
        mov word [vi],0
.ld:    mov si,[vi]
        imul si,si,5
        add si,fldtab
        mov [ent],si
        mov ax,3
        int 0x10
        mov si,[ent]
        mov ax,[si]
        xor bl,bl
        int 0x10
        mov si,[ent]
        mov al,[si+4]                   ; the category from fldtab
        mov [tcat],al
        TBK 'AX='
        mov si,[ent]
        mov ax,[si]
        call phex4
        PS ' font load rows/height'
        call tdots
        push es
        xor ax,ax
        mov es,ax
        mov al,[es:0x484]
        mov ah,[es:0x485]
        pop es
        mov si,[ent]
        cmp ax,[si+2]
        je .l1
        FAILB 1
.l1:    RC 9
        and al,0x1F
        inc al
        mov si,[ent]
        cmp al,[si+3]
        je .l2
        FAILB 2
.l2:    call tend
        inc word [vi]
        cmp word [vi],3
        jb .ld
        mov ax,3
        int 0x10
        ret
fldtab  dw 0x1111                       ; AX, rows - 1, height, category
        db 27,14,C_EGA
        dw 0x1112
        db 49,8,C_EGA
        dw 0x1114
        db 24,16,C_VGA
g8      db 0x7E,0x81,0xA5,0x81,0xBD,0x99,0x81,0x7E
g8u     db 0x78,0xCC,0xC0,0xCC,0x78,0x18,0x0C,0x78
g16     db 0x00,0x00,0x7E,0x81,0xA5,0x81,0x81,0xBD,0x99,0x81,0x81,0x7E,0x00,0x00,0x00,0x00

; AX=1130h: BH = font -> DX:AX pointer, CX bytes per character, BL = rows - 1.

fptr:   push es                         ; BH -> DX:AX font ptr, CX, BL=DL
        push bp
        mov ax,0x1130
        int 0x10
        mov ax,bp
        mov [tmpd],ax
        mov [tmpd+2],es
        mov bl,dl
        pop bp
        pop es
        mov ax,[tmpd]
        mov dx,[tmpd+2]
        ret

fcmp:   ; DX:AX font, BX = bytes/char, SI = expected glyph 1, CX = len -> ZF
        push es
        push di
        mov es,dx
        mov di,ax
        add di,bx
        repe cmpsb
        pop di
        pop es
        ret

; AH=12h alternate select. Fail bits per test:
;   BL=30 scan lines  1 not supported, 2 350 lines not set (CR12) or 40:85 not 14, 4 400 not restored
;   BL=31 palette     1 not supported, 2 palette reloaded although disabled, 4 not reloaded when enabled
;   BL=32 video       1 not supported or CR01 changed
;   BL=33 grey        1 not supported, 2 grey summing not applied in 13h, 4 still applied after off
;   BL=36 screen      1 SR01 bit 5 not set/cleared

altsel: TB C_VGA,'AH=12 BL=30 350 / 400 scan lines'
        call tdots
        mov ax,0x1201
        mov bl,0x30
        int 0x10
        cmp al,0x12
        je .a
        FAILB 1
.a:     mov ax,3
        int 0x10
        call getvde
        cmp ax,350
        je .b
        FAILB 2
.b:     push es
        xor ax,ax
        mov es,ax
        mov al,[es:0x485]
        pop es
        cmp al,14
        je .c
        FAILB 2
.c:     mov ax,0x1202
        mov bl,0x30
        int 0x10
        mov ax,3
        int 0x10
        call getvde
        cmp ax,400
        je .d
        FAILB 4
.d:     call tend
        TB C_VGA,'AH=12 BL=31 default palette loading'
        call tdots
        mov ax,0x1201
        mov bl,0x31
        int 0x10
        cmp al,0x12
        je .e
        FAILB 1
.e:     mov ax,0x1010
        mov bx,1
        mov dh,1
        mov cx,0x0203
        int 0x10
        mov ax,3
        int 0x10
        mov ax,0x1015
        mov bx,1
        int 0x10
        cmp dh,1
        jne .f
        cmp cx,0x0203
        je .g
.f:     FAILB 2
.g:     mov ax,0x1200
        mov bl,0x31
        int 0x10
        mov ax,3
        int 0x10
        mov ax,0x1015
        mov bx,1
        int 0x10
        cmp dh,0
        jne .h
        cmp cx,0x002A
        je .i
.h:     FAILB 4
.i:     call tend
        TB C_VGA,'AH=12 BL=32 video disable/enable'
        call tdots
        mov ax,0x1201
        mov bl,0x32
        int 0x10
        mov [tmpb],al
        mov ax,0x1200
        mov bl,0x32
        int 0x10
        cmp al,0x12
        jne .j
        cmp byte [tmpb],0x12
        jne .j
        RC 1
        cmp al,0x4F
        je .k
.j:     FAILB 1
.k:     call tend
        TB C_VGA,'AH=12 BL=33 grey summing on mode set'
        call tdots
        mov ax,0x1200
        mov bl,0x33
        int 0x10
        cmp al,0x12
        je .l
        FAILB 1
.l:     mov ax,0x13
        int 0x10
        mov di,dacbuf
        mov al,1
        mov cx,1
        call dacread
        mov di,dac_col+3
        call greyof
        mov ah,al
        mov si,dacbuf
        mov cx,3
.gc:    mov al,[si]
        sub al,ah
        jns .gp
        neg al
.gp:    cmp al,1
        jbe .gn
        FAILB 2
.gn:    inc si
        loop .gc
.m:     mov ax,0x1201
        mov bl,0x33
        int 0x10
        mov ax,0x13
        int 0x10
        mov di,dacbuf
        mov al,1
        mov cx,1
        call dacread
        mov si,dacbuf
        mov di,dac_col+3
        mov cx,3
        repe cmpsb
        je .n
        FAILB 4
.n:     call tend
        mov ax,3
        int 0x10
        TB C_VGA,'AH=12 BL=36 screen off/on (SR01.5)'
        call tdots
        mov ax,0x1201
        mov bl,0x36
        int 0x10
        cmp al,0x12
        jne .o
        RS 1
        test al,0x20
        jz .o
        mov ax,0x1200
        mov bl,0x36
        int 0x10
        RS 1
        test al,0x20
        jz .p
.o:     FAILB 1
.p:     call tend
        ret

; Fail bit 1 per test: AH=1Ah display combination not 08h (VGA colour) or set not accepted;
; AH=12h BL=10h not 'colour, 256 KB' (BX=0003h); AH=1Bh static table not the IBM modes mask
; (FFh E0h 0Fh) and 7 scan line flags.

misc_bios:
        mov ax,3
        int 0x10
        TB C_VGA,'AH=1A display combination code'
        call tdots
        mov ax,0x1A00
        int 0x10
        cmp al,0x1A
        jne .a
        cmp bx,0x0008
        jne .a
        mov ax,0x1A01
        mov bx,0x0008
        int 0x10
        cmp al,0x1A
        je .b
.a:     FAILB 1
.b:     call tend
        TB C_EGA,'AH=12 BL=10 EGA info'
        call tdots
        mov ah,0x12
        mov bl,0x10
        int 0x10
        cmp bx,0x0003
        je .c
        FAILB 1
.c:     call tend
        TB C_VGA,'AH=1B static functionality table'
        call tdots
        mov di,dsbuf
        xor bx,bx
        mov ah,0x1B
        int 0x10
        cmp al,0x1B
        jne .d
        push es
        les si,[dsbuf]
        mov eax,[es:si]
        mov bl,[es:si+7]
        pop es
        mov [tmpd],eax
        mov al,[tmpd]
        call phex2
        mov al,[tmpd+1]
        call phex2
        mov al,[tmpd+2]
        call phex2
        and dword [tmpd],0x00FFFFFF
        cmp dword [tmpd],0x000FE0FF
        jne .d
        cmp bl,7
        je .e
.d:     FAILB 1
.e:     call tend
        ret

; Vertical display end from CR12, CR07 bits 1/6 and CR5E bit 1, plus 1.

getvde: RC 0x12                         ; -> AX = vertical display end + 1 (incl. CR5E)
        movzx bx,al
        RC 7
        test al,2
        jz .1
        or bh,1
.1:     test al,0x40
        jz .2
        or bh,2
.2:     RC 0x5E
        test al,2
        jz .3
        or bh,4
.3:     mov ax,bx
        inc ax
        ret

; ======================================================================
; VESA global

; VBE functions that do not depend on a mode. Fail/warn bits per test:
;   4F00 VESA   fail 1 status, signature or version < 1.2; warn 1 wrote past 256 bytes, warn 2 mode
;               list inside the caller's buffer
;   OEM string  INFO
;   4F00 VBE2   fail 1 status/signature or wrote past 512 bytes; vendor/product/revision printed
;   modes       fail 1 a standard mode 100h-107h or 110h-11Ah missing from the list (Trio64V2; INFO
;               on the other chips: VBE requires no mode, their BIOS may list fewer)
;   4F08        fail 1 claims an 8-bit DAC or reports other than 6 bits (the DAC is 6 bit)
;   4F04        fail 1 state buffer size call failed
;   4F0A        fail 1 no protected mode interface
;   4F01 guard  fail 1 4F01 writes past 256 bytes

vesa_global:
        ; 4F00 with VESA signature: must not write past 256 bytes
        mov di,vbeinfo
        mov cx,768
        mov al,0xCC
        rep stosb
        mov dword [vbeinfo],'VESA'
        mov ax,0x4F00
        mov di,vbeinfo
        int 0x10
        mov [tmpw],ax
        mov dword [vtag],'4F00'         ; /V: the info block
        mov si,vbeinfo
        mov cx,256
        call vblk
        TB C_VBE,'4F00 VESA sig: '
        mov ax,[vbeinfo+4]
        mov al,ah
        call phex2
        mov al,'.'
        call putc
        mov al,[vbeinfo+4]
        call phex2
        call sp1
        movzx eax,word [vbeinfo+0x12]
        shl eax,6
        call pdec
        PS 'KB'
        call tdots
        cmp word [tmpw],0x004F
        jne .f0
        cmp dword [vbeinfo],'VESA'
        jne .f0
        cmp word [vbeinfo+4],0x0102
        jb .f0
        jmp .g0
.f0:    FAILB 1
.g0:    mov si,vbeinfo+256
        mov cx,512
.gl:    cmp byte [si],0xCC
        jne .gw
        inc si
        loop .gl
        jmp .gm
.gw:    PS 'wrote past 256 bytes '
        WARNB 1
.gm:    ; mode list must not live inside the caller's buffer for VBE 1.x callers
        mov ax,[vbeinfo+0x10]
        mov bx,ds
        cmp ax,bx
        jne .gn
        PS 'mode list inside buffer '
        WARNB 2
.gn:    call tend
        push ds                         ; copy mode list
        lds si,[vbeinfo+0x0E]
        mov di,mlist
        mov cx,127
.cp:    lodsw
        stosw
        cmp ax,0xFFFF
        je .cd
        loop .cp
        mov ax,0xFFFF
        stosw
.cd:    pop ds
        mov ax,[vbeinfo+0x12]
        mov [banks],ax
        mov ax,[vbeinfo+4]              ; VBE version: the VBE 2.0 functions are tested from 2.0 on
        mov [vbever],ax
        ; OEM string (ES:SI; DS stays the tool's segment, putc is DS-relative)
        TB C_VBE,'OEM string: '
        push es
        mov ax,[vbeinfo+8]
        mov es,ax
        mov si,[vbeinfo+6]
        mov cx,48
        call putf
        pop es
        mov byte [infoflag],1
        call tend
        ; 4F00 with VBE2 signature
        mov di,vbe2buf
        mov cx,768
        mov al,0xCC
        rep stosb
        mov dword [vbe2buf],'VBE2'
        mov ax,0x4F00
        mov di,vbe2buf
        int 0x10
        mov [tmpw],ax
        mov dword [vtag],'VBE2'         ; /V: the 512-byte info block
        mov si,vbe2buf
        mov cx,512
        call vblk
        TB C_VBE,'4F00 VBE2 sig, 512 byte block'
        call tdots
        cmp word [tmpw],0x004F
        jne .v1
        cmp dword [vbe2buf],'VESA'
        jne .v1
        mov si,vbe2buf+512
        mov cx,256
.vl:    cmp byte [si],0xCC
        jne .v1
        inc si
        loop .vl
        jmp .v2
.v1:    FAILB 1
.v2:    cmp word [vbe2buf+4],0x0200
        jb .v4
        mov si,0x16                     ; vendor, product, revision strings
.v3:    push si
        call sp1
        mov al,'"'
        call putc
        push es                         ; ES:SI = the string (DS stays, putc is DS-relative)
        mov ax,[vbe2buf+si+2]
        mov es,ax
        mov ax,[vbe2buf+si]
        mov si,ax
        mov ax,es
        or ax,si
        jz .vz
        mov cx,32
        call putf
.vz:    pop es
        mov al,'"'
        call putc
        pop si
        add si,4
        cmp si,0x22
        jb .v3
.v4:    call tend
        ; required standard modes present
        TB C_VBE,'Standard modes 100-107,110-11A listed'
        call tdots
        mov si,reqmodes
.rq:    lodsw
        cmp ax,0xFFFF
        je .rqd
        mov bx,ax
        push si
        mov si,mlist
.sr:    lodsw
        cmp ax,0xFFFF
        je .miss
        cmp ax,bx
        je .fnd
        jmp .sr
.miss:  mov ax,bx
        call phex4
        call sp1
        cmp byte [chip],CHIP_T64V2      ; VBE requires no mode: a BIOS lists the modes it implements, so a
        je .mf                          ; missing one is WARN, not FAIL (S3ROM checks our ROM's list)
        mov byte [infoflag],1
        jmp .fnd
.mf:    WARNB 1
.fnd:   pop si
        jmp .rq
.rqd:   call tend
        ; 4F08: DAC is 6 bit only
        TB C_VBE,'4F08 DAC width (6 bit hardware)'
        call tdots
        mov ax,0x4F08
        mov bx,0x0800
        int 0x10
        mov [tmpw],ax
        mov [tmpw2],bx
        mov ax,0x4F08
        mov bx,0x0001
        int 0x10
        mov [tmpw3],bx
        mov ax,[tmpw]
        call phex4
        call sp1
        mov al,[tmpw3+1]
        call phex2
        cmp byte [tmpw3+1],6
        jne .f8
        cmp word [tmpw],0x004F
        jne .o8
        cmp byte [tmpw2+1],8
        je .f8
.o8:    jmp .r8
.f8:    FAILB 1
.r8:    call tend
        ; 4F04 size
        TB C_VBE,'4F04 state buffer size'
        call tdots
        mov ax,0x4F04
        xor dl,dl
        mov cx,0x000F
        int 0x10
        mov [tmpw],ax
        mov [sbsize],bx
        movzx eax,word [sbsize]
        shl eax,6
        call pdec
        PS ' bytes'
        cmp word [tmpw],0x004F
        je .s4
        FAILB 1
.s4:    call tend
        ; 4F0A
        TB C_VBE,'4F0A protected mode interface'
        call tdots
        call vbe1x
        jc .ra
        push es
        mov ax,0x4F0A
        xor bl,bl
        int 0x10
        mov [tmpw],ax
        mov [tmpw2],cx
        pop es
        mov ax,[tmpw]
        call phex4
        call sp1
        mov ax,[tmpw2]
        call phex4
        cmp word [tmpw],0x004F
        jne .fa
        cmp word [tmpw2],0
        jne .ra
.fa:    FAILB 1
.ra:    call tend
        ; 4F01 guard
        TB C_VBE,'4F01 writes 256 bytes only'
        call tdots
        mov di,mibuf
        mov cx,512
        mov al,0xCC
        rep stosb
        mov ax,0x4F01
        mov cx,0x101
        mov di,mibuf
        int 0x10
        mov si,mibuf+256
        mov cx,256
.mg:    cmp byte [si],0xCC
        jne .mgf
        inc si
        loop .mg
        jmp .mgo
.mgf:   FAILB 1
.mgo:   call tend
        ret
reqmodes dw 0x100,0x101,0x102,0x103,0x104,0x105,0x106,0x107
        dw 0x110,0x111,0x112,0x113,0x114,0x115,0x116,0x117,0x118,0x119,0x11A,0xFFFF

; ======================================================================
; Every mode in the 4F00 list: vesa_one (banked), then vesa_lfb when 4F01 offers a linear buffer.

vesa_modes:
        mov word [mi],0
.l:     mov si,[mi]
        shl si,1
        mov ax,[mlist+si]
        cmp ax,0xFFFF
        je .d
        mov [vm],ax
        mov byte [lfbmode],0
        call vesa_one
        cmp byte [lfbav],0
        je .n
        mov byte [lfbmode],1
        call vesa_lfb
.n:     inc word [mi]
        jmp .l
.d:     ret

getinfo:                                ; [vm] -> mibuf, CF on error
        mov di,mibuf
        mov cx,128
        xor ax,ax
        rep stosw
        mov ax,0x4F01
        mov cx,[vm]
        and cx,0x3FFF
        mov di,mibuf
        int 0x10
        cmp ax,0x004F
        je .o
        stc
        ret
.o:     mov dword [vtag],'4F01'         ; /V: the mode info block
        mov si,mibuf
        mov cx,256
        call vblk
        clc
        ret

presmode:                               ; print WxHxBPP
        call sp1
        movzx eax,word [mibuf+0x12]
        call pdec
        mov al,'x'
        call putc
        movzx eax,word [mibuf+0x14]
        call pdec
        mov al,'x'
        call putc
        movzx eax,byte [mibuf+0x19]
        call pdec
        ret

; One VESA mode, banked. Fail bits:
;   1  4F01 failed            2  window A not 64 KB granularity/size at A000h, readable+writable
;   4  4F01 layout implausible (pitch < width, size > memory, colour masks not 5:5:5, 5:6:5 or 8:8:8)
;   8  4F02 failed or 4F03 reports another mode     10 refresh outside 56-90 Hz (progressive modes)
;   20 first/last byte through the window wrong (planar: per plane at every bank, see planchk)
;   40 4F06 BL=1 pitch differs from 4F01            80 4F07 start get/set or 4F09 8-bit palette wrong
;   100 CRTC geometry (pitch, YRes, XRes) vs 4F01   200 datasheet colour mode / clock rules (dschk)
;   400 refresh vs CRTC/PLL prediction              800 memory mapping rules (mapchk)
;   1000 datasheet register rules (regchk)
; Warn bits: 1 refresh prediction off by a factor 2, 2 DCLK above datasheet maximum, 4 CR50 pixel
; length, 8 DCLK VCO below [vcomin] but inside the datasheet range (dschk), 80 register rule not yet
; confirmed on a card (regchk), 10 interlace on, 20 LFB on a planar mode. The default refresh rate
; of a mode is the BIOS's choice: VALIDATE measures it but does not judge it (S3ROM checks the rates
; of our patched BIOS). INFO for modes the BIOS marks unsupported.
; Expect PASS (106h WARN 02).

vesa_one:
        mov byte [lfbav],0
        TB C_VBE,'VESA '
        mov ax,[vm]
        call phex4
        call getinfo
        jnc .i1
        call tdots
        FAILB 1
        jmp .end
.i1:    call presmode
        call flush
        call tdots
        test byte [mibuf],1
        jnz .sup
        PS 'not supported'
        mov byte [infoflag],1
        jmp .end
.sup:   test byte [mibuf],0x80
        jz .nl
        cmp dword [mibuf+0x28],0
        je .nl
        mov byte [lfbav],1
.nl:    mov byte [istext],0
        test byte [mibuf],0x10
        jnz .gfx
        mov byte [istext],1
        jmp .set
.gfx:   mov al,[mibuf+2]                ; window A
        and al,7
        cmp al,7
        jne .wf
        cmp word [mibuf+4],64
        jne .wf
        cmp word [mibuf+6],64
        jne .wf
        cmp word [mibuf+8],0xA000
        je .lay
.wf:    FAILB 2
.lay:   call layout
.set:   mov ax,0x4F02
        mov bx,[vm]
        int 0x10
        cmp ax,0x004F
        jne .sf
        mov ax,0x4F03
        int 0x10
        and bx,0x3FFF
        cmp bx,[vm]
        je .s2
.sf:    FAILB 8
        jmp .end
.s2:    call unlock
        call measure
        mov [hz],ax
        RC 0x42                         ; interlaced (CR42 bit 5, WARN 10 in dschk): the measured rate is
        test al,0x20                    ; the field rate, outside the 56-90 Hz of progressive modes
        jnz .k3
        mov ax,[hz]
        cmp ax,560
        jb .hf
        cmp ax,900
        jbe .k3
.hf:    FAILB 0x10
.k3:    call predict
        mov [phz],ax
        call cmphz
        jnc .k4
        FAILB 0x400
.k4:    cmp byte [istext],1
        je .rep
        cmp byte [mibuf+0x1B],3
        jne .pk
        call planchk                    ; 16-colour modes: every plane, every bank
        jc .mf
        jmp .g6
.pk:    xor ebx,ebx                     ; first and last visible bytes via window A
        call bankrw
        jc .mf
        call lastoff
        call bankrw
        jnc .g6
.mf:    FAILB 0x20
.g6:    mov ax,0x4F06
        mov bl,1
        int 0x10
        cmp ax,0x004F
        jne .f6
        cmp bx,[mibuf+0x10]
        je .g7
.f6:    FAILB 0x40
.g7:    mov ax,0x4F07
        xor bx,bx
        xor cx,cx
        mov dx,1
        int 0x10
        mov [tmpw],ax
        mov ax,0x4F07
        mov bx,1
        int 0x10
        mov [tmpw2],dx
        mov [tmpw3],cx
        mov ax,0x4F07
        xor bx,bx
        xor cx,cx
        xor dx,dx
        int 0x10
        cmp word [tmpw],0x004F
        jne .f7
        cmp word [tmpw2],1
        jne .f7
        cmp word [tmpw3],0
        jne .f7
        call vbeq                       ; 4F09 is VBE 2.0
        jc .ds
        cmp byte [mibuf+0x19],8
        jne .ds
        cmp byte [mibuf+0x1B],4
        jne .ds
        mov dword [pal],0x00030201
        mov ax,0x4F09
        xor bl,bl
        mov cx,1
        mov dx,7
        mov di,pal
        int 0x10
        mov [tmpw],ax
        mov dword [pal2],0
        mov ax,0x4F09
        mov bl,1
        mov cx,1
        mov dx,7
        mov di,pal2
        int 0x10
        cmp word [tmpw],0x004F
        jne .f7
        mov eax,[pal2]
        and eax,0x00FFFFFF
        cmp eax,0x00030201
        je .ds
.f7:    FAILB 0x80
.ds:    call dschk
.rep:   PS ' Hz '
        movzx eax,word [hz]
        call pdec10
        mov al,'/'
        call putc
        movzx eax,word [phz]
        call pdec10
        cmp byte [csel],3
        jne .rp
        PS ' DCLK '
        mov eax,[dclk]
        call pkhz
.rp:    mov ax,[mibuf+0x12]
        cmp byte [istext],1
        jne .rq
        xor ax,ax
.rq:    call lineinfo
.end:   call tend
        ret

; 16-colour modes: a different byte per plane at the start and end of every 64 KB bank, read back
; with read map select. Catches bank or plane mixups. Fail bit 20 of vesa_one.

planchk:                                ; CF on error
        movzx eax,word [mibuf+0x10]
        movzx edx,word [mibuf+0x14]
        imul eax,edx
        mov [psize],eax
        mov di,offl
        xor ecx,ecx
.b:     cmp ecx,[psize]
        jae .e
        mov [di],ecx
        add di,4
        mov eax,ecx
        add eax,0xFFFF
        cmp eax,[psize]
        jae .n
        mov [di],eax
        add di,4
.n:     add ecx,0x10000
        jmp .b
.e:     mov eax,[psize]
        dec eax
        mov [di],eax
        add di,4
        mov [offend],di
        mov dx,0x3CE                    ; write mode 0, no set/reset, no rotate, all bits
        mov ax,0x0005
        out dx,ax
        mov ax,0x0001
        out dx,ax
        mov ax,0x0003
        out dx,ax
        mov ax,0xFF08
        out dx,ax
        mov word [cur],offl
.w:     mov si,[cur]
        cmp si,[offend]
        jae .r0
        call pbank                      ; -> DI offset in window, BL base value
        xor cx,cx
.wp:    mov dx,0x3C4
        mov ah,1
        shl ah,cl
        mov al,2
        out dx,ax
        call pval                       ; AL = value for plane CL
        push es
        push word 0xA000
        pop es
        mov [es:di],al
        pop es
        inc cx
        cmp cx,4
        jb .wp
        add word [cur],4
        jmp .w
.r0:    mov dx,0x3C4
        mov ax,0x0F02
        out dx,ax
        mov word [cur],offl
.r:     mov si,[cur]
        cmp si,[offend]
        jae .ok
        call pbank
        xor cx,cx
.rp:    mov dx,0x3CE
        mov al,4
        mov ah,cl
        out dx,ax
        call pval
        mov ah,al
        push es
        push word 0xA000
        pop es
        mov al,[es:di]
        pop es
        cmp al,ah
        jne .bad
        inc cx
        cmp cx,4
        jb .rp
        add word [cur],4
        jmp .r
.ok:    mov dx,0x3CE
        mov ax,0x0004
        out dx,ax
        clc
        ret
.bad:   mov dx,0x3CE
        mov ax,0x0004
        out dx,ax
        PS 'plane '
        mov al,cl
        call phex2
        PS ' @'
        mov si,[cur]
        mov ax,[si+2]
        call phex4
        mov si,[cur]
        mov ax,[si]
        call phex4
        call sp1
        stc
        ret

pval:   ; BL base, CL plane -> AL = BL + CL*47h
        mov al,0x47
        mul cl
        add al,bl
        ret

pbank:  ; SI -> offset entry: set bank, DI = offset in window, BL = pattern base for this entry
        mov ebx,[si]
        mov di,bx
        push si
        mov esi,ebx
        shr esi,16
        call setbank
        pop si
        mov ax,si
        sub ax,offl
        shr ax,2
        mov bl,0x1D
        mul bl
        add al,0x5A
        mov bl,al
        ret

; Printed after the refresh: line frequency in kHz, H = total pixels per line (the 'clock' value an
; LCD's manual adjustment wants) and V = total lines, from CR00/CR01/CR06/CR07/CR5D/CR5E.

lineinfo:                               ; AX = XRes for VESA graphics modes, 0 = VGA dot method
        mov [li_x],ax
        RC 0x5D
        mov [li_5d],al
        RC 0
        movzx ecx,al
        test byte [li_5d],1
        jz .h1
        add ecx,256
.h1:    add ecx,5                       ; character clocks per line
        cmp word [li_x],0
        je .vga
        RC 1
        movzx ebx,al
        test byte [li_5d],2
        jz .h2
        add ebx,256
.h2:    inc ebx                         ; displayed character clocks
        movzx eax,word [li_x]
        imul eax,ecx
        xor edx,edx
        div ebx                         ; total pixels = XRes * total / displayed
        jmp .h
.vga:   RS 1
        mov bl,9
        test al,1
        jz .c9
        mov bl,8
.c9:    movzx ebx,bl
        imul ecx,ebx
        test al,8
        jz .c1
        shl ecx,1
.c1:    mov eax,ecx
.h:     mov [li_h],ax
        RC 6
        movzx ebx,al
        RC 7
        test al,1
        jz .v1
        add bx,0x100
.v1:    test al,0x20
        jz .v2
        add bx,0x200
.v2:    RC 0x5E
        test al,1
        jz .v3
        add bx,0x400
.v3:    add bx,2
        mov [li_v],bx
        movzx eax,word [hz]             ; kHz*10 = Hz*10 * lines / 1000
        movzx ebx,bx
        imul eax,ebx
        xor edx,edx
        mov ebx,1000
        div ebx
        call sp1
        call pdec10
        PS 'kHz H'
        movzx eax,word [li_h]
        call pdec
        PS ' V'
        movzx eax,word [li_v]
        call pdec
        ret

lastoff:                                ; EBX = offset of last dword of visible area
        movzx eax,word [mibuf+0x10]
        movzx edx,word [mibuf+0x14]
        imul eax,edx
        sub eax,4
        mov ebx,eax
        ret

; One VESA mode with the linear frame buffer (mode | 4000h). Fail bits: 8 set failed or 4F03 has no
; linear bit, 20 first/last dword through the LFB (INT 15h AH=87h copies) wrong, 800 mapping rules.
; Warn 20: INT 15h AH=87h not available (LFB not testable).

vesa_lfb:
        TB C_VBE,'VESA '
        mov ax,[vm]
        or ax,0x4000
        call phex4
        PS ' linear'
        call flush
        call tdots
        mov ax,0x4F02
        mov bx,[vm]
        or bx,0x4000
        int 0x10
        cmp ax,0x004F
        jne .f
        mov ax,0x4F03
        int 0x10
        mov ax,bx
        and ax,0x3FFF
        cmp ax,[vm]
        jne .f
        test bx,0x4000
        jnz .ok
.f:     FAILB 8
        jmp .end
.ok:    call unlock
        call mapchk
        xor ebx,ebx
        call lfbrw
        jc .w
        jnz .mf
        call lastoff
        call lfbrw
        jc .w
        jz .end
.mf:    FAILB 0x20
        jmp .end
.w:     PS 'INT 15h AH=87 failed (no LFB access) '
        WARNB 0x20
.end:   call tend
        ret

; 4F01 layout plausibility

; 4F01 plausibility: bytes per line >= XRes * bpp, the page fits in memory, direct colour masks.

layout: movzx eax,word [mibuf+0x12]
        movzx ebx,byte [mibuf+0x19]
        imul eax,ebx
        add eax,7
        shr eax,3
        mov bl,[mibuf+0x1B]
        cmp bl,3
        jne .np
        movzx eax,word [mibuf+0x12]
        shr eax,3
.np:    movzx ecx,word [mibuf+0x10]
        cmp ecx,eax
        jb .lf
        movzx eax,word [mibuf+0x10]
        movzx edx,word [mibuf+0x14]
        imul eax,edx
        cmp bl,3
        jne .np2
        shl eax,2
.np2:   movzx edx,byte [mibuf+0x1D]
        inc edx
        imul eax,edx
        movzx edx,word [banks]
        shl edx,16
        cmp eax,edx
        ja .lf
        cmp bl,6
        jne .ok
        movzx eax,byte [mibuf+0x1F]
        movzx edx,byte [mibuf+0x21]
        add eax,edx
        mov dl,[mibuf+0x23]
        add eax,edx
        movzx edx,byte [mibuf+0x19]
        cmp dl,24
        jbe .mk
        mov dl,24
.mk:    cmp eax,edx
        jne .lf
        mov si,pos24                    ; field sizes/positions: R, G, B
        cmp byte [mibuf+0x19],24
        jae .fp
        mov si,pos16
        cmp byte [mibuf+0x21],6
        je .fp
        mov si,pos15
.fp:    mov di,mibuf+0x1F
        mov cx,6
        repe cmpsb
        je .ok
        PS 'masks '
.lf:    FAILB 4
.ok:    ret
pos15   db 5,10,5,5,5,0
pos16   db 5,11,6,5,5,0
pos24   db 8,16,8,8,8,0

; Datasheet checks of the registers the BIOS programmed for the current VESA mode:
; pitch (CR13 + CR51 bits 5-4 / CR43 bit 2, unit from CR31/CR14/CR17) = 4F01 BytesPerScanLine,
; vertical display end = YRes * character height, horizontal display end a multiple of XRes (fail 100);
; CR67 colour mode fits the bpp, packed 24 bpp needs SR0B 7xh, clock doubling (CR67 mode 1) needs
; SR18 bit 7 and SR15 bit 4 or 6 and nothing else may use SR18 bit 7, DCLK VCO in the datasheet range
; [vcodsmin]-[vcomax] (fail 200): 135-340 MHz on the Trio64V2 (section 3.6 raises the maximum, the
; minimum stays the Trio64V+ one; PLL-1, V2-PLL-1), 135-270 MHz on the Trio32/64/V+ (section 9.1), the
; PLL N and M values at least 1 (section 9.1, PLL-2, printed as 'PLL N=0' and 'PLL M=0'), clock
; doubling never with the Streams Processor active (CLK-4), packed 24 bpp (mode 12, CLK-2) either by
; CR67 = 0111b or by SRB bits 7-4 = 0111b with SRB bit 3 = 1 and CR67 = 0000b, and not on a Trio64
; (the Trio32/Trio64 book: Trio32 only) and, on the Trio64V2, no reserved R code
; in SR12 bits 7-5 (V2-PLL-3, printed as 'PLL R code'). A VCO inside the datasheet range but below
; [vcomin] is WARN 08; [vcomin] is the datasheet's 135 MHz on every chip (section 9.1 words the range as
; 'should'; the Trio64V2 book raises only the maximum, V2-PLL-2), so it does not occur. The MCLK check
; in post_tests uses 135 MHz to [mvcomax].

; DCLK above the chip's maximum is WARN 02 (CLK-1; packed 24 by either encoding counts as packed;
; Trio64V2: 95 MHz, 170 doubled, 75 packed 24, 50 at 32 bpp,
; 80 single clocked with the Streams Processor on (CR67 bits 3-2 = 11b, V2-CLK-2); Trio32/64/V+: 80,
; 135 doubled, 75 packed 24, 50 at 32 bpp); CR50 pixel length WARN 04; interlace WARN 10; then the
; register rules of regchk (FAIL 1000, WARN 80).

dschk:  call rdall
        ; CRTC pitch (CR13 + CR51 5-4, or CR43 bit 2) in the addressing unit (CR31.3 -> dwords)
        movzx ax,byte [q_r13]
        mov bl,[q_r51]
        shr bl,4
        and bl,3
        jz .p1
        mov ah,bl
        jmp .p2
.p1:    test byte [q_r43],4
        jz .p2
        mov ah,1
.p2:    mov cx,8
        test byte [q_r31],8
        jnz .p3
        test byte [q_r14],0x40
        jnz .p3
        mov cx,4
        test byte [q_r17],0x40
        jz .p3
        mov cx,2
.p3:    mul cx
        cmp ax,[mibuf+0x10]
        je .v
        FAILB 0x100
        mov [tmpw],ax
        PS 'pitch='
        movzx eax,word [tmpw]
        call pdec
        call sp1
.v:     ; vertical display end vs YRes (interlaced: one field shows half the lines)
        call getvde
        test byte [q_r42],0x20
        jz .v0
        shl ax,1
.v0:    mov [tmpw],ax
        mov al,[q_r09]
        and ax,0x1F
        inc ax
        test byte [q_r09],0x80
        jz .v1
        shl ax,1
.v1:    mul word [mibuf+0x14]
        cmp ax,[tmpw]
        je .h
        FAILB 0x100
        PS 'vde='
        movzx eax,word [tmpw]
        call pdec
        call sp1
.h:     ; horizontal display end must be a clean multiple of XRes
        movzx ax,byte [q_r01]
        test byte [q_r5d],2
        jz .h1
        inc ah
.h1:    inc ax
        shl ax,4                        ; *8 *2
        xor dx,dx
        div word [mibuf+0x12]
        or dx,dx
        jz .cm
        FAILB 0x100
        PS 'hde '
.cm:    ; CR67 colour mode vs BPP (datasheet table 8-1 / CR67 definition)
        mov al,[q_r67]
        shr al,4
        mov [cmode],al
        mov bl,[mibuf+0x19]
        mov bh,[mibuf+0x1B]
        cmp bh,3
        jne .c1
        mov si,cm_pl
        jmp .c9
.c1:    cmp bl,8
        jne .c2
        mov si,cm_8
        jmp .c9
.c2:    cmp bl,15
        je .c15
        cmp bl,16
        jne .c3
        cmp byte [mibuf+0x21],5
        je .c15
        mov si,cm_16
        jmp .c9
.c15:   mov si,cm_15
        jmp .c9
.c3:    mov si,cm_24
.c9:    lodsb
        cmp al,0xFF
        je .cbad
        cmp al,[cmode]
        je .cok
        jmp .c9
.cbad:  FAILB 0x200
        mov ax,0x6703
        mov bl,[q_r67]
        and bl,0xF0
        mov bh,0
        call mm_add
.cok:   mov byte [pk24],0               ; packed 24 bpp, mode 12 (CLK-2)
        cmp byte [cmode],7              ; CR67 0111b: mode 12 by the CR67 description
        je .pk
        cmp byte [mibuf+0x19],24
        jne .cok2
        cmp byte [cmode],0
        jne .cok2
        RS 0x0B                         ; mode 12 by section 8: SRB bits 7-4 = 0111b and bit 3 = 1
        mov [tmpb],al                   ; with CR67 bits 7-4 = 0000b
        and al,0xF8
        cmp al,0x78
        je .pk
        FAILB 0x200
        mov bl,[tmpb]
        and bl,0xF8
        mov bh,0x78
        mov ax,0x0B02
        call mm_add
.pk:    mov byte [pk24],1
        cmp byte [chip],CHIP_T64        ; the Trio32/Trio64 book: mode 12 "Trio32 only"
        jne .cok2
        FAILB 0x200
        PS 'packed 24 on a Trio64 '
.cok2:  ; clock doubling pairing (SR18_7, SR15 bit 4 or 6)
        mov al,[q_rs18]
        and al,0x80
        cmp byte [cmode],1
        jne .d1
        or al,al
        jz .dbad
        test byte [q_rs15],0x50
        jnz .d2
.dbad:  FAILB 0x200
        mov ax,0x1802
        mov bl,[q_rs18]
        mov bh,0x80
        call mm_add
        jmp .d2
.d1:    or al,al
        jnz .dbad
.d2:    cmp byte [cmode],1              ; no clock doubling with the Streams Processor active (CLK-4,
        jne .d3                         ; Trio64V+ SRB/CR67: chips with a Streams Processor)
        test byte [q_r67],0x0C
        jz .d3
        cmp byte [chip],CHIP_T32
        je .d3
        cmp byte [chip],CHIP_T64
        je .d3
        FAILB 0x200
        mov ax,0x6703
        mov bl,[q_r67]
        and bl,0x0C
        mov bh,0
        call mm_add
.d3:    ; PLL limits
        cmp byte [csel],3
        jne .mm
        mov al,[q_rs12]                 ; Trio64V2: reserved R code (V2-PLL-3)
        call rcheck
        jnc .rc
        FAILB 0x200
        PS 'PLL R code '
.rc:    test byte [q_rs12],0x1F         ; datasheet: N at least 1 (PLL-2)
        jnz .n0
        FAILB 0x200
        PS 'PLL N=0 '
.n0:    test byte [q_rs13],0x7F         ; and M at least 1 (PLL-2)
        jnz .n1
        FAILB 0x200
        PS 'PLL M=0 '
.n1:    mov eax,[vco]                   ; the datasheet VCO range (src/tools/common/chip.inc, PLL-1, V2-PLL-1)
        cmp eax,[vcodsmin]
        jb .vb
        cmp eax,[vcomax]
        ja .vb
        cmp eax,[vcomin]                ; below [vcomin] (135 MHz on every chip): WARN 08
        jae .lim
        WARNB 8
        jmp .vp
.vb:    FAILB 0x200
.vp:    PS 'VCO '
        mov eax,[vco]
        call pkhz
        call sp1
.lim:   mov eax,[dsingle]
        cmp byte [cmode],1
        jne .l1
        mov eax,[ddouble]
.l1:    cmp byte [pk24],1               ; either encoding of mode 12
        jne .l2
        mov eax,[dpack24]
.l2:    cmp byte [cmode],13
        jne .l3
        mov eax,[d32]
.l3:    mov bl,[q_r67]                  ; Streams Processor on (CR67 bits 3-2 = 11b) and single
        and bl,0x0C                     ; clocked: at most [dstream] (V2-CLK-2)
        cmp bl,0x0C
        jne .l4
        cmp byte [cmode],1
        je .l4
        cmp eax,[dstream]
        jbe .l4
        mov eax,[dstream]
.l4:    cmp [dclk],eax
        jbe .mm
        WARNB 2
.mm:    call mapchk
        ; CR50 GE pixel length and width (warn only)
        mov al,[q_r50]
        shr al,4
        and al,3
        mov bl,[mibuf+0x19]
        mov ah,0
        cmp bl,8
        jbe .g1
        mov ah,1
        cmp bl,16
        jbe .g1
        mov ah,3
        cmp bl,32
        je .g1
        jmp .g2
.g1:    cmp byte [mibuf+0x1B],3
        je .g2
        cmp al,ah
        je .g2
        WARNB 4
.g2:
.g3:    test byte [q_r42],0x20
        jz .g6
        WARNB 0x10
.g6:    call regchk
        ret

; Register rules after a VESA mode set (docs-s3/chip-rules.md), on [q_*] from rdall. Every chip:
;   FAIL 1000 SR15 bit 5 set ("This register must never be left set to 1", REG-1)
; Trio64V+, Trio64V2, Trio64UV+ (the chips with a Streams Processor):
;   FAIL 1000 CR66 bit 3 = 1 with bit 7 = 0: "illegal and causes a system hang" (Trio64UV+ update
;             ER010-B item 1, about the Trio64V+ data book, REG-2)
; Trio64UV+:
;   FAIL 1000 CR83 bits 1-0 = 11b: "illegal and causes on-screen noise" (ER010-B item 3, UV-REG-1)
;   WARN 80   with DAC power saving on (CR85 bit 3 = 0), CR86 bits 6-0 not at least 1 less than the
;             End Horizontal Blank value (UV+ CR86, UV-REG-2; the same rule as V2-REG-3 below)
; Trio64V2:
;   FAIL 1000 CR32 bit 3 set ("Reserved = 0. This bit should never be set to 1", V2-REG-2)
;   WARN 80   CR86 bit 7 = 0 (DAC power saving on) and CR86 bits 6-0 not at least 1 less than the End
;             Horizontal Blank value of CR5D bit 3, CR05 bit 7 and CR03 bits 4-0 (V2-REG-3; the
;             datasheet compares the two register values, so the test does too)
;   WARN 80   CR90 bit 7 = 1 (L1 fetch length on) and the 11-bit L1 value (CR90 bits 2-0, CR91) not
;             [(bytes of displayed pixels per line) / 8] - 1, from 4F01 XRes and BitsPerPixel; text
;             and planar modes are not judged (V2-REG-4)
; Report the CR86 and CR90 checks as warnings.

; The register rules regchk leaves out on this chip (registers of other chips), as one SKIP line.

rskips: cmp byte [chip],CHIP_NONE       ; no chip of the family: nothing is judged by chip anyway
        je .n
        cmp byte [chip],CHIP_T64VP
        jae .vp
        SKIPL C_S3,'VESA lines: rules of other chips','CR66 (V+ and later), CR83/CR86 (UV+), CR32/CR86/CR90 (V2)'
        ret
.vp:    cmp byte [chip],CHIP_T64VP
        jne .v2
        SKIPL C_S3,'VESA lines: rules of other chips','CR83/CR86 (Trio64UV+), CR32/CR86/CR90 (Trio64V2)'
        ret
.v2:    cmp byte [chip],CHIP_T64V2
        jne .uv
        SKIPL C_S3,'VESA lines: rules of other chips','CR83/CR86 (Trio64UV+ registers)'
        ret
.uv:    SKIPL C_S3,'VESA lines: rules of other chips','CR32/CR86/CR90 (Trio64V2 registers)'
.n:     ret

regchk: test byte [q_rs15],0x20          ; SR15 bit 5 left set (REG-1)
        jz .f1
        FAILB 0x1000
        mov ax,0x1502
        mov bl,[q_rs15]
        and bl,0x20
        mov bh,0
        call mm_add
.f1:    cmp byte [chip],CHIP_T64VP      ; Trio64V+ and later (chip IDs 3-5)
        jb .x
        mov al,[q_r66]                  ; CR66 bit 3 = 1 with bit 7 = 0 (REG-2)
        and al,0x88
        cmp al,0x08
        jne .f2
        FAILB 0x1000
        mov bl,al
        mov bh,0x88
        mov ax,0x6603
        call mm_add
.f2:    cmp byte [chip],CHIP_T64UVP
        jne .v2
        mov al,[q_r83]                  ; CR83 bits 1-0 = 11b (UV-REG-1)
        and al,3
        cmp al,3
        jne .u1
        FAILB 0x1000
        mov bl,al
        mov bh,0
        mov ax,0x8303
        call mm_add
.u1:    test byte [q_r85],0x08          ; DAC power saving on: the CR86 rule (UV-REG-2)
        jnz .x
        jmp .c86e
.v2:    cmp byte [chip],CHIP_T64V2
        jne .x
        test byte [q_r32],0x08
        jz .c86
        FAILB 0x1000
        mov ax,0x3203
        mov bl,[q_r32]
        and bl,0x08
        mov bh,0
        call mm_add
.c86:   test byte [q_r86],0x80
        jnz .c90
.c86e:  mov al,[q_r03]                  ; End Horizontal Blank, 7 bits
        and al,0x1F
        test byte [q_r05],0x80
        jz .e1
        or al,0x20
.e1:    test byte [q_r5d],0x08
        jz .e2
        or al,0x40
.e2:    mov bl,[q_r86]
        and bl,0x7F
        cmp bl,al
        jb .c90
        WARNB 0x80
        mov bh,al                       ; shown as expected: the End Horizontal Blank value
        mov ax,0x8603
        call mm_add
.c90:   cmp byte [chip],CHIP_T64V2      ; CR90/CR91 exist on the Trio64V2 only
        jne .x
        test byte [q_r90],0x80
        jz .x
        cmp byte [istext],1
        je .x
        cmp byte [mibuf+0x1B],3         ; planar
        je .x
        movzx eax,word [mibuf+0x12]     ; XRes * bytes per pixel / 8 - 1 (15 bpp counts 16)
        movzx edx,byte [mibuf+0x19]
        add edx,7
        and edx,0xF8
        imul eax,edx
        shr eax,6
        dec eax
        and eax,0x7FF
        movzx edx,byte [q_r90]
        and dl,7
        shl edx,8
        mov dl,[q_r91]
        cmp eax,edx
        je .x
        WARNB 0x80
        push ax
        mov bh,al
        mov bl,[q_r91]
        mov ax,0x9103
        call mm_add
        pop ax
        mov bh,ah
        mov bl,[q_r90]
        and bl,7
        mov ax,0x9003
        call mm_add
.x:     ret
cm_pl   db 0,0xFF
cm_8    db 0,1,0xFF
cm_15   db 3,0xFF
cm_16   db 5,0xFF
cm_24   db 13,7,0,0xFF

; CR31 / CR58 / CR59-5A against the datasheet rules for the mode in use

; Memory mapping rules: linear addressing (CR58 bit 4) needs enhanced mapping (CR31 bit 3); in a
; banked mode LA on is only allowed as a 64 KB linear window at A0000h (CR59/5A = 000Ah, the data
; book's 64 KB window size in CR58 bits 1-0) with CR31 bit 0; in an LFB mode the window is 2 MB or more and CR59/5A equals PhysBasePtr; plain banking
; above 64 KB needs CR31 bit 0. Fail bit 800; LFB offered on a planar mode is WARN 20.

mapchk: call rdall
        test byte [q_r58],0x10          ; linear addressing needs enhanced mapping first
        jz .a
        mov bl,[q_r31]
        test bl,8
        jnz .a
        cmp byte [mibuf+0x1B],3
        jne .f31
        WARNB 0x20                      ; BIOS offers LFB on a planar mode
        PS 'LFB on planar mode '
        jmp .a
.f31:   FAILB 0x800
        mov ax,0x3103
        mov bh,8
        call mm_add
.a:     test byte [q_r58],0x10
        jz .nola
        cmp byte [lfbmode],1
        je .lfb
        ; LA on in a banked mode: datasheet 64K window at A0000 with CR31 bit 0
        mov al,[q_r58]
        and al,3
        jnz .bb
        cmp word [q_r59],0x0A00           ; q_r59=00, q_r5a=0A
        jne .bb
        test byte [q_r31],1
        jnz .ok
.bb:    FAILB 0x800
        mov ax,0x5803
        mov bl,[q_r58]
        mov bh,0x10
        call mm_add
        ret
.lfb:   mov al,[q_r58]
        and al,3
        cmp al,2                        ; window >= 2 MB
        jb .lb
        movzx eax,byte [q_r59]
        shl eax,8
        mov al,[q_r5a]
        shl eax,16
        cmp eax,[mibuf+0x28]
        je .ok
.lb:    FAILB 0x800
        mov ax,0x5803
        mov bl,[q_r58]
        mov bh,0x12
        call mm_add
        ret
.nola:  cmp byte [lfbmode],1
        je .lb
        ; plain banking: more than 64K of window space needs CR31 bit 0
        movzx eax,word [mibuf+0x10]
        movzx edx,word [mibuf+0x14]
        imul eax,edx
        cmp eax,0x10000
        jbe .ok
        test byte [q_r31],1
        jnz .ok
        FAILB 0x800
.ok:    ret

rdall:  mov si,rdlist
.l:     lodsb
        cmp al,0xFF
        je .d
        mov ah,[si]
        inc si
        push ax
        call readreg
        pop bx
        mov di,[si]
        add si,2
        mov [di],al
        jmp .l
.d:     ret

rdlist: db 3,0x00
        dw q_r00
        db 3,0x01
        dw q_r01
        db 3,0x09
        dw q_r09
        db 3,0x13
        dw q_r13
        db 3,0x14
        dw q_r14
        db 3,0x17
        dw q_r17
        db 3,0x31
        dw q_r31
        db 3,0x34
        dw q_r34
        db 3,0x3B
        dw q_r3b
        db 3,0x42
        dw q_r42
        db 3,0x43
        dw q_r43
        db 3,0x50
        dw q_r50
        db 3,0x51
        dw q_r51
        db 3,0x58
        dw q_r58
        db 3,0x59
        dw q_r59
        db 3,0x5A
        dw q_r5a
        db 3,0x5D
        dw q_r5d
        db 3,0x67
        dw q_r67
        db 3,0x03
        dw q_r03
        db 3,0x05
        dw q_r05
        db 3,0x32
        dw q_r32
        db 3,0x66
        dw q_r66
        db 3,0x83
        dw q_r83
        db 3,0x85
        dw q_r85
        db 3,0x86
        dw q_r86
        db 3,0x90
        dw q_r90
        db 3,0x91
        dw q_r91
        db 2,0x12
        dw q_rs12
        db 2,0x13
        dw q_rs13
        db 2,0x15
        dw q_rs15
        db 2,0x18
        dw q_rs18
        db 0xFF

; Refresh predicted from the registers: clock (25.175 / 28.322 MHz or the DCLK PLL), SR01 dot clock
; divide and 8/9 dots, SR15 bit 4, horizontal and vertical totals incl. the S3 overflow bits, and the
; clocks per pixel of the colour mode (CR67, SR0B).

predict:                                ; -> AX = Hz*10 (0 = unknown), [csel], [dclk]
        mov ax,0x0000
        call readreg
        shr al,2
        and al,3
        mov [csel],al
        mov eax,25175
        cmp byte [csel],0
        je .c
        mov eax,28322
        cmp byte [csel],1
        je .c
        cmp byte [csel],3
        je .pll
        xor ax,ax
        ret
.pll:   RS 0x12
        mov [q_rs12],al
        mov bl,al
        RS 0x13
        mov ah,al
        mov al,bl
        call pllcalc
        mov eax,[fout]
.c:     mov [dclk],eax
        mov [tmpd],eax
        RS 1
        mov [tmpb],al
        test al,8
        jz .c1
        shr dword [tmpd],1
.c1:    cmp byte [csel],3
        jne .c2
        RS 0x15
        test al,0x10
        jz .c2
        shr dword [tmpd],1
.c2:    RC 0
        movzx ecx,al
        RC 0x5D
        test al,1
        jz .c3
        add ecx,256
.c3:    add ecx,5
        mov ebx,9
        test byte [tmpb],1
        jz .c4
        mov ebx,8
.c4:    imul ecx,ebx
        mov [tmpd2],ecx
        RC 6
        movzx ecx,al
        RC 7
        test al,1
        jz .v1
        add ecx,0x100
.v1:    test al,0x20
        jz .v2
        add ecx,0x200
.v2:    RC 0x5E
        test al,1
        jz .v3
        add ecx,0x400
.v3:    add ecx,2
        imul ecx,[tmpd2]
        mov eax,[tmpd]
        mov ebx,10000
        mul ebx
        div ecx
        cmp byte [csel],3
        jne .r
        push ax
        RC 0x67
        shr al,4
        mov bl,al
        RS 0x0B
        mov bh,al
        pop ax
        cmp bl,1
        je .x2
        cmp bl,3
        je .x2
        cmp bl,5
        je .x2
        or bl,bl
        jnz .r
        and bh,0xF0
        cmp bh,0x70
        jne .r
        shr ax,1
        ret
.x2:    shl ax,1
.r:     ret

; Measured vs predicted refresh within 2 % (at least 1 Hz). A factor 2 either way is WARN 01.

cmphz:  ; [hz] measured vs [phz] predicted: CF=1 fail, factor 2 -> warn
        movzx eax,word [phz]
        or eax,eax
        jz .ok
        movzx ebx,word [hz]
        call near_
        jnc .ok
        shl eax,1
        call near_
        jnc .w
        shr eax,2
        call near_
        jnc .w
        stc
        ret
.w:     WARNB 1
.ok:    clc
        ret

near_:  ; |ebx-eax| <= max(eax/50,10) -> CF=0
        push eax
        push ecx
        mov ecx,eax
        sub ecx,ebx
        jns .a
        neg ecx
.a:     push ecx
        xor edx,edx
        mov ecx,50
        div ecx
        pop ecx
        cmp eax,10
        jae .b
        mov eax,10
.b:     cmp ecx,eax
        pop ecx
        pop eax
        ja .f
        clc
        ret
.f:     stc
        ret

; ======================================================================
; S3 internal modes via AH=00 compared with the same mode set via 4F02

; S3 internal modes via INT 10h AH=00 (the BIOS's own numbers, used by S3 drivers in games) against
; the same mode set through 4F02. Only the one pair a public standard defines is tested, VBE 1.2's
; mode 6Ah = VESA 102h; the rest of a BIOS's VESA->S3 map is vendor-specific (no public source defines
; it) and stays out of this tool. On a chip other than the Trio64V2 the BIOS has its own S3 mode
; numbers: INFO.

svga_modes:
        cmp byte [chip],CHIP_T64V2
        jne .info
        mov word [vm],0x102
        mov byte [im],0x6A
        call svga_one
        ret
.info:  TB C_VBE,'S3 modes via AH=00 skipped (other S3 numbers on this chip)'
        call tdots
        mov byte [infoflag],1
        call tend
        ret

; Fail bits: 1 AH=0Fh or 40:49 mode number wrong, 2 registers (extlist) differ from the 4F02 set,
; 4 first/last byte through the window wrong. INFO when 4F01 marks the mode unsupported.

svga_one:
        TB C_S3,'AH=00 '
        mov al,[im]
        call phex2
        PS 'h = VESA '
        mov ax,[vm]
        call phex4
        call flush
        call getinfo
        jc .na
        test byte [mibuf],1
        jnz .ok
.na:    call tdots
        PS 'not supported'
        mov byte [infoflag],1
        jmp .end
.ok:    call presmode
        call flush
        call tdots
        movzx ax,byte [im]
        int 0x10
        call unlock
        mov ah,0x0F
        int 0x10
        and al,0x7F
        cmp al,[im]
        je .a
        FAILB 1
        mov bl,al
        mov bh,[im]
        mov ax,0x0007
        call mm_add
.a:     push es
        xor ax,ax
        mov es,ax
        mov al,[es:0x449]
        pop es
        and al,0x7F
        cmp al,[im]
        je .b
        FAILB 1
.b:     mov si,extlist
        mov cx,EXTN
        mov di,snapA
        call snap
        test byte [mibuf],0x10
        jz .s
        xor ebx,ebx
        call bankrw
        jc .mf
        call lastoff
        call bankrw
        jnc .s
.mf:    FAILB 4
.s:     mov ax,0x4F02
        mov bx,[vm]
        int 0x10
        call unlock
        mov si,extlist
        mov cx,EXTN
        mov di,snapB
        call snap
        mov si,extlist
        mov cx,EXTN
        mov bx,snapA
        mov di,snapB
        mov dx,2
        call cmpsnap
.end:   call tend
        ret

; ======================================================================
; VESA functions (mostly in 640x480x8, mode 101h)

setm:   mov ax,0x4F02
        int 0x10
        push ax
        call unlock
        pop ax
        ret

; More VBE functions, after vesa_func (expected values from the VBE 2.0, VBE/PM 1.0 and VBE/DDC 1.0
; specifications and the Trio64V+ datasheet section 12.2 for the DPMS sync control). Fail and warn bits:
;   4F00 capabilities vs 4F08   1 capability bit 0 (DAC switchable to 8 bits) disagrees with what 4F08
;                               BH=8 does, 2 bit 1 set (controller not VGA compatible)
;   4F04 state masks            1 a size query (CX = 1, 2, 4, 8) failed, gave 0 or more than CX = 0Fh,
;                               2 mask 4 (DAC) restore did not bring DAC entry 7 back, 4 mask 2 (BIOS
;                               data) did not bring the cursor position back, 8 mask 1 (hardware) did
;                               not bring the display start (CR0C/CR0D) back, 10h the DAC-only restore
;                               changed the display start, 20h mask 8 (SVGA) save/restore failed,
;                               40h DL = 3 accepted
;   VBE invalid subfunctions    each must not return 004Fh: 1 4F05 BH=2, 2 4F09 BL=2 and 4 BL=3
;                               (secondary palette, not offered), 8 4F0A BL=1, 10h 4F06 BL=4,
;                               20h 4F07 BL=2, 40h 4F08 BL=2, 80h 4F10 BL=3
;   VBE undefined functions     4F0Bh-4F13h and 4F16h-4F1Fh (not 4F14h, the OEM function): 1 one
;                               returned 004Fh, 2 the mode (4F03) changed
;   4F0A table layout           1 the three code offsets not inside the table (8 up to CX), 2 the port
;                               list or the memory list after it not ended by FFFFh inside the table
;   4F10 power management       INFO when not offered. 1 a state the capabilities offer is refused or
;                               4F10 BL=2 reads back another state, 2 the sync control in SR0D does not
;                               match (standby: HSYNC off, suspend: VSYNC off, off: both, datasheet bits
;                               5-4 and 7-6), 4 back on: SR0D sync bits not 00 or state not 0. The
;                               monitor sees the syncs stop for a moment
;   4F15 DDC EDID               INFO when DDC2 is not offered, WARN 2 when 4F15 is not supported at all
;                               (AL not 4Fh; VBE/DDC is optional, this BIOS has it). WARN 1 the EDID read failed (can be the
;                               monitor or cable), FAIL 2 the 128 bytes read have no EDID header or a
;                               wrong checksum

vesa_more:
        mov bx,0x101
        call setm
        ; ---- capabilities vs 4F08
        TB C_VBE,'4F00 capabilities vs 4F08'
        call tdots
        mov di,palbuf2
        mov dword [di],'VBE2'
        mov ax,0x4F00
        int 0x10
        mov eax,[palbuf2+0x0A]
        mov [tmpw],ax
        PS 'caps '
        mov ax,[tmpw]
        call phex4
        mov ax,0x4F08
        mov bx,0x0800
        int 0x10
        mov [tmpw2],bx
        mov [tmpw3],ax
        mov ax,0x4F08                   ; back to 6 bits
        mov bx,0x0600
        int 0x10
        mov al,[tmpw]
        and al,1                        ; 1: switchable
        xor ah,ah                       ; AH = 1 when 4F08 really set 8 bits
        cmp word [tmpw3],0x004F
        jne .c0
        cmp byte [tmpw2+1],8
        sete ah
.c0:    cmp al,ah
        je .c1
        FAILB 1
.c1:    test byte [tmpw],2
        jz .c2
        FAILB 2
.c2:    call tend
        ; ---- 4F04 state masks
        TB C_VBE,'4F04 state masks'
        call tdots
        mov bx,0x101
        call setm
        mov ax,0x4F04
        xor dl,dl
        mov cx,0x0F
        int 0x10
        mov [tmpw3],bx                  ; size of everything
        mov cx,1
.sz:    push cx
        mov ax,0x4F04
        xor dl,dl
        int 0x10
        pop cx
        cmp ax,0x004F
        jne .szf
        or bx,bx
        jz .szf
        cmp bx,[tmpw3]
        jbe .szn
.szf:   FAILB 1
.szn:   shl cx,1
        cmp cx,0x10
        jb .sz
        ; mask 4: DAC entry 7 = 01 02 03, save, change to 1E 1F 20 and the display start, restore
        mov ax,0x1010
        mov bx,7
        mov dh,1
        mov cx,0x0203
        int 0x10
        mov dl,1
        mov cx,4
        call st4f04
        mov ax,0x1010
        mov bx,7
        mov dh,0x1E
        mov cx,0x1F20
        int 0x10
        mov ax,0x4F07
        xor bx,bx
        xor cx,cx
        mov dx,40
        int 0x10
        call rdstart
        mov [tmpw],ax                   ; start after the change
        mov dl,2
        mov cx,4
        call st4f04
        mov ax,0x1015
        mov bx,7
        int 0x10
        cmp dh,1
        jne .m4f
        cmp cx,0x0203
        je .m4
.m4f:   FAILB 2
.m4:    call rdstart
        cmp ax,[tmpw]
        je .m2
        FAILB 0x10
.m2:    ; mask 2: cursor at row 3, column 5, save, move it, restore
        mov ah,2
        xor bh,bh
        mov dx,0x0305
        int 0x10
        mov dl,1
        mov cx,2
        call st4f04
        mov ah,2
        xor bh,bh
        mov dx,0x0A14
        int 0x10
        mov dl,2
        mov cx,2
        call st4f04
        push es
        xor ax,ax
        mov es,ax
        mov ax,[es:0x450]
        pop es
        cmp ax,0x0305
        je .m1
        FAILB 4
.m1:    ; mask 1: display start 0, save, start at line 40, restore
        mov ax,0x4F07
        xor bx,bx
        xor cx,cx
        xor dx,dx
        int 0x10
        call rdstart
        mov [tmpw],ax
        mov dl,1
        mov cx,1
        call st4f04
        mov ax,0x4F07
        xor bx,bx
        xor cx,cx
        mov dx,40
        int 0x10
        mov dl,2
        mov cx,1
        call st4f04
        call rdstart
        cmp ax,[tmpw]
        je .m8
        FAILB 8
.m8:    mov dl,1                        ; mask 8: save and restore must work
        mov cx,8
        call st4f04
        jne .m8f
        mov ax,0x4F05
        xor bx,bx
        mov dx,5
        int 0x10
        mov dl,2
        mov cx,8
        call st4f04
        je .md
.m8f:   FAILB 0x20
.md:    mov ax,0x4F04
        mov dl,3
        mov cx,0x0F
        int 0x10
        cmp ax,0x004F
        jne .m9
        FAILB 0x40
.m9:    mov bx,0x101
        call setm
        call tend
        ; ---- invalid subfunctions
        TB C_VBE,'VBE invalid subfunctions refused'
        call tdots
        mov bx,0x101
        call setm
        mov si,badsub
.bs:    lodsw
        or ax,ax
        jz .bse
        mov bx,[si]
        mov dl,[si+2]
        add si,3
        push si
        push dx
        xor cx,cx
        xor dx,dx
        mov di,palbuf2
        int 0x10
        pop dx
        pop si
        cmp ax,0x004F
        jne .bs
        mov al,dl
        xor ah,ah
        or [fails],ax
        jmp .bs
.bse:   mov ax,0x4F10                   ; 4F10 BL=3 may have changed nothing, but make sure: on
        mov bx,0x0001
        int 0x10
        call tend
        ; ---- undefined functions
        TB C_VBE,'VBE undefined functions 4F0B-4F1F'
        call tdots
        mov bx,0x101
        call setm
        mov cx,0x0B
.uf:    cmp cx,0x10
        je .un
        cmp cx,0x14
        je .un
        cmp cx,0x15
        je .un
        push cx
        mov ax,0x4F00
        or al,cl
        xor bx,bx
        xor dx,dx
        mov di,palbuf2
        push cx
        xor cx,cx
        int 0x10
        pop cx
        cmp ax,0x004F
        jne .uo
        FAILB 1
        mov ax,cx
        call phex2
        call sp1
.uo:    pop cx
.un:    inc cx
        cmp cx,0x20
        jb .uf
        mov ax,0x4F03
        int 0x10
        and bx,0x3FFF
        cmp bx,0x101
        je .ud
        FAILB 2
.ud:    call tend
        ; ---- 4F0A table
        TB C_VBE,'4F0A table layout'
        call tdots
        call vbe1x
        jc .tx1
        push es
        mov ax,0x4F0A
        xor bl,bl
        int 0x10
        cmp ax,0x004F
        jne .tf
        mov bx,cx                       ; BX = table length
        PS 'size '
        mov ax,bx
        call phex4
        call sp1
        mov si,di                       ; ES:SI = table
        mov cx,3
.to:    mov ax,[es:si]
        cmp ax,8
        jb .tfo
        cmp ax,bx
        jb .tok
.tfo:   FAILB 1
.tok:   add si,2
        loop .to
        mov ax,[es:si]                  ; port and memory list
        or ax,ax
        jz .tx
        mov si,di
        add si,ax
        mov dx,di
        add dx,bx                       ; DX = end of the table
.pl:    cmp si,dx
        jae .tf2
        lodsw
        cmp ax,0xFFFF
        jne .pl
.ml:    cmp si,dx
        jae .tf2
        mov ax,[es:si]
        cmp ax,0xFFFF
        je .tx
        add si,6                        ; 4-byte address, 2-byte length
        jmp .ml
.tf:    FAILB 1
        jmp .tx
.tf2:   FAILB 2
.tx:    pop es
.tx1:   call tend
        ; ---- 4F10
        TB C_VBE,'4F10 power management (DPMS)'
        call tdots
        mov ax,0x4F10
        xor bl,bl
        xor di,di
        push es
        int 0x10
        pop es
        cmp ax,0x004F
        je .pm
        PS 'not offered'
        mov byte [infoflag],1
        jmp .pe
.pm:    mov [tmpw],bx
        PS 'version '
        mov al,[tmpw]
        call phex2
        PS ' states '
        mov al,[tmpw+1]
        call phex2
        call sp1
        mov cl,1                        ; states 1 standby, 2 suspend, 4 off
.ps:    test [tmpw+1],cl
        jz .pn
        push cx
        mov ax,0x4F10
        mov bh,cl
        mov bl,1
        int 0x10
        pop cx
        cmp ax,0x004F
        jne .pf1
        push cx
        mov ax,0x4F10
        mov bx,0xFF02                   ; BH = FFh: a get that does nothing must not pass
        int 0x10
        pop cx
        cmp ax,0x004F
        jne .pf1
        cmp bh,cl
        je .pr
.pf1:   FAILB 1
.pr:    mov al,0x0D                     ; SR0D sync control, expected from the state
        call rdsrx
        mov al,ah
        and al,0x30
        setnz bl                        ; HSYNC forced
        mov al,ah
        and al,0xC0
        setnz bh                        ; VSYNC forced
        test cl,5
        setnz al
        cmp al,bl
        jne .pf2
        test cl,6
        setnz al
        cmp al,bh
        je .pn
.pf2:   FAILB 2
.pn:    shl cl,1
        cmp cl,8
        jb .ps
        mov ax,0x4F10                   ; on
        mov bx,0x0001
        int 0x10
        mov ax,0x4F10
        mov bx,0xFF02
        int 0x10
        cmp ax,0x004F
        jne .pf4
        or bh,bh
        jnz .pf4
        mov al,0x0D
        call rdsrx
        test ah,0xF0
        jz .pe
.pf4:   FAILB 4
.pe:    mov bx,0x101
        call setm
        call tend
        ; ---- 4F15
        TB C_VBE,'4F15 DDC EDID'
        call tdots
        mov ax,0x4F15
        xor bl,bl
        xor cx,cx
        xor di,di
        push es
        int 0x10
        pop es
        cmp al,0x4F
        je .dq
        PS 'not supported (AL='         ; VBE/DDC is optional, but this BIOS has it
        call phex2
        PS ') '
        WARNB 2
        jmp .de
.dq:    cmp ax,0x004F
        jne .dn
        mov [tmpw],bx
        PS 'caps '
        mov ax,[tmpw]
        call phex4
        call sp1
        test byte [tmpw],2
        jnz .dr
.dn:    PS 'DDC2 not offered'
        mov byte [infoflag],1
        jmp .de
.dr:    mov di,palbuf2
        mov cx,128
        xor al,al
        rep stosb
        mov ax,0x4F15
        mov bl,1
        xor cx,cx
        xor dx,dx
        mov di,palbuf2
        int 0x10
        cmp ax,0x004F
        je .dh
        PS 'read '
        call phex4
        WARNB 1
        jmp .de
.dh:    mov si,palbuf2
        cmp dword [si],0xFFFFFF00
        jne .df
        cmp dword [si+4],0x00FFFFFF
        jne .df
        mov cx,128
        xor ah,ah
.ds:    lodsb
        add ah,al
        loop .ds
        or ah,ah
        jnz .df
        PS 'EDID ok, ID '
        mov ax,[palbuf2+8]
        xchg al,ah
        call phex4
        jmp .de
.df:    FAILB 2
.de:    call tend
        call t4f14
        call tvco
        ret

; DCLK VCO at every refresh rate (the mode tests check it at the default rates only). For every mode
; of 4F00h (text too) and every rate its 4F14h BH=02h list gives: the rate set with 4F14h BH=00h, the
; mode with 4F02h, then SR12/SR13 read back. Fail bits:
;   1 VCO outside the datasheet range [vcodsmin]-[vcomax] (135-270 MHz, 135-340 MHz on the Trio64V2;
;     PLL-1, V2-PLL-1), 2 the refresh registers CR41, CR52, CR6B not as before afterwards (they are
;     written back directly), 4 PLL code outside the datasheet: N = 0 or M = 0 (PLL-2), or on the
;     Trio64V2 a reserved R code in SR12 bits 7-5 (only 100b of the codes with bit 7 set is defined,
;     V2-PLL-3)
; warn bits: 8 VCO inside the datasheet range but below [vcomin] ([vcomin] = [vcodsmin] = 135 MHz on
;   every chip, so never; the books word the range as 'should', PLL-1/V2-PLL-2)
; The first bad or warned rates are listed as mode@Hz.
;   INFO when the BIOS has no 4F14h (BL=00h returns AL other than 4Fh)
; The monitor sees every rate of every mode (up to 85 Hz at 1280x1024); an LCD may show out of range.

tvco:   TB C_S3,'DCLK VCO at every refresh rate'
        call tdots
        mov ax,0x4F14                   ; the rates come from 4F14h BH=2: INFO without 4F14h (the
        xor bx,bx                       ; default rates are checked with every VESA mode)
        int 0x10
        cmp al,0x4F
        je .go
        PS 'no 4F14 rate list'
        mov byte [infoflag],1
        jmp tend
.go:
        call unlock
        RC 0x41
        mov [r41],al
        RC 0x52
        mov [r52],al
        RC 0x6B
        mov [r6b],al
        mov di,palbuf2
        mov dword [di],'VBE2'
        mov ax,0x4F00
        int 0x10
        push ds                         ; the mode list to dsl
        lds si,[palbuf2+0x0E]
        push cs
        pop es
        mov di,dsl
        mov cx,120
.ml:    lodsw
        stosw
        cmp ax,0xFFFF
        je .mle
        loop .ml
        mov word [es:di],0xFFFF
.mle:   pop ds
        mov word [vi],0                 ; rates checked
        mov byte [tmpb],0               ; bad ones listed
        mov si,dsl
.m:     lodsw
        cmp ax,0xFFFF
        je .done
        mov [vm],ax
        push si
        mov cx,ax
        mov ax,0x4F01
        mov di,mibuf
        int 0x10
        cmp ax,0x004F
        jne .mn
        test byte [mibuf],0x01          ; supported (graphics and the 132-column text modes)
        jz .mn
        xor dx,dx
.r:     push dx
        mov ax,0x4F14                   ; BH=2: rate DX of the mode
        mov bx,0x0201
        mov cx,[vm]
        int 0x10
        mov [tmpw],di
        mov [tmpw2],dx
        pop dx
        cmp ax,0x004F
        jne .mn
        mov ax,0x4F14                   ; set it
        mov bx,0x0001
        mov cx,[vm]
        mov di,[tmpw]
        int 0x10
        mov ax,0x4F02
        mov bx,[vm]
        int 0x10
        cmp ax,0x004F
        jne .rn
        inc word [vi]
        mov dx,0x3CC
        in al,dx
        and al,0x0C
        cmp al,0x0C                     ; DCLK from the PLL (clock select 3)
        jne .rn
        mov al,0x12
        call rdsrx
        push ax
        mov al,0x13
        call rdsrx
        pop bx
        mov al,bh                       ; AL = SR12 (N, R), AH = SR13 (M)
        test al,0x1F                    ; N = 0 or M = 0 (PLL-2)
        jz .pc
        test ah,0x7F
        jz .pc
        call rcheck                     ; reserved R code (V2-PLL-3)
        jnc .r0
.pc:    FAILB 4
        jmp .lst
.r0:    call pllcalc
        mov eax,[vco]
        cmp eax,[vcodsmin]              ; outside the datasheet range: FAIL
        jb .bad
        cmp eax,[vcomax]
        ja .bad
        cmp eax,[vcomin]                ; inside it, below [vcomin]: WARN (never with 135 MHz)
        jae .rn
        WARNB 8
        jmp .lst
.bad:   FAILB 1
.lst:   cmp byte [tmpb],6
        jae .rn
        inc byte [tmpb]
        PS ' '
        mov ax,[vm]
        call phex4
        mov al,'@'
        call putc
        movzx eax,word [tmpw]
        call pdec
.rn:    mov dx,[tmpw2]
        or dx,dx
        jnz .r
.mn:    pop si
        jmp .m
.done:  call unlock                     ; the refresh registers back as found
        mov dx,0x3D4
        mov al,0x41
        mov ah,[r41]
        out dx,ax
        mov al,0x52
        mov ah,[r52]
        out dx,ax
        mov al,0x6B
        mov ah,[r6b]
        out dx,ax
        RC 0x41
        cmp al,[r41]
        jne .rf
        RC 0x52
        cmp al,[r52]
        jne .rf
        RC 0x6B
        cmp al,[r6b]
        je .re
.rf:    FAILB 2
.re:    mov ax,3
        int 0x10
        PS ' '
        movzx eax,word [vi]
        call pdec
        PS ' rates'
        call tend
        ret

; S3 OEM functions AX=4F14h (no S3 document at hand: each result is checked against an independent
; source, the PCI configuration, 4F00h, 4F01h and the refresh measured from the retrace).
;   INFO when BL=00h returns AL other than 4Fh (the BIOS has no 4F14h)
;   1 BL=00h query: AX=004Fh, DI = the PCI device ID, SI = video memory in 64 KB units as 4F00h says
;   2 BL=02h BH=02h mode list (DX = index, returns CX = mode, DX = next index, 0 after the last): the
;     modes of the 4F00h list that 4F01h marks as supported, in its order
;   4 BL=02h BH=03h for each of them: EDI = XRes << 16 | YRes and SI bits 7-0 = bits per pixel, as
;     4F01h (graphics modes)
;   8 BL=01h refresh for 101h, 103h, 105h, 107h (those 4F01h marks as supported: not 107h with 1 MB):
;     every rate of the BH=02h list (DX index, DI Hz) is accepted by BH=00h (CX mode, DI Hz) and read
;     back by BH=01h
;  10 the mode set after BH=00h runs at that rate: measured within 1.5 Hz (interlaced rates below
;     50 Hz: twice the rate, the field rate)
;  20 the rates read at the start written back: CR41, CR52 and CR6B as before the test
; The monitor sees every rate of these modes (up to 85 Hz, 1280x1024 at 43 Hz interlaced); an LCD may
; show out of range for a moment.

t4f14:  TB C_S3,'4F14 S3 OEM functions'
        call tdots
        mov ax,0x4F14
        xor bx,bx
        int 0x10
        cmp al,0x4F                     ; an extension: a BIOS without it (the Trio64V+ BIOS 1.03)
        je .q0                          ; is INFO
        PS 'not offered'
        mov byte [infoflag],1
        jmp tend
.q0:    cmp ax,0x004F
        jne .q1
        mov [tmpw],di
        mov [tmpw2],si
        push di
        mov ax,0xB102                   ; PCI BIOS: find 5333:DI, the device ID 4F14h reports
        mov cx,[tmpw]
        mov dx,0x5333
        xor si,si
        int 0x1A
        pop di
        jc .q1
        or ah,ah
        jnz .q1
        mov di,palbuf2                  ; 4F00h: memory and mode list
        mov dword [di],'VBE2'
        mov ax,0x4F00
        int 0x10
        mov ax,[palbuf2+0x12]
        cmp ax,[tmpw2]
        je .q2
.q1:    FAILB 1
.q2:    push ds                         ; copy the 4F00h mode list to dsl (up to 120 modes)
        lds si,[palbuf2+0x0E]
        push cs
        pop es
        mov di,dsl
        mov cx,120
.ml:    lodsw
        stosw
        cmp ax,0xFFFF
        je .mle
        loop .ml
        mov word [es:di],0xFFFF
.mle:   pop ds
        mov si,dsl                      ; BH=2 enumerates the same list, BH=3 matches 4F01h
        xor dx,dx
.en:    call oemskip                    ; SI past the modes 4F01h marks as not supported
        push si
        push dx
        mov ax,0x4F14
        mov bx,0x0202
        int 0x10
        pop bx                          ; BX = index asked
        pop si
        cmp ax,0x004F
        jne .enf
        cmp cx,[si]
        jne .enf
        add si,2
        push dx
        push si
        call oemres
        pop si
        pop dx
        jz .enn
        or word [fails],4
.enn:   or dx,dx
        jnz .en
        call oemskip
        cmp word [si],0xFFFF            ; the list ended where 4F00h's does
        je .rf
.enf:   FAILB 2
.rf:    call unlock                     ; refresh control
        RC 0x41
        mov [r41],al
        RC 0x52
        mov [r52],al
        RC 0x6B
        mov [r6b],al
        mov si,oemmodes
.rm:    lodsw
        or ax,ax
        jz .rr
        mov [vm],ax
        push si
        mov cx,ax                       ; a mode 4F01h marks as not supported (1 MB: 107h) is skipped:
        mov di,mibuf                    ; the BIOS refuses its rates, rightly
        mov ax,0x4F01
        int 0x10
        pop si
        test byte [mibuf],1
        jz .rm
        push si
        mov ax,0x4F14                   ; the rate in use, for the end
        mov bx,0x0101
        mov cx,[vm]
        int 0x10
        pop si
        mov [si-2+oemorig-oemmodes],di
        push si
        xor dx,dx
.rl:    push dx
        mov ax,0x4F14                   ; BH=2: rate DX
        mov bx,0x0201
        mov cx,[vm]
        int 0x10
        mov [tmpw],di                   ; Hz
        mov [tmpw2],dx                  ; next index
        pop dx
        cmp ax,0x004F
        jne .rf8
        mov ax,0x4F14                   ; BH=0: set it
        xor bh,bh
        mov bl,1
        mov cx,[vm]
        mov di,[tmpw]
        int 0x10
        cmp ax,0x004F
        jne .rf8
        mov ax,0x4F14                   ; BH=1: read it back
        mov bx,0x0101
        mov cx,[vm]
        int 0x10
        cmp di,[tmpw]
        jne .rf8
        mov ax,0x4F02
        mov bx,[vm]
        int 0x10
        call measure                    ; AX = Hz x 10
        mov bx,[tmpw]
        cmp bx,50
        jae .r1
        shl bx,1                        ; interlaced: field rate
.r1:    imul bx,bx,10
        sub ax,bx
        jns .r2
        neg ax
.r2:    cmp ax,15
        jbe .rn
        or word [fails],0x10
        PS ' '
        mov ax,[vm]
        call phex4
        mov al,'@'
        call putc
        movzx eax,word [tmpw]
        call pdec
        jmp .rn
.rf8:   or word [fails],8
.rn:    mov dx,[tmpw2]
        or dx,dx
        jnz .rl
        pop si
        jmp .rm
.rr:    mov si,oemmodes                 ; the rates of the start back
.rb:    lodsw
        or ax,ax
        jz .rc
        mov cx,ax
        mov di,[si-2+oemorig-oemmodes]
        push si
        mov ax,0x4F14
        mov bx,0x0001
        int 0x10
        pop si
        jmp .rb
.rc:    call unlock
        RC 0x41
        cmp al,[r41]
        jne .rf20
        RC 0x52
        cmp al,[r52]
        jne .rf20
        RC 0x6B
        cmp al,[r6b]
        je .re
.rf20:  FAILB 0x20
.re:    mov ax,3
        int 0x10
        call tend
        ret

; SI in dsl: skip the modes whose 4F01h ModeAttributes bit 0 is clear (not supported with this
; memory or monitor); keeps DX

oemskip:
        push dx
.l:     mov cx,[si]
        cmp cx,0xFFFF
        je .r
        mov di,mibuf
        mov ax,0x4F01
        int 0x10
        test byte [mibuf],1
        jnz .r
        add si,2
        jmp .l
.r:     pop dx
        ret

; CX = mode: 4F14h BL=02h BH=03h against 4F01h; ZF=1 when equal (or a text mode, not compared)

oemres: push cx
        mov di,mibuf
        mov ax,0x4F01
        int 0x10
        pop cx
        test byte [mibuf],0x10          ; text mode: XRes/YRes in characters, not compared
        jz .t
        mov ax,0x4F14
        mov bx,0x0302
        int 0x10
        cmp ax,0x004F
        jne .x
        mov eax,edi
        shr eax,16
        cmp ax,[mibuf+0x12]             ; XRes
        jne .x
        cmp di,[mibuf+0x14]             ; YRes
        jne .x
        mov ax,si
        cmp al,[mibuf+0x19]             ; BitsPerPixel
        ret
.t:     xor ax,ax
.x:     ret

oemmodes dw 0x101, 0x103, 0x105, 0x107, 0
oemorig  dw 0, 0, 0, 0
r41     db 0
r52     db 0
r6b     db 0
dsl     times 122 dw 0

; 4F04 DL (1 save, 2 restore) with mask CX into [scrseg]:0. ZF=1 when it returned 004Fh.

st4f04: push es
        mov es,[scrseg]
        xor bx,bx
        mov ax,0x4F04
        int 0x10
        pop es
        cmp ax,0x004F
        ret

; AX = display start address CR0C:CR0D (CRTC at 3D4h)

rdstart:
        push dx
        mov dx,0x3D4
        mov al,0x0C
        out dx,al
        inc dx
        in al,dx
        mov ah,al
        dec dx
        mov al,0x0D
        out dx,al
        inc dx
        in al,dx
        pop dx
        ret

; Sequencer register AL -> AH with SR08 = 06h (unlocks SR09-SR18), SR08 and the index put back

rdsrx:  push dx
        push bx
        mov bl,al
        mov dx,0x3C4
        in al,dx
        push ax
        mov al,0x08
        out dx,al
        inc dx
        in al,dx
        mov bh,al                       ; SR08 as found
        mov al,0x06
        out dx,al
        dec dx
        mov al,bl
        out dx,al
        inc dx
        in al,dx
        mov bl,al
        dec dx
        mov al,0x08
        mov ah,bh
        out dx,ax
        pop ax
        out dx,al
        mov ah,bl
        pop bx
        pop dx
        ret

badsub: ;   AX      BX      fail bit
        dw 0x4F05, 0x0200
        db 1
        dw 0x4F09, 0x0002
        db 2
        dw 0x4F09, 0x0003
        db 4
        dw 0x4F0A, 0x0001
        db 8
        dw 0x4F06, 0x0004
        db 0x10
        dw 0x4F07, 0x0002
        db 0x20
        dw 0x4F08, 0x0002
        db 0x40
        dw 0x4F10, 0x0003
        db 0x80
        dw 0

; VBE functions in 640x480x8 (101h). Fail bits per test:
;   invalid mode 17Fh   1 4F01 accepted, 2 4F02 accepted, 4 current mode changed
;   clear / D15         1 memory cleared despite D15, 2 not cleared without it
;   4F05 + WinFuncPtr   1 get bank, 2 no WinFuncPtr, 4 far call does not switch, 8 get after far call
;                       (the gets start with DX = FFFFh and must return AX = 004Fh, so a no-op fails;
;                       the same for the 4F07 and 4F10 gets: CX/DX, BH = FFh first)
;   4F06                1 set 1024 pixels (or CR13/CR51 pitch), 2 set 2048 bytes,
;                       4 BL=3 maximum not min(8184, memory / 480) rounded down to 8 (p8 fix)
;   4F07                1 start address (CR0C/CR0D/CR69 bits 3-0) or read back, 4 wait-for-retrace set
;   4F09                1 set, 2 get differs, 4 DAC hardware differs, 8 set during retrace
;   4F04 round trip     1 save/restore failed, 2 registers differ, 4 DAC entry, 8 mode not 101h
; Then the 2 MB VRAM test (unless /Q) and the banked/LFB cross check.

vesa_func:
        mov word [vm],0x101
        call getinfo
        ; invalid mode
        TB C_VBE,'4F01/4F02 reject invalid mode 17Fh'
        call tdots
        mov bx,0x101
        call setm
        mov ax,0x4F01
        mov cx,0x17F
        mov di,dsbuf
        int 0x10
        cmp ax,0x004F
        jne .a
        FAILB 1
.a:     mov ax,0x4F02
        mov bx,0x17F
        int 0x10
        cmp ax,0x004F
        jne .b
        FAILB 2
.b:     mov ax,0x4F03
        int 0x10
        and bx,0x3FFF
        cmp bx,0x101
        je .c
        FAILB 4
.c:     call tend
        ; clear / don't clear
        TB C_VBE,'4F02 clear / D15 keep memory'
        call tdots
        mov bx,0x101
        call setm
        call marks
        mov bx,0x8101
        call setm
        mov ax,0x4F03
        int 0x10
        mov [tmpw],bx
        PS '4F03='
        mov ax,[tmpw]
        call phex4
        call sp1
        call markchk
        cmp eax,0x55AA33CC
        jne .d1
        cmp edx,0x0FF0C33C
        je .d2
.d1:    FAILB 1
.d2:    mov bx,0x101
        call setm
        call markchk
        or eax,edx
        jz .d3
        FAILB 2
.d3:    call tend
        ; banking
        TB C_VBE,'4F05 bank set/get + WinFuncPtr'
        call tdots
        mov bx,0x101
        call setm
        mov ax,0x4F05
        xor bx,bx
        mov dx,7
        int 0x10
        mov ax,0x4F05
        mov bx,0x0100
        mov dx,0xFFFF                   ; a get that does nothing must not pass
        int 0x10
        cmp ax,0x004F
        jne .e0
        cmp dx,7
        je .e
.e0:    FAILB 1
.e:     mov eax,[mibuf+0x0C]
        or eax,eax
        jnz .e1
        FAILB 2
        jmp .e3
.e1:    mov [winfn],eax
        xor bx,bx
        mov dx,9
        call far [winfn]
        push es
        mov ax,0xA000
        mov es,ax
        mov dword [es:0x10],0x13579BDF
        pop es
        mov si,8
        call setbank
        push es
        mov ax,0xA000
        mov es,ax
        mov dword [es:0x10],0x2468ACE0
        pop es
        xor bx,bx
        mov dx,9
        call far [winfn]
        push es
        mov ax,0xA000
        mov es,ax
        mov eax,[es:0x10]
        pop es
        cmp eax,0x13579BDF
        je .e2
        FAILB 4
.e2:    mov ax,0x4F05
        mov bx,0x0100
        mov dx,0xFFFF
        int 0x10
        cmp ax,0x004F
        jne .e2f
        cmp dx,9
        je .e3
.e2f:
        FAILB 8
.e3:    call tend
        ; logical scan line
        TB C_VBE,'4F06 logical width 1024/2048/max'
        call tdots
        mov bx,0x101
        call setm
        mov ax,0x4F06
        xor bl,bl
        mov cx,1024
        int 0x10
        cmp ax,0x004F
        jne .f1
        cmp bx,1024
        jne .f1
        cmp cx,1024
        jne .f1
        cmp dx,480
        jb .f1
        mov [tmpw],dx
        PS 'lines '
        movzx eax,word [tmpw]
        call pdec
        call sp1
        mov word [mibuf+0x10],1024      ; datasheet pitch from CR13/CR51
        call rdall
        call pitchreg
        cmp ax,1024
        je .f2
.f1:    FAILB 1
.f2:    call vbeq                       ; BL=2 and BL=3 are VBE 2.0
        jnc .f2a
        PS 'BL=2/3 not in VBE 1.x '
        jmp .f6
.f2a:   mov ax,0x4F06
        mov bl,2
        mov cx,2048
        int 0x10
        cmp ax,0x004F
        jne .f3
        cmp bx,2048
        jne .f3
        cmp cx,2048
        je .f4
.f3:    FAILB 2
.f4:    mov ax,0x4F06
        mov bl,3
        int 0x10
        mov [tmpw],bx
        mov [tmpw2],cx
        cmp ax,0x004F
        jne .f5
        PS 'max '
        movzx eax,word [tmpw]
        call pdec
        mov al,'/'
        call putc
        movzx eax,word [tmpw2]
        call pdec
        movzx eax,word [banks]          ; expected: min(8184, memory / 480 lines) rounded to 8, pixels = bytes at 8 bpp
        shl eax,16
        xor edx,edx
        mov ecx,480
        div ecx
        cmp eax,8184
        jbe .f4a
        mov eax,8184
.f4a:   and al,0xF8
        cmp ax,[tmpw]
        jne .f5
        cmp ax,[tmpw2]
        je .f6
.f5:    FAILB 4                         ; VBE 2.0 'get maximum scan line length' wrong
.f6:    mov ax,0x4F06
        xor bl,bl
        mov cx,640
        int 0x10
        mov word [mibuf+0x10],640
        call tend
        ; display start
        TB C_VBE,'4F07 start incl. CR69 above 256K'
        call tdots
        mov bx,0x101
        call setm
        mov cx,8
        mov dx,100
        call startchk
        xor cx,cx
        mov dx,3000
        call startchk
        call vbeq                       ; BL=80h (set during retrace) is VBE 2.0
        jc .g1
        mov ax,0x4F07
        mov bx,0x0080
        xor cx,cx
        xor dx,dx
        int 0x10
        cmp ax,0x004F
        je .g1
        FAILB 4
.g1:    call tend
        ; palette
        TB C_VBE,'4F09 256 entries, DAC readback'
        call tdots
        call vbe1x
        jc .p7
        mov bx,0x101
        call setm
        mov di,palbuf
        xor cx,cx
.p:     mov al,cl
        and al,0x3F
        stosb
        mov al,cl
        shr al,2
        stosb
        mov al,cl
        xor al,0x2A
        and al,0x3F
        stosb
        xor al,al
        stosb
        inc cx
        cmp cx,256
        jb .p
        mov ax,0x4F09
        xor bl,bl
        mov cx,256
        xor dx,dx
        mov di,palbuf
        int 0x10
        cmp ax,0x004F
        je .p1
        FAILB 1
.p1:    mov di,palbuf2
        mov cx,512
        xor ax,ax
        rep stosw
        mov ax,0x4F09
        mov bl,1
        mov cx,256
        xor dx,dx
        mov di,palbuf2
        int 0x10
        mov si,palbuf
        mov di,palbuf2
        mov cx,256
.p2:    mov eax,[si]
        xor eax,[di]
        and eax,0x00FFFFFF
        jz .p3
        FAILB 2
.p3:    add si,4
        add di,4
        loop .p2
        mov di,dacbuf                   ; hardware: R,G,B order
        xor al,al
        mov cx,256
        call dacread
        mov si,palbuf
        mov di,dacbuf
        mov cx,256
.p4:    mov al,[si+2]
        cmp al,[di]
        jne .p5
        mov al,[si+1]
        cmp al,[di+1]
        jne .p5
        mov al,[si]
        cmp al,[di+2]
        je .p6
.p5:    FAILB 4
.p6:    add si,4
        add di,3
        loop .p4
        mov ax,0x4F09
        mov bl,0x80
        mov cx,1
        mov dx,3
        mov di,palbuf
        int 0x10
        cmp ax,0x004F
        je .p7
        FAILB 8
.p7:    call tend
        ; save / restore
        TB C_VBE,'4F04 save/restore round trip'
        call tdots
        mov bx,0x101
        call setm
        mov ax,0x4F07
        xor bx,bx
        xor cx,cx
        mov dx,40
        int 0x10
        mov ax,0x1010
        mov bx,7
        mov dh,1
        mov cx,0x0203
        int 0x10
        mov si,extlist
        mov cx,EXTN
        mov di,snapA
        call snap
        RC 0x0C
        mov [tmpw],ax
        RC 0x0D
        mov [tmpw+1],al
        push es
        mov es,[scrseg]
        xor bx,bx
        mov ax,0x4F04
        mov dl,1
        mov cx,0x0F
        int 0x10
        pop es
        cmp ax,0x004F
        je .r1
        FAILB 1
.r1:    mov ax,3
        int 0x10
        push es
        mov es,[scrseg]
        xor bx,bx
        mov ax,0x4F04
        mov dl,2
        mov cx,0x0F
        int 0x10
        pop es
        cmp ax,0x004F
        je .r2
        FAILB 1
.r2:    call unlock
        mov si,extlist
        mov cx,EXTN
        mov di,snapB
        call snap
        mov si,extlist
        mov cx,EXTN
        mov bx,snapB
        mov di,snapA
        mov dx,2
        call cmpsnap
        mov ax,0x1015
        mov bx,7
        int 0x10
        cmp dh,1
        jne .r3
        cmp cx,0x0203
        je .r4
.r3:    FAILB 4
.r4:    mov ax,0x4F03
        int 0x10
        and bx,0x3FFF
        cmp bx,0x101
        je .r5
        FAILB 8
.r5:    call tend
        ; VRAM test
        cmp byte [quick],1
        jne .vt
        SKIPL C_S3,'VRAM test','option /Q'
        jmp .nv
.vt:    call vram_test
.nv:    call lfb_cross
        mov ax,3
        int 0x10
        ret

pitchreg:                               ; from rdall values -> AX bytes per line
        movzx ax,byte [q_r13]
        mov bl,[q_r51]
        shr bl,4
        and bl,3
        jz .1
        mov ah,bl
        jmp .2
.1:     test byte [q_r43],4
        jz .2
        mov ah,1
.2:     mov cx,8
        test byte [q_r31],8
        jnz .3
        mov cx,4
.3:     mul cx
        ret

; 4F07 to (x, y): CR0C/CR0D/CR69 must hold (y*640+x)/4 and 4F07 BL=1 must return x and y.

startchk:                               ; CX=x DX=y in 101h, pitch 640
        mov [tmpw],cx
        mov [tmpw2],dx
        mov ax,0x4F07
        xor bx,bx
        int 0x10
        cmp ax,0x004F
        jne .f
        RC 0x0D
        movzx ebx,al
        RC 0x0C
        mov bh,al
        RC 0x69
        and eax,0x0F
        shl eax,16
        or ebx,eax
        shl ebx,2                       ; dword units (CR31.3)
        movzx eax,word [tmpw2]
        imul eax,eax,640
        movzx ecx,word [tmpw]
        add eax,ecx
        and eax,0xFFFFFFFC
        cmp eax,ebx
        jne .f
        mov ax,0x4F07
        mov bx,1
        mov cx,0xFFFF                   ; a get that does nothing must not pass
        mov dx,cx
        int 0x10
        cmp ax,0x004F
        jne .f
        cmp cx,[tmpw]
        jne .f
        cmp dx,[tmpw2]
        jne .f
        ret
.f:     FAILB 1
        PS 'y='
        movzx eax,word [tmpw2]
        call pdec
        call sp1
        ret

marks:  xor si,si
        call setbank
        push es
        mov ax,0xA000
        mov es,ax
        mov dword [es:0],0x55AA33CC
        pop es
        mov si,[banks]
        dec si
        call setbank
        push es
        mov ax,0xA000
        mov es,ax
        mov dword [es:0xFFFC],0x0FF0C33C
        pop es
        ret

markchk:                                ; -> EAX, EDX
        xor si,si
        call setbank
        push es
        mov ax,0xA000
        mov es,ax
        mov eax,[es:0]
        pop es
        push eax
        mov si,[banks]
        dec si
        call setbank
        push es
        mov ax,0xA000
        mov es,ax
        mov edx,[es:0xFFFC]
        pop es
        pop eax
        ret

; All VRAM through the banks with two patterns (address XOR 5AA5C33Ch, then inverted), written fully
; before reading: catches MCLK too fast for the RAM and bank aliasing. Fail bit 1, the error count and
; the first bad address are printed. Expect 0 errors at the MCLK POST set (within the datasheet range
; for the memory type).

vram_test:
        TB C_S3,'VRAM all banks, 2 patterns (MCLK)'
        call tdots
        mov bx,0x101
        call setm
        mov dword [vrerr],0
        mov dword [vpat],0
.pat:   xor si,si                       ; write
.wb:    call setbank
        push es
        mov ax,0xA000
        mov es,ax
        xor di,di
        movzx ebx,si
        shl ebx,16
.w:     mov eax,ebx
        or ax,di
        xor eax,0x5AA5C33C
        xor eax,[vpat]
        mov [es:di],eax
        add di,4
        jnz .w
        pop es
        inc si
        cmp si,[banks]
        jb .wb
        xor si,si                       ; verify
.rb:    call setbank
        push es
        mov ax,0xA000
        mov es,ax
        xor di,di
        movzx ebx,si
        shl ebx,16
.r:     mov eax,ebx
        or ax,di
        xor eax,0x5AA5C33C
        xor eax,[vpat]
        cmp [es:di],eax
        je .n
        cmp dword [vrerr],16            ; /V: the first 16 mismatches
        jae .v1
        pushad
        mov ebx,eax
        mov ecx,[es:di]
        movzx eax,si
        shl eax,16
        mov ax,di
        call vmem
        popad
.v1:    cmp dword [vrerr],0
        jne .n2
        mov ecx,ebx
        or cx,di
        mov [vfirst],ecx
.n2:    inc dword [vrerr]
.n:     add di,4
        jnz .r
        pop es
        inc si
        cmp si,[banks]
        jb .rb
        cmp dword [vpat],0
        jne .done
        mov dword [vpat],0xFFFFFFFF
        jmp .pat
.done:  movzx eax,word [banks]
        shl eax,6
        call pdec
        PS 'KB '
        cmp dword [vrerr],0
        je .ok
        FAILB 1
        mov eax,[vrerr]
        call pdec
        PS ' errors, first at '
        mov eax,[vfirst]
        shr eax,16
        call phex4
        mov eax,[vfirst]
        call phex4
.ok:    call tend
        ret

; banked write at bank 5 visible through the LFB, LFB write at the end visible through banks. A SKIP
; line when 4F01 offers 101h no linear frame buffer (ModeAttributes bit 7; VBE 1.x BIOSes)

; The banked window and the LFB must be the same memory: write at bank 5 and read through the LFB,
; write the last 256 bytes through the LFB and read through the last bank. Fail bits 1 and 2;
; WARN 01 when INT 15h AH=87h is not available.

lfb_cross:
        mov ax,0x4F01                   ; an LFB for 101h at all?
        mov cx,0x101
        mov di,mibuf
        int 0x10
        cmp ax,0x004F
        jne .nolfb
        test byte [mibuf],0x80
        jnz .go
.nolfb: SKIPL C_VBE,'Banked window and LFB same memory','no linear frame buffer in 101h (4F01)'
        ret
.go:    TB C_VBE,'Banked window and LFB same memory'
        call tdots
        mov bx,0x101
        call setm
        mov si,5
        call setbank
        push es
        mov ax,0xA000
        mov es,ax
        mov di,0x100
        mov cx,64
        mov eax,0x10203040
.w:     stosd
        add eax,0x01010101
        loop .w
        pop es
        mov bx,0xC101
        call setm
        mov eax,[mibuf+0x28]
        add eax,0x50100
        mov [lfbsrc],eax
        call bufphys
        mov edx,eax                     ; dst = cmpbuf
        mov eax,[lfbsrc]
        mov cx,128
        call xfer
        jc .x
        mov si,cmpbuf
        mov cx,64
        mov eax,0x10203040
.c:     cmp [si],eax
        jne .f1
        add eax,0x01010101
        add si,4
        loop .c
        jmp .lw
.f1:    FAILB 1
.lw:    mov di,cmpbuf                   ; LFB write at the last 256 bytes
        mov cx,64
        mov eax,0xA0B0C0D0
.w2:    stosd
        add eax,0x00010203
        loop .w2
        movzx edx,word [banks]
        shl edx,16
        sub edx,256
        add edx,[mibuf+0x28]
        call bufphys
        mov cx,128
        call xfer
        jc .x
        mov bx,0x8101
        call setm
        mov si,[banks]
        dec si
        call setbank
        push es
        mov ax,0xA000
        mov es,ax
        mov di,0xFF00
        mov cx,64
        mov eax,0xA0B0C0D0
.c2:    cmp [es:di],eax
        jne .f2
        add eax,0x00010203
        add di,4
        loop .c2
        pop es
        jmp .e
.f2:    pop es
        FAILB 2
        jmp .e
.x:     PS 'INT 15h AH=87 failed '
        WARNB 1
.e:     call tend
        ret

; ======================================================================
; Bench observations for the card questions (#200). The 4F07 wrap and the planar CR6A pages
; always run (plain BIOS behaviour, quick); the SR18 bit 6 stress needs /U and the retention check
; /N, a SKIP line without them.

bench_more:
        PS 13,10,'--- Bench observations (#200) ---',13,10
        call lut_stress
        call retention
        call start_wrap
        call planar_pages
        mov ax,3
        int 0x10
        ret

; /B: CR31 bit 2 (the 16-bit VGA bus, spec-b MQ-8 of #200) set for the run; cleanup puts it back
; before the mode 03 comparison (CR31 is in the state list).

cr31_bset:
        call unlock
        mov dx,0x3D4
        mov al,0x31
        out dx,al
        inc dx
        in al,dx
        mov [cr31_0],al
        or al,4
        out dx,al
        ret

cr31_brestore:
        cmp byte [busbit],1
        jne .x
        call unlock
        mov dx,0x3D4
        mov al,0x31
        out dx,al
        inc dx
        mov al,[cr31_0]
        out dx,al
.x:     ret

; The VRAM pattern of lut_pat (address XOR 5AA5C33Ch, as the VRAM test) written once and verified
; with [vrerr] counting the mismatches. Shared by the SR18 stress and the retention check.

lut_pat:
        xor si,si
.wb:    call setbank
        push es
        mov ax,0xA000
        mov es,ax
        xor di,di
        movzx ebx,si
        shl ebx,16
.w:     mov eax,ebx
        or ax,di
        xor eax,0x5AA5C33C
        mov [es:di],eax
        add di,4
        jnz .w
        pop es
        inc si
        cmp si,[banks]
        jb .wb
        ret

lut_chk:
        mov dword [vrerr],0
        xor si,si
.rb:    call setbank
        push es
        mov ax,0xA000
        mov es,ax
        xor di,di
        movzx ebx,si
        shl ebx,16
.r:     mov eax,ebx
        or ax,di
        xor eax,0x5AA5C33C
        cmp [es:di],eax
        je .n
        inc dword [vrerr]
.n:     add di,4
        jnz .r
        pop es
        inc si
        cmp si,[banks]
        jb .rb
        ret

; SR18 bit 6 (the 1-DCLK LUT write cycle, spec-a Q7 of #200): in 101h the VRAM pattern is written
; once, then for SR18 bit 6 cleared and set a burst of 64 palette loads runs (256 entries each, as
; fast as the DAC takes them) and the pattern is verified. Fail bit 1 with the error count per
; value; SR18 is put back as found. Without /U a SKIP line.

lut_stress:
        cmp byte [lutsw],1
        je .go
        SKIPL C_S3,'SR18 bit 6 palette load stress','option /U'
        ret
.go:    TB C_S3,'SR18 bit 6 palette load stress (LUT writes vs VRAM)'
        call tdots
        mov bx,0x101
        call setm
        call unlock
        mov dx,0x3C4
        mov al,0x18
        out dx,al
        inc dx
        in al,dx
        mov [sr18_0],al
        call lut_pat
        mov byte [lutv],0
.l:     call lut_sr18                     ; SR18 bit 6 = [lutv]
        mov cx,64                         ; the burst: 64 palette loads
.p:     push cx
        mov dx,0x3C8
        xor al,al
        out dx,al
        inc dx
        mov cx,768
        mov al,0x5A
.q:     out dx,al
        loop .q
        pop cx
        loop .p
        call lut_chk
        PS 'bit 6='
        movzx eax,byte [lutv]
        call pdec
        PS ': '
        mov eax,[vrerr]
        call pdec
        PS ' errors'
        call sp1
        or eax,eax
        jz .ok
        FAILB 1
.ok:    cmp byte [lutv],1
        je .done
        mov byte [lutv],1
        jmp .l
.done:  mov dx,0x3C4                     ; SR18 back as found
        mov al,0x18
        out dx,al
        inc dx
        mov al,[sr18_0]
        out dx,al
        call tend
        ret

lut_sr18:
        mov dx,0x3C4
        mov al,0x18
        out dx,al
        inc dx
        in al,dx
        and al,0xBF
        cmp byte [lutv],0
        je .w
        or al,0x40
.w:     out dx,al
        ret

; Retention under a sustained mode (spec-b MQ-5 of #200): the pattern is written in 101h, the card
; is left alone for [retsec] seconds (the mode stays up, the wait is on the BIOS tick), then the
; pattern is verified. Fail bit 1 with the error count. Without /N a SKIP line.

retention:
        cmp byte [retsw],1
        je .go
        SKIPL C_S3,'VRAM retention after the wait','option /N'
        ret
.go:    TB C_S3,'VRAM retention (pattern written, waited, verified)'
        call tdots
        mov bx,0x101
        call setm
        call lut_pat
        PS 'waiting '
        movzx eax,word [retsec]
        call pdec
        PS ' s'
        call sp1
        push es
        xor ax,ax
        mov es,ax
        mov ax,[es:0x46C]
        mov bx,[retsec]
        imul bx,bx,18                    ; 18.2 ticks per second is close enough for a wait
        add bx,ax
.w:     cmp bx,[es:0x46C]
        jne .w
        pop es
        call lut_chk
        mov eax,[vrerr]
        call pdec
        PS ' errors'
        call sp1
        or eax,eax
        jz .ok
        FAILB 1
.ok:    call tend
        ret

; The display start near the end of memory (spec-c 11 of #200): 4F07 sets the start at three
; offsets at the top of the frame buffer (the last full 640x480 frame, the last bank, the last
; dword) and the get and CR0C/CR0D/CR69 must hold it again (dword units, CR31 bit 3). Fail bit 1:
; the get differs, bit 2: the CRTC differs.

start_wrap:
        TB C_VBE,'4F07 display start near the end of memory'
        call tdots
        mov bx,0x101
        call setm
        movzx eax,word [banks]
        shl eax,16                       ; the end of memory in bytes
        mov edx,eax
        sub edx,640*480
        mov [wrapofs],edx
        mov edx,eax
        sub edx,0x10000
        mov [wrapofs+4],edx
        sub eax,4
        mov [wrapofs+8],eax
        mov byte [wrapi],0
.l:     mov bl,[wrapi]
        xor bh,bh
        shl bx,2
        mov eax,[wrapofs+bx]
        mov [wrapcur],eax
        xor edx,edx
        mov ecx,640
        div ecx                          ; EAX = y, EDX = x
        mov cx,dx                        ; x
        mov dx,ax                        ; y
        mov ax,0x4F07
        xor bx,bx
        int 0x10
        cmp ax,0x004F
        jne .f1
        mov ax,0x4F07
        mov bx,1
        mov cx,0xFFFF
        mov dx,cx
        int 0x10
        cmp ax,0x004F
        jne .f1
        movzx eax,cx                     ; the start read back: y*640+x
        movzx edx,dx
        imul edx,edx,640
        add eax,edx
        cmp eax,[wrapcur]
        jne .f1
        RC 0x0D                          ; CR0C/CR0D/CR69 must hold start/4
        movzx ebx,al
        RC 0x0C
        mov bh,al
        RC 0x69
        and eax,0x0F
        shl eax,16
        or ebx,eax
        mov eax,[wrapcur]
        shr eax,2
        cmp eax,ebx
        jne .f2
        inc byte [wrapi]
        cmp byte [wrapi],3
        jb .l
        call tend
        ret
.f1:    FAILB 1
        PS 'start '
        mov eax,[wrapcur]
        call phex8
        PS ' not read back'
        call sp1
        jmp .nx
.f2:    FAILB 2
        PS 'start '
        mov eax,[wrapcur]
        call phex8
        PS ' CR '
        mov eax,ebx
        call phex8
        call sp1
.nx:    inc byte [wrapi]
        cmp byte [wrapi],3
        jb .l
        call tend
        ret

; The planar window pages past 256 KB per plane (spec-c 4 of #200): in 102h 4F05 selects the page
; in all four planes at once and CR6A holds bank*4 (S3ROM's 4F05 test; the window's plane page
; starts at bank x 16 KB). Every bank gets a distinct dword at offset 0, then each is read back:
; a bank not showing its own dword is an alias (fail 1), CR6A not holding bank*4 is WARN 01 (masked
; to bits 4-0; the reserved bits 7-6 read 1 on the card). With no page past 256 KB/plane (1 MB or
; less) a SKIP line.

planar_pages:
        mov ax,[banks]
        shr ax,2                        ; the planar banks: one 64 KB window page per plane
        mov [ppbanks],ax
        cmp ax,5                        ; a page past 256 KB/plane needs more than 1 MB
        jae .go
        SKIPL C_VBE,'Planar 102h pages past 256 KB/plane','no page past 256 KB/plane (4F00)'
        ret
.go:    TB C_VBE,'Planar 102h pages past 256 KB/plane (CR6A)'
        call tdots
        mov bx,0x102
        call setm
        mov byte [ppmask],0x1F         ; the CR6A bank field: 5 bits up to 2 MB, 6 with 4 MB
        cmp word [ppbanks],8
        jbe .pm
        mov byte [ppmask],0x3F
.pm:    mov dword [pperr],0
        mov dword [ppcr],0
        xor si,si
.w:     call setbank
        push es
        mov ax,0xA000
        mov es,ax
        movzx ebx,si
        mov eax,0x5A5A0000
        or eax,ebx
        mov [es:0],eax
        pop es
        inc si
        cmp si,[ppbanks]
        jb .w
        xor si,si
.r:     call setbank
        push es
        mov ax,0xA000
        mov es,ax
        movzx ebx,si
        mov eax,0x5A5A0000
        or eax,ebx
        cmp [es:0],eax
        pop es
        je .cr
        inc dword [pperr]
.cr:    RC 0x6A
        and al,[ppmask]
        movzx eax,al
        mov bx,si
        shl bx,2
        movzx ebx,bx
        cmp eax,ebx
        je .n
        inc dword [ppcr]
.n:     inc si
        cmp si,[ppbanks]
        jb .r
        mov eax,[pperr]
        or eax,eax
        jz .pe
        FAILB 1
        mov eax,[pperr]
        call pdec
        PS ' aliased banks'
        call sp1
.pe:    mov eax,[ppcr]
        or eax,eax
        jz .pc
        WARNB 1
        mov eax,[ppcr]
        call pdec
        PS ' banks with CR6A not bank*4'
        call sp1
.pc:    xor si,si                       ; bank 0 and text mode, as vesa_func leaves it
        call setbank
        mov ax,3
        int 0x10
        call tend
        ret

bufphys:                                ; EAX = physical address of cmpbuf
        movzx eax,word [cs:segds]
        mov ax,ds
        movzx eax,ax
        shl eax,4
        add eax,cmpbuf
        ret

; INT 15h AH=87h block move (the only way to reach the LFB from real mode without a DOS extender).

xfer:   ; EAX src phys, EDX dst phys, CX words -> CF
        push si
        push es
        push ds
        pop es
        mov di,gdt
        push cx
        push eax
        mov cx,24
        xor ax,ax
        push di
        rep stosw
        pop di
        pop eax
        pop cx
        mov word [gdt+0x10],0xFFFF
        mov [gdt+0x12],ax
        ror eax,16
        mov [gdt+0x14],al
        mov byte [gdt+0x15],0x93
        mov [gdt+0x17],ah
        mov word [gdt+0x18],0xFFFF
        mov [gdt+0x1A],dx
        ror edx,16
        mov [gdt+0x1C],dl
        mov byte [gdt+0x1D],0x93
        mov [gdt+0x1F],dh
        push ds
        pop es
        mov si,gdt
        mov ah,0x87
        int 0x15
        pop es
        pop si
        ret

lfbrw:  ; EBX = offset in LFB: write 4 bytes then read back -> CF xfer error, ZF ok
        mov eax,0xC33C5AA5
        xor eax,ebx
        mov [cmpbuf],eax
        mov [lfbpat],eax
        mov edx,[mibuf+0x28]
        add edx,ebx
        mov [lfbsrc],edx
        call bufphys
        mov cx,2
        call xfer
        jc .r
        mov dword [cmpbuf],0
        mov edx,0
        call bufphys
        mov edx,eax
        mov eax,[lfbsrc]
        mov cx,2
        call xfer
        jc .r
        mov eax,[cmpbuf]
        cmp eax,[lfbpat]
        clc
.r:     ret

bankrw: ; EBX = linear offset: write/read 4 bytes through window A -> CF on error
        mov esi,ebx
        shr esi,16
        call setbank
        mov di,bx
        push es
        mov ax,0xA000
        mov es,ax
        mov eax,0xC33C5AA5
        xor eax,ebx
        mov [es:di],eax
        mov edx,[es:di]
        pop es
        cmp eax,edx
        jne .b
        clc
        ret
.b:     pushad                          ; /V: offset, written, read
        mov ecx,edx
        xchg eax,ebx
        call vmem
        popad
        stc
        ret

; ======================================================================
; register access

; Read a register: AL type (0 MISC, 1 FEAT, 2 SR, 3 CR, 4 AR, 5 GR), AH index -> AL.
; AR00-0F are read with the palette address source bit clear (the screen blanks for a moment),
; otherwise the ATC returns the index.

crtcport:                               ; -> DX = CRTC port of the current mode: 3B4h when MISC bit 0 = 0
        push ax                         ; (mono modes 07h/0Fh), 3D4h otherwise
        mov dx,0x3CC
        in al,dx
        test al,1
        mov dx,0x3D4
        jnz .c
        mov dx,0x3B4
.c:     pop ax
        ret

stat1port:                              ; -> DX = input status 1 port of the current mode (3BAh/3DAh)
        push ax
        mov dx,0x3CC
        in al,dx
        test al,1
        mov dx,0x3DA
        jnz .s
        mov dx,0x3BA
.s:     pop ax
        ret

readreg:                                ; AL type AH index -> AL
        push dx
        push bx
        mov bl,al
        cmp bl,0
        jne .1
        mov dx,0x3CC
        in al,dx
        jmp .x
.1:     cmp bl,1
        jne .2
        mov dx,0x3CA
        in al,dx
        jmp .x
.2:     cmp bl,2
        jne .3
        mov dx,0x3C4
        jmp .ix
.3:     cmp bl,3
        jne .4
        call crtcport                   ; 3B4h in the mono modes, 3D4h in colour (MISC bit 0)
        jmp .ix
.4:     cmp bl,4
        jne .5
        call stat1port
        in al,dx
        mov dx,0x3C0
        mov al,ah
        cmp al,0x10
        jb .4p                          ; AR00-0F only readable with PAS=0 (screen blanks briefly)
        or al,0x20
.4p:    out dx,al
        inc dx
        in al,dx
        mov bl,al
        call stat1port
        in al,dx
        mov dx,0x3C0
        mov al,0x20
        out dx,al
        mov al,bl
        jmp .x
.5:     mov dx,0x3CE
.ix:    mov al,ah
        out dx,al
        inc dx
        in al,dx
.x:     pop bx
        pop dx
        ret

; Register snapshot and comparison helpers (lists of type, index pairs).

snap:   ; SI list (type,idx), CX n, DI dest
.l:     mov ax,[si]
        call readreg
        mov [di],al
        add si,2
        inc di
        loop .l
        ret

; cmpsnapm: cmpsnap for the places a mask marks. In: SI list, BX actual, DI expected, CX n, DX fail
; bit, BP the mask (one byte per place, 0 = not compared). Changes AX, BX, CX, SI, DI, BP.
cmpsnapm:
.l:     cmp byte [ds:bp],0
        je .n
        mov al,[bx]
        cmp al,[di]
        je .n
        push bx
        mov bl,al
        mov bh,[di]
        mov ax,[si]
        call mm_add
        pop bx
        or [fails],dx
.n:     add si,2
        inc bx
        inc di
        inc bp
        loop .l
        ret

cmpsnap:                                ; SI list, BX actual, DI expected, CX n, DX fail bit
.l:     mov al,[bx]
        cmp al,[di]
        je .n
        push bx
        mov bl,al
        mov bh,[di]
        mov ax,[si]
        call mm_add
        pop bx
        or [fails],dx
.n:     add si,2
        inc bx
        inc di
        loop .l
        ret

extchk: ; SI list (type,idx,mask,exp) FF-terminated, DX fail bit.
.l:     mov al,[si]
        cmp al,0xFF
        je .d
        mov ah,[si+1]
        call readreg
        and al,[si+2]
        cmp al,[si+3]
        je .n
        mov bl,al
        mov bh,[si+3]
        mov ax,[si]
        call mm_add
        or [fails],dx
.n:     add si,4
        jmp .l
.d:     ret

vbeq:   cmp word [vbever],0
        jne .k
        pusha
        mov di,vbe2buf
        mov dword [di],'VBE2'
        mov ax,0x4F00
        int 0x10
        mov dx,[vbe2buf+4]
        cmp ax,0x004F
        je .s
        mov dx,0x0100                   ; no VBE: treat as 1.x
.s:     mov [vbever],dx
        popa
.k:     cmp word [vbever],0x0200        ; CF = below 2.0
        ret

; A VBE 2.0 function on a VBE 1.x BIOS: prints 'not in VBE 1.x', makes the result INFO and returns
; CF=1; CF=0 from VBE 2.0 on. Keeps every register except flags.

vbe1x:  call vbeq
        jnc .r
        PS 'not in VBE 1.x'
        mov byte [infoflag],1
        stc
        ret
.r:     clc
        ret

setbank:                                ; SI = bank
        push ax
        push bx
        push dx
        mov ax,0x4F05
        xor bx,bx
        mov dx,si
        int 0x10
        pop dx
        pop bx
        pop ax
        ret

; refresh: 30 frames timed by summing PIT channel 0 counter differences (no BIOS tick needed)
; -> AX = Hz*10, 0 = no retrace seen

measure:
        push bx
        push cx
        push dx
        pushf
        cli
        mov al,0x34                     ; ch0 mode 2, full period (same 18.2 Hz tick)
        out 0x43,al
        xor al,al
        out 0x40,al
        out 0x40,al
        popf
        call rdcnt
        mov [pprev],ax
        mov dword [pel],0
        call waitvr
        jc .z
        mov eax,[pel]
        mov [t0],eax
        push di
        mov di,vfr                      ; PIT count at every retrace start, for /V
        mov [di],eax
        mov cx,30
.l:     call waitvr
        jc .zd
        add di,4
        mov eax,[pel]
        mov [di],eax
        loop .l
        pop di
        mov word [vfrn],31
        call vframes
        call vmedian                    ; median frame period: robust against one long interrupt
        or eax,eax
        jz .z
        mov ecx,eax
        mov eax,11931820                ; Hz*10 = 1193182 * 10 / counts per frame
        xor edx,edx
        div ecx
        jmp .x
.zd:    pop di
.z:     VS 'D:FRM timeout',13,10
        xor ax,ax
.x:     pop dx
        pop cx
        pop bx
        ret

waitvr: ; wait for the start of vertical retrace, CF on timeout (~0.25 s)
        mov dword [pwt],0
        call stat1port                  ; 3BAh in the mono modes, 3DAh in colour
.a:     call pupd
        cmp dword [pwt],300000
        ja .t
        in al,dx
        test al,8
        jnz .a
.b:     call pupd
        cmp dword [pwt],300000
        ja .t
        in al,dx
        test al,8
        jz .b
        clc
        ret
.t:     stc
        ret

; ======================================================================
; test line framework

; Test line framework: tbegin prints the name and flushes the log, so a freeze leaves the name of
; the test that hung as the last line; tend prints PASS/FAIL/WARN/INFO with the bit mask and details.

tbegin: mov word [fails],0
        mov word [warns],0
        mov byte [mm_n],0
        mov byte [infoflag],0
        push bp
        mov bp,sp
        push si
        push ax
        mov si,[bp+2]
        mov [vname],si
        VS 'D:TEST '                    ; /V: test name and a flushed debug log
        call vstrz
        call vnl
        call pcat
.l:     lodsb
        or al,al
        jz .e
        call putc
        jmp .l
.e:     mov [bp+2],si
        pop ax
        pop si
        pop bp
        call flush                      ; the test that started last is on disk
        push ax
        mov ax,[bp_]                   ; start of this test's lines in the log buffer
        mov [vls],ax
        pop ax
        call vflush
        ret

tbeginx:
        mov word [fails],0
        mov word [warns],0
        mov byte [mm_n],0
        mov byte [infoflag],0
        mov byte [tcat],C_VGA           ; Mode X / Mode Y
        call pcat
        VS 'D:TEST (mode X)',13,10
        mov word [vname],0
        push ax
        mov ax,[bp_]
        mov [vls],ax
        pop ax
        call vflush
        ret

; write the buffered text to stdout and commit it, so a freeze loses nothing

; Write the log buffer to stdout and commit it (INT 21h AH=68h) when stdout is a file.

pcat:   push ax
        push si
        movzx si,byte [tcat]
        imul si,si,5
        add si,catnames
        mov ah,5
.c:     lodsb
        call putc
        dec ah
        jnz .c
        pop si
        pop ax
        ret

; AL = VGA BIOS mode -> [tcat]: 07h/0Fh MDA, 00h-06h CGA, 0Dh-10h EGA, others VGA

modecat:
        push ax
        and al,0x7F
        mov ah,C_MDA
        cmp al,0x07
        je .s
        cmp al,0x0F
        je .s
        mov ah,C_CGA
        cmp al,0x06
        jbe .s
        mov ah,C_EGA
        cmp al,0x0D
        jb .v
        cmp al,0x10
        jbe .s
.v:     mov ah,C_VGA
.s:     mov [tcat],ah
        pop ax
        ret

tdots:  push ax
.l:     cmp byte [col],43
        jae .r
        mov al,' '
        call putc
        jmp .l
.r:     pop ax
        ret

tend:   push ax
        push bx
        movzx bx,byte [tcat]
        shl bx,3                        ; catcnt: 4 words per category (PASS, FAIL, WARN, INFO)
        add bx,catcnt
        cmp word [fails],0
        jne .f
        cmp byte [infoflag],0
        jne .i
        cmp word [warns],0
        jne .w
        inc word [bx]
        inc word [npass]
        PS '  PASS',13,10
        jmp .x
.f:     inc word [bx+2]
        inc word [nfail]
        PS '  FAIL '
        mov ax,[fails]
        call phex4
        PS 13,10
        jmp .x
.w:     inc word [bx+4]
        inc word [nwarn]
        PS '  WARN '
        mov al,[warns]
        call phex2
        PS 13,10
        jmp .x
.i:     inc word [bx+6]
        inc word [ninfo]
        PS '  INFO',13,10
.x:     pop bx
        call mm_flush
        cmp byte [vflag],1              ; /V: copy the result line(s), then a register dump
        jne .nv
        pusha
        push ds
        VS 'D:RES '
        mov si,[vname]
        or si,si
        jz .nn
        call vstrz                      ; the test name went to the log before the test ran
.nn:    mov si,[vls]
        mov cx,[bp_]
        sub cx,si
        call vcopy
        pop ds
        popa
        call vregs
.nv:    call flush
        pop ax
        ret

mm_add: push si
        movzx si,byte [mm_n]
        inc byte [mm_n]
        cmp si,24
        jae .x
        shl si,2
        mov [mmbuf+si],ax
        mov [mmbuf+si+2],bx
.x:     pop si
        ret

mm_flush:
        movzx cx,byte [mm_n]
        jcxz .r
        xor si,si
        xor dl,dl
.l:     cmp si,24*4
        jae .more
        or dl,dl
        jnz .s
        PS '      '
.s:     mov ax,[mmbuf+si]
        call pname
        mov al,'='
        call putc
        mov al,[mmbuf+si+2]
        call phex2
        mov al,'('
        call putc
        mov al,[mmbuf+si+3]
        call phex2
        PS ') '
        inc dl
        cmp dl,6
        jb .n
        PS 13,10
        xor dl,dl
.n:     add si,4
        loop .l
        jmp .e
.more:  PS '+more'
        mov dl,1
.e:     or dl,dl
        jz .r
        PS 13,10
.r:     ret

pname:  ; AL type, AH idx
        push ax
        cmp al,0
        jne .1
        PS 'MISC'
        jmp .x
.1:     cmp al,1
        jne .2
        PS 'FEAT'
        jmp .x
.2:     cmp al,6
        jne .3
        PS 'DS+'
        jmp .h
.3:     cmp al,7
        jne .4
        PS 'AH0F'
        jmp .x
.4:     movzx bx,al
        shl bx,1
        mov dx,[pfx+bx]
        call puts
.h:     pop ax
        push ax
        mov al,ah
        call phex2
.x:     pop ax
        ret
pfx     dw 0,0,p_sr,p_cr,p_ar,p_gr
p_sr    db 'SR$'
p_cr    db 'CR$'
p_ar    db 'AR$'
p_gr    db 'GR$'

; ---- output

tskip:  push bp
        mov bp,sp
        push si
        push ax
        mov si,[bp+2]
        VS 'D:SKIP '
        call vstrz
        call vnl
        call pcat
.l:     lodsb
        or al,al
        jz .r
        call putc
        jmp .l
.r:     call tdots
        PS '  SKIP: '
.m:     lodsb
        or al,al
        jz .e
        call putc
        jmp .m
.e:     PS 13,10
        mov [bp+2],si
        inc word [nskip]
        call flush
        pop ax
        pop si
        pop bp
        ret

ps:     push bp
        mov bp,sp
        push si
        push ax
        mov si,[bp+2]
.l:     lodsb
        or al,al
        jz .e
        call putc
        jmp .l
.e:     mov [bp+2],si
        pop ax
        pop si
        pop bp
        ret

%include "toolbox.inc"

%include "vdebug.inc"
%include "chip.inc"
%include "vgaref.inc"

; ---- data ----
        db 'Category column: ROM (image), CGA EGA VGA (IBM BIOS standards), VBE (VESA), S3 (chip).',13,10,13,10,'$'
s_cks   db 'ROM  ROM checksum (C000:0000-7FFF) = $'
s_chip  db 'S3   Chip ID CR2D 2E 2F 30, PCI rev ...... $'
s_pci   db ', PCI $'
s_rev   db ' rev $'
s_na    db 'n/a$'
s_mclk  db 'S3   MCLK SR10 SR11 kHz/chip max ......... $'
s_khz   db ' kHz$'
s_edo   db 'S3   CR36 memory type (strapping) ........ $'
memnames dw s_m00,s_m01,s_m10,s_m11      ; CR36 bits 3-2: Trio64V+ and Trio64V2 (01b SGRAM on the V2/GX)
memn64  dw s_mrs,s_mrs,s_medo,s_m11      ; Trio32/Trio64
s_m00   db '1-cycle EDO$'
s_m01   db 'SGRAM$'
s_m10   db '2-cycle EDO$'
s_m11   db 'fast page$'
s_medo  db 'EDO$'
s_mrs   db 'reserved$'
s_vclr  db 'VGA  VGA mode set clear 13h 12h 03h ..... $'
s_font  db 'EGA  Font load 8x16 and 8x8 in plane 2 .. $'
s_scr   db 'VGA  Mode 13h scroll AH=06h/07h/0Eh .... $'
s_txs   db 'CGA  Text scroll AH=06h/07h cells ....... $'
s_ah09  db 'CGA  AH=09h text char/attribute count ... $'
s_pls   db 'EGA  Planar scroll 12h/0Dh AH=06h/07h ... $'
s_pl6a  db 'S3   Planar scroll S3 6Ah AH=06h/07h .... $'
s_t03   db 'CGA  Time: mode set 03h (ms) ............ $'
s_t101  db 'VBE  Time: 4F02 101h with clear (ms) .... $'
s_t05   db 'VBE  Time: 4F05 set window (us) ......... $'
s_tscr  db 'VGA  Time: mode 13h scroll AH=06h (ms) .. $'
s_ttcl  db 'CGA  Time: text clear AH=06h AL=0 (ms) .. $'
s_tpcl  db 'VGA  Time: mode 12h clear AH=06h AL=0 (ms) $'
s_tinfo db '  INFO',13,10,'$'
silent  db 0                            ; /S given

tmp     dw 0
tmin    dd 0
plbpl   dw 0                            ; planar scroll test: bytes per line, character height, lines
plchh   dw 0
pllines dw 0
plp     db 0                            ; plane
tst     dd 0
base    db 0                    ; CR59 at POST: the real LFB base (bits 31-24)
mvco    dd 0                    ; MCLK PLL VCO, MCLK and its data book limit at POST (kHz)
mkhz    dd 0
mlim    dd 0

s_nomem db 'Not enough memory (needs 256 KB free).',13,10,'$'
s_vnomem db '/V: not enough memory for the debug buffer, /V ignored.',13,10,'$'
s_badarg db 'VALIDATE ',VERSION,': bad argument. VALIDATE /H for help.',13,10,'$'
s_start db 'VALIDATE ',VERSION,': the test takes about 3 minutes. The screen will change modes',13,10
        db 'constantly. Wait for the DOS prompt to come back.',13,10
        db 'Monitor: line frequencies up to 91 kHz (1280x1024 at 85 Hz in the 4F14 refresh test)',13,10
        db 'and 75 kHz (1600x1200 at 60 Hz). An LCD shows out of range and takes no harm; an old',13,10
        db 'fixed-frequency or low-end CRT can be damaged by a line frequency above its range:',13,10
        db 'do not use one.',13,10
        db 'Press any key to continue, Esc to cancel.',13,10
s_start_len equ $-s_start
s_help  db 'VALIDATE ',VERSION,' - VGA / SVGA / VESA conformance test for Trio64-family video BIOSes',13,10
        db '  VALIDATE [/Q] [/V] [/S] [/B] [/N s] [/U] [/O reg] > VALIDATE.LOG',13,10
        db '  /Q                  skip the 2 MB VRAM test',13,10
        db '  /S                  silent: no start notice and monitor warning, no key press',13,10
        db '  /V                  debug log in VALIDATE.DBG (BIOS calls, registers, timing)',13,10
        db '  /B                  set CR31 bit 2 (16-bit VGA bus) for the run; cleanup restores it',13,10
        db '  /N s                retention check: pattern written, s seconds waited, verified (1-60)',13,10
        db '  /U                  SR18 bit 6 stress: palette load bursts vs the VRAM pattern',13,10
        db '  /O CR31+04          after every VESA and S3 mode set: SRxx, CRxx, GRxx or ARxx,',13,10
        db '                      =value writes it, +bits sets them, -bits clears them (hex;',13,10
        db '                      AR only =); up to 8, repeat /O. A bench switch, not a test.',13,10
        db '  /H, /?              this help',13,10
        db 'About 3 minutes; a key starts it, Esc cancels. Exit code 0 = no FAIL, 1 = a FAIL.',13,10
        db 'Monitor: line frequencies up to 91 kHz (1280x1024 at 85 Hz in the 4F14 refresh test)',13,10
        db 'and 75 kHz (1600x1200 at 60 Hz). An LCD shows out of range and takes no harm; an old',13,10
        db 'fixed-frequency or low-end CRT can be damaged by a line frequency above its range:',13,10
        db 'do not use one.',13,10,'$'

vgalist: db 0,0, 1,0
%assign i 0
%rep 5
        db 2,i
%assign i i+1
%endrep
%assign i 0
%rep 25
        db 3,i
%assign i i+1
%endrep
%assign i 0
%rep 21
        db 4,i
%assign i i+1
%endrep
%assign i 0
%rep 9
        db 5,i
%assign i i+1
%endrep

; S3 extensions that must be off in standard VGA modes: type,idx,mask,expected
vgaext: db 0,0,0x08,0x00                ; clock select 0/1 (25/28 MHz)
        db 3,0x31,0x08,0x00             ; enhanced mapping off
        db 3,0x58,0x10,0x00             ; linear addressing off
        db 3,0x67,0xFC,0x00             ; colour mode 0, streams off
        db 3,0x51,0x3F,0x00             ; extended start/pitch bits
        db 3,0x43,0x04,0x00
        db 3,0x5D,0xFF,0x00             ; horizontal overflow
        db 3,0x5E,0x57,0x00             ; vertical overflow
        db 3,0x69,0x0F,0x00             ; display start bits 19-16
        db 2,0x15,0x10,0x00             ; DCLK/2 off
        db 2,0x18,0x80,0x00             ; clock doubling off
        db 0xFF

; registers compared between AH=00 and 4F02 sets, and in 4F04 round trip
extlist: db 0,0, 2,1, 2,2, 2,3, 2,4
%assign i 0
%rep 25
        db 3,i
%assign i i+1
%endrep
        db 3,0x31, 3,0x3A, 3,0x3B, 3,0x3C, 3,0x42, 3,0x43, 3,0x50, 3,0x51
        db 3,0x54, 3,0x5D, 3,0x5E, 3,0x60, 3,0x67, 3,0x69, 3,0x90, 3,0x91
        db 2,0x12, 2,0x13, 2,0x15, 2,0x18, 5,5, 5,6, 4,0x10
EXTN    equ ($-extlist)/2

        db 'constantly. Wait for the DOS prompt to come back.',13,10
        db 'Monitor: line frequencies up to 91 kHz (1280x1024 at 85 Hz in the 4F14 refresh test)',13,10
        db 'and 75 kHz (1600x1200 at 60 Hz). An LCD shows out of range and takes no harm; an old',13,10
        db 'fixed-frequency or low-end CRT can be damaged by a line frequency above its range:',13,10
        db 'do not use one.',13,10
        db 'Press any key to continue, Esc to cancel.',13,10
        db '  VALIDATE [/Q] [/V] [/S] [/B] [/N s] [/U] > VALIDATE.LOG',13,10
        db '  /Q                  skip the 2 MB VRAM test',13,10
        db '  /S                  silent: no start notice and monitor warning, no key press',13,10
        db '  /V                  debug log in VALIDATE.DBG (BIOS calls, registers, timing)',13,10
        db '  /B                  set CR31 bit 2 (16-bit VGA bus) for the run; cleanup restores it',13,10
        db '  /N s                retention check: pattern written, s seconds waited, verified (1-60)',13,10
        db '  /U                  SR18 bit 6 stress: palette load bursts vs the VRAM pattern',13,10
        db '  /H, /?              this help',13,10
        db 'About 3 minutes; a key starts it, Esc cancels. Exit code 0 = no FAIL, 1 = a FAIL.',13,10
        db 'Monitor: line frequencies up to 91 kHz (1280x1024 at 85 Hz in the 4F14 refresh test)',13,10
        db 'and 75 kHz (1600x1200 at 60 Hz). An LCD shows out of range and takes no harm; an old',13,10
        db 'fixed-frequency or low-end CRT can be damaged by a line frequency above its range:',13,10
        db 'do not use one.',13,10,'$'

align 4
scrseg  dw 0
segds   dw 0
omode   db 0
opage   db 0
ocur    dw 0
oshape  dw 0
orows   dw 0
ostart  dw 0
tofile  db 0
quick   db 0
vreq    db 0                            ; /V given
busbit  db 0                            ; /B given
cr31_0  db 0                            ; CR31 as found before /B
retsw   db 0                            ; /N given
retsec  dw 0                            ; /N: the wait in seconds
lutsw   db 0                            ; /U given
ovcnt   db 0                            ; /O: the number of overrides
ovhooked db 0                           ; /O: ovi10 is on INT 10h
ovdepth db 0                            ; /O: mode sets under way in ovi10 (only the outermost applies)
ovtab   times 8*4 db 0                  ; /O: kind letter, index, '=' '+' or '-', value
ov_crt  dw 0                            ; ovapply: the CRTC index port, 3D4h or 3B4h
ov_cri  db 0                            ; ovapply: the indexes and locks as found
ov_sri  db 0
ov_gri  db 0
ov_sr08 db 0
ov_cr38 db 0
ov_cr39 db 0
align 4
ovold10 dd 0                            ; /O: the INT 10h vector ovhook found
lutv    db 0                            ; the SR18 bit 6 value under test
sr18_0  db 0                            ; SR18 as found
wrapi   db 0                            ; the 4F07 wrap offset under test
align 4
wrapofs times 3 dd 0                    ; the 4F07 wrap start offsets
wrapcur dd 0                            ; the start under test
ppbanks dw 0                            ; the planar bank count (window pages per plane)
ppmask  db 0                            ; the CR6A bank field mask (5 bits up to 2 MB, 6 with 4 MB)
pperr   dd 0                            ; planar pages: aliased banks
ppcr    dd 0                            ; planar pages: banks with CR6A not bank*4
vname   dw 0                            ; its name (TB text), 0 = none
pass    db 0
fails   dw 0
warns   dw 0
infoflag db 0
mm_n    db 0
ent     dw 0
vi      dw 0
pvwant  dw 0                            ; pass 2: the VESA mode prevesa asks for (pvset)
pvmode  dw 0                            ; pass 2: the VESA mode set before the VGA mode, 0 = none
pvax    dw 0x004F                       ; pass 2: the AX of the line's first refused 4F02h call (pvmset), 004Fh = none
pvrep   db 0                            ; pass 2: the refusal of this line is reported (pvchk)
mi      dw 0
vm      dw 0
im      db 0
hz      dw 0
phz     dw 0
mlen    dw 0
tmpb    db 0
cgapal  db 0                            ; 1 = expect the CGA palette in dac_ega
dacbad  db 0                            ; dacconf: first read's bad entry
dacbad2 db 0                            ; dacconf: third read's bad entry
dacv1   db 0,0,0                        ; dacconf: first read's R, G, B of that entry
tmpb2   db 0
tmpw    dw 0
tmpw2   dw 0
tmpw3   dw 0
istext  db 0
lfbav   db 0
lfbmode db 0
cmode   db 0
csel    db 0
pn      db 0
pm      db 0
prr     db 0
banks   dw 32
vbever  dw 0                            ; VBE version from 4F00 (0 = not read yet, see vbeq)
sbsize  dw 0
align 4
tmpd    dd 0
tcat    db C_VGA
tmpd2   dd 0
t0      dd 0
psize   dd 0
offl    times 40 dd 0
offend  dw 0
cur     dw 0
li_x    dw 0
li_h    dw 0
li_v    dw 0
li_5d   db 0
vco     dd 0
fout    dd 0
dclk    dd 0
pal     dd 0
pal2    dd 0
winfn   dd 0
vrerr    dd 0
vfirst  dd 0
vpat    dd 0
lfbsrc  dd 0
lfbpat  dd 0
f8      dd 0
f16     dd 0
q_r00     db 0
q_r01     db 0
q_r09     db 0
q_r13     db 0
q_r14     db 0
q_r17     db 0
q_r31     db 0
q_r34     db 0
q_r3b     db 0
q_r42     db 0
q_r43     db 0
q_r50     db 0
q_r51     db 0
q_r58     db 0
q_r59     db 0
q_r5a     db 0
q_r5d     db 0
q_r67     db 0
subrom    dd 0
subcr     dd 0
subpci    dd 0
q_r03     db 0
q_r05     db 0
q_r32     db 0
q_r86     db 0
q_r90     db 0
q_r91     db 0
q_rs12    db 0
q_rs13    db 0
q_r66     db 0
q_r83     db 0
q_r85     db 0
pk24      db 0
q_rs15    db 0
q_rs18    db 0
align 4
gdt     times 48 db 0
mmbuf   times 96 db 0
snapA   times 128 db 0
basesnap times 128 db 0
snapB   times 128 db 0
dsbuf   times 64 db 0
palrd   times 20 db 0
dacpat  times 48 db 0
dacbuf  times 768 db 0
dacexp  times 744 db 0           ; expected DAC entries 0-247 (dac_ega, AX=101B)
cmpbuf  times 256 db 0
palbuf  times 1024 db 0
palbuf2 times 1024 db 0
vbeinfo times 768 db 0
vbe2buf times 768 db 0
mibuf   times 512 db 0
mlist   times 256 db 0
endprog:
s_vname db 'VALIDATE.DBG',0

obuf:   ; the output buffer: last, so it can grow to the top of the segment
