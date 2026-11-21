; DACDUMP.COM - print the monitor-sense status bytes and the DAC palette (DOS, 386+)
;
; Purpose
;   Dumps what the RAMDAC holds and the two status bytes a monitor-sense check reads: 3C2h
;   (STATUS_0, bit 4 = monitor sense status) and 3CCh (the MISC output register, bits 3-2 = the
;   VGA clock select), then all 256 DAC palette entries as hex lines. Bench helper for the
;   #200 H3/H4 runs (hcol/hnon/h07/hmon.bat on the card): the palette and 3C2h after POST with
;   each display kind, and the palette a 07h mode set loads. Reads only: it changes nothing and
;   leaves every index and lock as it was.
;
; Usage
;   DACDUMP           tool version, then "3C2h=xx 3CCh=xx", then 256 lines "nn: RR GG BB", on stdout
;   DACDUMP /H, /?    this help
;   Exit code 0 always (a VGA DAC always answers its read index).
;
; Emulator test: t_dacdump in src/emu/tests.py runs this in the emulator and compares the 256 printed
;   entries against the DAC model after POST.
;
bits 16
org 0x100
cpu 386
%include "version.inc"

start:  cld
        mov si,0x81
.op:    lodsb
        cmp al,13
        je .run
        cmp al,' '
        je .op
        cmp al,9
        je .op
        cmp al,'/'
        je .sw
        cmp al,'-'
        jne .op
.sw:    lodsb
        or al,0x20
        cmp al,'h'
        je help
        cmp al,'?'
        je help
        jmp .op

.run:   mov dx,s_title
        mov ah,9
        int 0x21
        mov dx,0x3C2                    ; STATUS_0
        in al,dx
        mov [b3c2],al
        mov dx,0x3CC                    ; MISC output
        in al,dx
        mov [bmisc],al
        mov dx,0x3C7                    ; DAC read index 0
        xor al,al
        out dx,al
        mov dx,0x3C9                    ; 768 reads: R G B per entry, auto-incrementing
        mov di,obuf
        mov si,s_hdr
        call cpy
        mov al,[b3c2]
        call phex
        mov si,s_hdr2
        call cpy
        mov al,[bmisc]
        call phex
        mov al,13
        stosb
        mov al,10
        stosb
        xor cx,cx
.entry: mov al,cl                       ; entry index
        call phex
        mov al,':'
        stosb
        mov al,' '
        stosb
        in al,dx                        ; R
        call phex
        mov al,' '
        stosb
        in al,dx                        ; G
        call phex
        mov al,' '
        stosb
        in al,dx                        ; B
        call phex
        mov al,13
        stosb
        mov al,10
        stosb
        inc cx
        cmp cx,256
        jb .entry
        mov ah,0x40                     ; one write to stdout, so "> file" gets it all
        mov bx,1
        mov cx,di
        sub cx,obuf
        mov dx,obuf
        int 0x21
        call doneio
        mov ax,0x4C00
        int 0x21

help:   mov dx,s_use
        mov ah,9
        int 0x21
        call doneio
        mov ax,0x4C00
        int 0x21

; phex: AL -> two upper-case hex digits at [di], DI += 2. Keeps AX, CX, DX.
phex:   push ax
        shr al,4
        call nib
        pop ax
        and al,0x0F
nib:    cmp al,10
        jb .d
        add al,7                        ; 10 -> 'A'
.d:     add al,'0'
        stosb
        ret

; cpy: asciiz at DS:SI -> [di]. Keeps AX, CX, DX.
cpy:    lodsb
        or al,al
        jz .done
        stosb
        jmp cpy
.done:  ret

; Commit stdout and reset the disk, so a redirected DACDUMP listing survives SMARTDRV.
doneio: push ax
        push bx
        mov bx,1
        mov ah,0x68
        int 0x21
        mov ah,0x0D
        int 0x21
        pop bx
        pop ax
        ret

s_title db 'DACDUMP ',VERSION,13,10,'$'
s_hdr   db '3C2h=',0
s_hdr2  db ' 3CCh=',0
s_use   db 'DACDUMP ',VERSION,' - print 3C2h, 3CCh and the 256 DAC palette entries',13,10
        db '  DACDUMP       tool version, "3C2h=xx 3CCh=xx", then 256 lines "nn: RR GG BB"',13,10
        db '  DACDUMP /H    this help',13,10
        db 'Reads only: the DAC read index is set to 0 at 3C7h, then 768 bytes are read from 3C9h.',13,10
        db 'Exit 0 always.',13,10,'$'
b3c2    db 0
bmisc   db 0
obuf:   times 3700 db 0
