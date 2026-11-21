; VGASHOW.COM - standard video mode viewer (MDA/CGA/EGA/VGA modes 00h-13h) for monitor and LCD checks
; of the Trio64-family VBIOS (386+). VBESHOW shows the VESA modes (4F00 list, set with 4F02); VGASHOW
; shows every mode before VBE, set with INT 10h AH=00h.
;
; Purpose
;   A visual test of the standard modes: it sets each mode, fills the screen with a test pattern and
;   measures the timing the monitor receives (refresh and line frequency from the PIT and the CRTC,
;   as VBESHOW does). S3ROM and VALIDATE check registers; VGASHOW checks the picture of the
;   standard modes, which VBESHOW never sets.
;
; Usage
;   VGASHOW                list the 15 standard modes with their resolution and colour depth
;   VGASHOW mode [/S]      set one mode (hex: 0D, 0x0D or 0Dh) and show it; any key returns
;   VGASHOW /A [/S]        every mode in turn, in order 00h-13h: a beep when the mode is up, any
;                          key for the next, Esc stops; a summary is printed at the end
;   VGASHOW /R [/S]        robot: as /A, but each mode stays about 0.5 s (9 BIOS ticks) and no key
;                          is needed (Esc still stops); for logs: VGASHOW /R /V > VGASHOW.LOG
;   VGASHOW /I [/S]        interactive: list of the 15 standard modes on screen, arrows select,
;                          Enter shows, any key returns to the list, Esc quits
;   /V                     debug log in VGASHOW.DBG (see src/tools/common/vdebug.inc): the NASM
;                          version, the ROM version, every INT 10h call, registers and per-frame
;                          timer counts of each mode shown
;   /S                     silent: no key waits (batch runs, the emulator)
;   /H, /?, /HELP          parameter list
;
; The test pattern and what to expect
;   Text modes (00h-03h, 07h): a large checker of 0xDB and space on B800h (B000h in 07h), cursor
;   hidden. Graphics modes: 16 vertical bars, written directly to A0000h (planar modes with the
;   graphics controller map mask set to all planes; CGA modes 04h-06h get their interleaved 16 KB
;   filled). On top of the pattern, centred on the screen as in VBESHOW, an info box with three
;   lines: the mode with resolution and colour depth, the measured refresh in Hz, line frequency
;   in kHz and the CRTC total lines, and the key that follows ("Press any key", in /I "Any key:
;   back to the list", in /A and /R "Any key = next mode, Esc = stop"). Text modes: the lines are
;   written into the text screen (black box, bright text); graphics modes: a black box with the
;   ROM 8x16 font in white, drawn pixel by pixel through A0000h (packed directly, planar with
;   write mode 2 and the bit mask, CGA through the interleaved bytes). After each mode the result
;   line prints: mode, resolution, colour depth, measured
;   refresh in Hz, line frequency in kHz and the CRTC total lines, e.g. mode 12h:
;   "Mode 12h  640x480x16 graphics, 60.0 Hz  31.5 kHz  525 lines total". Compare with the monitor's
;   OSD. Expected on the current ROM (standard timings): 07h 720x400 70.1 Hz 31.5 kHz 449 lines,
;   03h 720x400 70.1 Hz 31.5 kHz 449 lines, 12h 640x480 60.0 Hz 31.5 kHz 525 lines,
;   13h 320x200 70.1 Hz 31.5 kHz 449 lines.
;   The CRTC and status ports come from MISC (3CCh) bit 0, so the mono modes (07h, 0Fh) are measured
;   at 3B4h/3BAh, where 3D4h/3DAh are not decoded.
;   All standard modes are at most 31.5 kHz line frequency and 70 Hz, safe for every VGA monitor;
;   no monitor warning is printed.
;
; Emulator test (src/emu/tests.py t_vgashow): the list prints all 15 modes; "VGASHOW 13" exits 0 and
; prints the result line with Hz and kHz; /R /S runs through all 15 modes without keys and prints
; the "/R results:" summary with a line per mode; /I /S with keys Down, Enter, Esc shows mode 01h
; (the /V log's D:TEST mode 0001) and quits with exit 0; /V writes VGASHOW.DBG with D:TEST mode,
; D:INF (the three info-box lines of each mode shown), D:REG and D:FRM records. All PASS on the
; current ROMs.
;
; Cleanroom rule (AGENTS.md): VGASHOW stays cleanroom permissible. It observes (measures, fills,
; prints) and every expectation comes from a public source (IBM mode timings); nothing in it may be
; taken from a reference or patched ROM - a mode list, a register value, a timing or a tolerance.
; Such a change needs an owner decision first and drops the `cleanroom` tag of the `vgashow`
; emulator test.
bits 16
cpu 386
org 0x100
%include "version.inc"
%include "vdebug.mac"

; Command line parser: a hex mode number and the switches /A, /R, /I, /V, /S, /H, /?, /HELP.
; Anything else prints "bad argument" and the usage text.
start:  cld
        mov si,0x81
        xor bx,bx
        xor cx,cx                       ; digits seen
.p:     lodsb
        cmp al,13
        je .d
        cmp al,' '
        je .sep
        cmp al,9
        je .sep
        cmp al,'/'
        je .sw
        cmp al,'-'
        je .sw
        cmp al,'0'                      ; 0x prefix
        jne .h
        cmp byte [si],'x'
        je .x
        cmp byte [si],'X'
        jne .h
.x:     inc si
        jmp .p
.h:     mov ah,al
        or ah,0x20
        cmp ah,'h'                      ; trailing h
        jne .h1
        or cx,cx
        jz .bad
        jmp .p
.h1:    sub al,'0'
        cmp al,9
        jbe .dig
        mov al,ah
        sub al,'a'
        cmp al,5
        ja .bad
        add al,10
.dig:   shl bx,4
        or bl,al
        inc cx
        cmp cx,4
        ja .bad
        jmp .p
.sep:   jmp .p
.sw:    lodsb
        or al,0x20
        mov ah,al
.swe:   mov al,[si]                     ; skip the rest of the switch word (/help)
        cmp al,' '
        je .swd
        cmp al,13
        je .swd
        cmp al,'/'
        je .swd
        cmp al,'-'
        je .swd
        inc si
        jmp .swe
.swd:   mov al,ah
        cmp al,'a'
        jne .sw2
        mov byte [allm],1
        jmp .p
.sw2:   cmp al,'r'                      ; /R robot: /A without keys
        jne .sw2i
        mov byte [allm],1
        mov byte [robot],1
        jmp .p
.sw2i:  cmp al,'i'                      ; /I interactive menu
        jne .sw3
        mov byte [allm],2
        jmp .p
.sw3:   cmp al,'v'
        jne .sw4s
        mov byte [vreq],1
        jmp .p
.sw4s:  cmp al,'s'
        jne .sw5
        mov byte [silent],1
        jmp .p
.sw5:   cmp al,'?'
        je .help
        cmp al,'h'
        je .help
.bad:   mov dx,s_bad
        call dputs
        mov dx,s_use
        call dputs
        mov ax,0x4C01
        jmp vexit
.help:  mov dx,s_use
        call dputs
        mov ax,0x4C00
        jmp vexit
.d:     cmp byte [vreq],1               ; /V: debug log in VGASHOW.DBG
        jne .d1
        push bx
        push cx
        mov ax,cs
        add ax,0x2000
        cmp ax,[2]
        ja .vm
        sub ax,0x1000
        mov dx,s_vname
        call vinit
        jmp .vd
.vm:    mov dx,s_vnomem
        call dputs
.vd:    pop cx
        pop bx
.d1:    cmp byte [allm],2
        je menu
        cmp byte [allm],1
        je runall
        jcxz list
        mov [mode],bx
        jmp show

; No mode given: print the usage and every standard mode with its resolution and colour depth.
list:   mov dx,s_use
        call dputs
        mov dx,s_list
        call dputs
        mov si,mtab
        mov cx,MTN
.l:     mov ah,0
        mov al,[si]
        mov [mode],ax
        call loadent
        call fmt1
        mov dx,tbuf
        call dputz
        mov dx,s_crlf
        call dputs
        mov si,[entp]                   ; fmt1 clobbered SI
        add si,11
        loop .l
        mov ax,0x4C00
        jmp vexit

; One mode: show it, wait for a key (unless /S), then mode 03h and the result line.
show:   call showone
        jnc .ok
        mov dx,[emsg]
        jmp efail
.ok:    cmp byte [silent],1
        je .p
        xor ah,ah
        int 0x16
.p:     mov ax,3
        int 0x10
        mov dx,s_ver
        call dputs
        call fmt1
        mov dx,tbuf
        call dputz
        mov dx,s_sep
        call dputs
        call fmt2
        mov dx,tbuf
        call dputz
        mov dx,s_crlf
        call dputs
        mov ax,0x4C00
        jmp vexit

sfail:  mov [emsg],dx
        stc
        ret

; ---------------------------------------------------------------- mode table
; 11 bytes per entry: db mode, db kind (0 text, 1 packed 8bpp, 2 planar, 3 CGA), dw xres, dw yres,
; db colours, dw bytes-per-line, dw text segment. Resolutions and colour depths are the IBM
; standard mode attributes (public); the fill patterns below are ours. The text modes are the VGA
; ones the BIOS sets by default (400 scan lines; docs/bios-rules.md MODE-3: Ferraro 11.2, RBIL #00010):
; 00h/01h 40x25 with a 9x16 cell = 360x400, 02h/03h 80x25 = 720x400, 07h 720x400. Up to tools 1.0.6
; they read 320x200 (00h, CGA), 640x200 (01h, no standard's value) and 640x350 (02h/03h, EGA).
mtab:   db 0x00, 0
        dw 360, 400
        db 16
        dw 0
        dw 0xB800
        db 0x01, 0
        dw 360, 400
        db 16
        dw 0
        dw 0xB800
        db 0x02, 0
        dw 720, 400
        db 16
        dw 0
        dw 0xB800
        db 0x03, 0
        dw 720, 400
        db 16
        dw 0
        dw 0xB800
        db 0x04, 3
        dw 320, 200
        db 4
        dw 80
        dw 0
        db 0x05, 3
        dw 320, 200
        db 4
        dw 80
        dw 0
        db 0x06, 3
        dw 640, 200
        db 2
        dw 80
        dw 0
        db 0x07, 0
        dw 720, 400
        db 2
        dw 0
        dw 0xB000
        db 0x0D, 2
        dw 320, 200
        db 16
        dw 40
        dw 0
        db 0x0E, 2
        dw 640, 200
        db 16
        dw 80
        dw 0
        db 0x0F, 2
        dw 640, 350
        db 2
        dw 80
        dw 0
        db 0x10, 2
        dw 640, 350
        db 16
        dw 80
        dw 0
        db 0x11, 2
        dw 640, 480
        db 2
        dw 80
        dw 0
        db 0x12, 2
        dw 640, 480
        db 16
        dw 80
        dw 0
        db 0x13, 1
        dw 320, 200
        db 8
        dw 320
        dw 0
MTN     equ 15

; loadent: SI = mtab entry -> [entp],[kind],[xres],[yres],[ncol],[bpline],[tseg]; keeps SI
loadent: mov [entp],si
        mov al,[si+1]
        mov [kind],al
        mov ax,[si+2]
        mov [xres],ax
        mov ax,[si+4]
        mov [yres],ax
        mov al,[si+6]
        mov [ncol],al
        mov ax,[si+7]
        mov [bpline],ax
        mov ax,[si+9]
        mov [tseg],ax
        ret

; showone: set [mode] with AH=00h, pick the CRTC/status ports from MISC bit 0, draw the pattern,
; measure. CF + [emsg] on failure.
showone: mov si,mtab
        mov cx,MTN
        mov al,[mode]
.f:     cmp [si],al
        je .found
        add si,11
        loop .f
        mov dx,s_badmode
        jmp sfail
.found: call loadent
        VS 'D:TEST mode '
        push ax
        mov ax,[mode]
        call vhex4
        pop ax
        call vnl
        call vflush
        mov ah,0                        ; AH=00h: set mode, clear memory
        mov al,[mode]
        int 0x10
        mov dx,0x3CC                    ; MISC: bit 0 selects the CRTC port pair
        in al,dx
        test al,1                       ; colour: 3D4h/3DAh; mono: 3B4h/3BAh, where 3D4h is not decoded
        mov ax,0x3D4
        mov cx,0x3DA
        jnz .col
        mov ax,0x3B4
        mov cx,0x3BA
.col:   mov [crtcp],ax
        mov [statusp],cx
        cmp byte [kind],0
        jne .g
        call textfill
        jmp .m
.g:     call gfxfill
.m:     call measure
        call infobox                    ; the mode info on the screen (needs [hz],[khz],[vtot])
        call vframes                    ; /V: raw timing, registers of the mode as shown
        call vregs
        call vflush
        call beep
        clc
        ret

; ---------------------------------------------------------------- pattern drawing
; textfill: checker of 0xDB/space on the text segment, cursor hidden. Uses the BDA columns/rows.
textfill: push ds
        push es
        mov ax,0x0100                   ; hide the cursor
        mov cx,0x2000
        int 0x10
        mov ax,[tseg]
        mov es,ax
        mov ax,0x0040
        mov ds,ax
        movzx cx,word [0x004A]          ; columns
        movzx bx,byte [0x0084]
        inc bx                          ; rows
        pop ds
        xor di,di
        xor dx,dx                       ; row
.trow:  push cx
        xor si,si                       ; column
.tcol:  mov ax,si
        add ax,dx
        shr ax,3
        test al,1
        mov al,0x20
        je .sp
        mov al,0xDB
.sp:    mov ah,0x07
        stosw
        inc si
        cmp si,cx
        jb .tcol
        pop cx
        inc dx
        cmp dx,bx
        jb .trow
        pop es
        ret

; gfxfill: 16 vertical bars in A0000h. Planar modes: map mask all planes, one byte = 8 pixels of the
; bar colour. Packed 13h: one byte per pixel. CGA modes: the interleaved 16 KB filled linearly with
; a 64-byte pattern. One line of the pattern is built in [pat], then copied per row.
gfxfill: push ds
        push es
        mov ax,cs
        mov ds,ax
        cmp byte [kind],3               ; CGA: 64-byte pattern over all 16 KB
        jne .pb
        mov word [bpline],64
.pb:    mov di,pat
        mov cx,[bpline]
        xor bx,bx                       ; column
.pl:    mov ax,bx
        movzx eax,ax
        movzx ecx,byte [ncol]
        mul ecx                         ; col * colours
        mov cx,[bpline]
        div cx                          ; AX = bar 0..ncol-1
        cmp byte [kind],3
        jne .np
        cmp byte [ncol],2               ; 640x200x2: one bit per pixel
        jne .c4
        test al,1
        jz .z
        mov al,0xFF
        jmp .st
.z:     xor al,al
        jmp .st
.c4:    mov ah,0x55                     ; 320x200x4: four 2-bit pixels per byte
        mul ah
        jmp .st
.np:    ; packed or planar: the byte is the colour index
.st:    stosb
        inc bx
        cmp bx,[bpline]
        jb .pl
        mov ax,0xA000
        mov es,ax
        xor di,di
        cmp byte [kind],3
        jne .nr
        mov cx,256                      ; 0x4000 / 64
        jmp .fr
.nr:    movzx eax,word [yres]
        mov cx,ax
.fr:    push cx
        mov cx,[bpline]
        mov si,pat
        rep movsb
        pop cx
        loop .fr
        cmp byte [kind],2               ; planar: put the map mask back to one plane
        jne .done
        mov dx,0x3CE
        mov al,6
        out dx,al
        inc dx
        mov al,1
        out dx,al
.done:  pop es
        pop ds
        ret

; ---------------------------------------------------------------- the info box on screen
; infobox: the three info lines (fmt1, fmt2, fmt3 into tbuf) centred on the screen, as VBESHOW's
; info box. oline draws one line: text modes into the text segment [tseg] (a black box of spaces
; with attribute 00h, the text with 0Fh) at the centred character row and column from the BDA;
; graphics kinds through drawline at the centred pixel row. /V: each line as a D:INF record.
infobox: mov byte [ln],0
        call fmt1
        call oline
        mov byte [ln],1
        call fmt2
        call oline
        mov byte [ln],2
        call fmt3
        call oline
        ret

oline:  VS 'D:INF '
        push si
        mov si,tbuf
        call vstrz
        pop si
        call vnl
        cmp byte [kind],0
        jne .gfx
        push ds
        push es
        mov ax,0x0040
        mov ds,ax
        movzx eax,byte [0x0084]         ; rows
        inc eax
        sub eax,3
        shr eax,1                       ; character row of info line 0
        movzx ecx,word [0x004A]         ; columns (also the row stride in cells)
        pop ds                          ; DS = the data segment again, for [ncols], [ln], [tseg]
        mov [ncols],cx
        movzx ebx,byte [ln]
        add eax,ebx                     ; character row of the line
        mov bx,[tseg]
        mov es,bx                       ; the text segment of the mode
        mov si,tbuf                     ; length of the line
        xor bx,bx
.ln:    cmp byte [si+bx],0
        je .le
        inc bx
        jmp .ln
.le:    mov cx,[ncols]                  ; column = (columns - (len+2)) / 2, clamped at 0
        lea dx,[bx+2]
        sub cx,dx
        jnc .c1
        xor cx,cx
        jmp .c2
.c1:    shr cx,1
.c2:    movzx ax,al
        movzx dx,word [ncols]
        imul ax,dx
        add ax,cx
        shl ax,1
        mov di,ax                       ; ES:DI = the first cell of the box
        mov cx,bx
        add cx,2
        mov al,' '
        xor ah,ah                       ; the black box: len+2 spaces, attribute 00h
.bx:    stosw
        loop .bx
        mov ax,bx
        inc ax
        shl ax,1
        sub di,ax                       ; the text starts one cell into the box
        mov si,tbuf
        mov ah,0x0F
.tx:    lodsb
        or al,al
        jz .dn
        stosw
        jmp .tx
.dn:    pop es
        ret
.gfx:   mov ax,[yres]
        shr ax,1
        sub ax,24
        movzx bx,byte [ln]
        shl bx,4
        add ax,bx                       ; pixel row of the line
        mov [ty],ax
        call drawline
        ret

; drawline: tbuf centred at pixel row [ty]: a black box behind it and the glyphs of the ROM 8x16
; font (AX=1130h BH=6) in white, pixel by pixel through A0000h (putpix). Graphics kinds only.
drawline:
        push es
        push bp
        mov ax,0x1130
        mov bh,6
        int 0x10
        mov [font],bp
        mov [font+2],es
        pop bp
        pop es
        mov si,tbuf
        xor cx,cx
.n:     lodsb
        or al,al
        jz .c
        inc cx
        jmp .n
.c:     add cx,2
        shl cx,3                        ; box width in pixels
        cmp cx,[xres]
        jbe .w
        mov cx,[xres]                   ; a line wider than the screen: clip the box
.w:     mov ax,[xres]
        sub ax,cx
        jnc .p
        xor ax,ax
.p:     shr ax,1
        mov [tx],ax
        mov [tw],cx
        xor di,di
.by:    xor si,si
.bx:    mov cx,[tx]
        add cx,si
        mov bp,[ty]
        add bp,di
        xor al,al
        push si
        push di
        call putpix
        pop di
        pop si
        inc si
        cmp si,[tw]
        jb .bx
        inc di
        cmp di,16
        jb .by
        add word [tx],8
        mov word [tch],tbuf
.g:     mov si,[tch]
        lodsb
        or al,al
        jz .done
        mov [tch],si
        movzx bx,al
        shl bx,4
        xor di,di                       ; glyph row
.gr:    push ds
        lds si,[font]
        mov dl,[si+bx]
        pop ds
        mov [grow],dl
        xor si,si                       ; glyph column
.gc:    shl byte [grow],1
        jnc .gn
        mov cx,[tx]
        add cx,si
        cmp cx,[xres]
        jae .gn                         ; past the right edge (a clipped line)
        mov bp,[ty]
        add bp,di
        mov al,15
        push si
        push di
        push bx
        call putpix
        pop bx
        pop di
        pop si
.gn:    inc si
        cmp si,8
        jb .gc
        inc bx
        inc di
        cmp di,16
        jb .gr
        add word [tx],8
        jmp .g
.done:  ret

; putpix: AL colour index at CX=x, BP=y, through A0000h only (the standard modes map their whole
; frame there; no bank switch). kind 1 packed: one byte per pixel. kind 2 planar: write mode 2
; with the bit mask of the one pixel and all planes mapped. kind 3 CGA: read-modify-write of the
; interleaved byte (80 bytes per line, odd lines at +2000h). Keeps CX, BP.
putpix: push es
        push cx
        push bp
        push eax
        push ebx
        push edx
        mov [pcol],al
        mov ax,0xA000
        mov es,ax
        cmp byte [kind],1
        jne .pl
        movzx eax,bp
        movzx ebx,word [bpline]
        imul eax,ebx
        movzx ebx,cx
        add eax,ebx
        mov di,ax
        mov al,[pcol]
        stosb
        jmp .done
.pl:    cmp byte [kind],2
        jne .cga
        movzx eax,bp
        movzx ebx,word [bpline]
        imul eax,ebx
        mov ebx,ecx
        shr ebx,3
        add eax,ebx
        mov di,ax                       ; y*bpline + x/8
        mov dx,0x3C4
        mov al,2
        out dx,al
        inc dx
        in al,dx
        mov [pmask],al                  ; save the map mask
        mov al,0x0F
        out dx,al                       ; all planes
        mov dx,0x3CE
        mov al,5
        out dx,al
        inc dx
        mov al,2
        out dx,al                       ; write mode 2
        dec dx
        mov al,8
        out dx,al
        inc dx
        mov bx,cx
        and bx,7
        mov cl,bl
        mov al,0x80
        shr al,cl
        out dx,al                       ; bit mask: the one pixel
        mov al,[pcol]
        mov [es:di],al
        mov al,5
        dec dx
        out dx,al                       ; write mode 0 back
        inc dx
        mov al,0xFF
        out dx,al                       ; bit mask FFh back
        mov dx,0x3C4
        mov al,2
        out dx,al
        inc dx
        mov al,[pmask]
        out dx,al                       ; map mask back
        jmp .done
.cga:   movzx eax,bp
        mov ebx,eax
        and ebx,1
        shl ebx,13                      ; odd lines at +2000h
        shr eax,1
        imul eax,eax,80
        add eax,ebx                     ; + (y/2)*80
        movzx ebx,cx
        cmp byte [ncol],2
        jne .c4
        shr ebx,3                       ; 06h: one bit per pixel
        add eax,ebx
        mov di,ax
        mov al,[es:di]
        mov bx,cx
        and bx,7
        mov cl,bl
        mov ah,0x80
        shr ah,cl                       ; the pixel bit
        test byte [pcol],1
        jz .z6
        or al,ah
        jmp .w6
.z6:    not ah
        and al,ah
.w6:    mov [es:di],al
        jmp .done
.c4:    shr ebx,1                       ; 04h/05h: two 2-bit pixels per byte
        add eax,ebx
        mov di,ax
        mov bx,cx
        and bx,1
        shl bx,1
        mov cl,6
        sub cl,bl                       ; CL = the pixel's shift: 6 (left) or 4 (right)
        mov bl,[pcol]
        and bl,3
        shl bl,cl                       ; colour << shift
        push bx
        mov bh,3
        shl bh,cl
        not bh                          ; the 2-bit field mask
        mov al,[es:di]
        and al,bh
        pop bx
        or al,bl
        mov [es:di],al
.done:  pop edx
        pop ebx
        pop eax
        pop bp
        pop cx
        pop es
        ret

; ---------------------------------------------------------------- /A and /R
; Every mode in turn, 00h-13h. A beep for each mode once its pattern is up; any key for the next
; mode (Esc stops), or about 0.5 s each with /R. The summary lists each mode with the measured
; Hz/kHz and lines.
runall: mov word [rptr],rbuf
        mov si,mtab
        mov word [mnum],0
        mov byte [lastkey],0
.l:     mov ax,si
        sub ax,mtab
        cmp ax,MTN*11
        jae .done                       ; all 15 entries shown
        mov ah,0
        mov al,[si]
        mov [mode],ax
        inc word [mnum]
        call showone
        jc .skip
        cmp byte [robot],1
        je .r
        cmp byte [silent],1
        je .k1
        xor ah,ah
        int 0x16
        mov [lastkey],al
        jmp .k1
.r:     call rwait
        mov [lastkey],al
.k1:    call fmt1
        mov di,[rptr]
        mov si,tbuf
        call rcpy
        mov si,s_sep2
        call rcpyz
        mov [rptr],di
        call fmt2
        mov di,[rptr]
        mov si,tbuf
        call rcpy
        mov si,s_crlf0
        call rcpyz
        mov [rptr],di
        cmp byte [lastkey],27
        je .stop
        mov si,[entp]
        add si,11
        jmp .l
.skip:  mov di,[rptr]
        mov si,s_m
        call rcpyz
        mov al,[mode]
        call bhex2
        mov al,'h'
        stosb
        mov si,s_colon0
        call rcpyz
        mov si,[emsg]
        call rcpyd
        mov si,s_skip
        call rcpyz
        mov [rptr],di
        mov si,[entp]
        add si,11
        jmp .l
.stop:  mov di,[rptr]
        mov si,s_stopped
        call rcpyz
        mov [rptr],di
.done:  mov ax,3
        int 0x10
        mov di,[rptr]
        mov byte [di],0
        mov dx,s_res
        cmp byte [robot],1
        jne .rh
        mov dx,s_resr
.rh:    call dputs
        mov dx,rbuf
        call dputz
        mov ax,0x4C00
        jmp vexit

; ---------------------------------------------------------------- interactive menu (/I)
LROWS   equ 19                          ; list rows on screen
LTOP    equ 3

; /I: interactive menu over the standard modes in mtab; VGASHOW can show all 15 of them, so the
; list is mtab itself and [sel] is the entry index. Up/Down/PgUp/PgDn/Home/End move, Enter shows
; the selected mode (any key returns to the list, /S no key), Esc quits.
menu:   mov word [ecnt],MTN
        mov word [sel],0
        mov word [top],0
        mov byte [stat],0
.draw:  mov ax,3
        int 0x10
        mov ah,1                        ; hide the cursor
        mov cx,0x2000
        int 0x10
        call mdraw
.key:   xor ah,ah
        int 0x16
        cmp al,27
        je .quit
        cmp al,13
        je .show
        mov al,ah
        mov bx,[sel]
        cmp al,0x48                     ; up
        jne .k2
        or bx,bx
        jz .key
        dec bx
        jmp .mv
.k2:    cmp al,0x50                     ; down
        jne .k3
        inc bx
        cmp bx,[ecnt]
        jae .key
        jmp .mv
.k3:    cmp al,0x49                     ; page up
        jne .k4
        sub bx,LROWS
        jns .mv
        xor bx,bx
        jmp .mv
.k4:    cmp al,0x51                     ; page down
        jne .k5
        add bx,LROWS
        cmp bx,[ecnt]
        jb .mv
        mov bx,[ecnt]
        dec bx
        jmp .mv
.k5:    cmp al,0x47                     ; home
        jne .k6
        xor bx,bx
        jmp .mv
.k6:    cmp al,0x4F                     ; end
        jne .key
        mov bx,[ecnt]
        dec bx
.mv:    mov [sel],bx
        call mdraw
        jmp .key
.show:  mov ax,[sel]                    ; the mtab entry of the selection
        mov cl,11
        mul cl
        add ax,mtab
        mov si,ax
        mov ah,0
        mov al,[si]
        mov [mode],ax
        call showone
        jc .err
        cmp byte [silent],1             ; /S: no key wait after the mode
        je .sd
        xor ah,ah
        int 0x16
.sd:    call fmt1                       ; status line: last result
        mov di,stat
        mov si,s_last
        call rcpyz
        mov si,tbuf
        call rcpy
        mov si,s_sep2
        call rcpyz
        push di
        call fmt2
        pop di
        mov si,tbuf
        call rcpy
        mov byte [di],0
        jmp .draw
.err:   mov di,stat
        mov si,s_m
        call rcpyz
        mov al,[mode]
        call bhex2
        mov al,'h'
        stosb
        mov si,s_colon0
        call rcpyz
        mov si,[emsg]
        call rcpyd
        mov byte [di],0
        jmp .draw
.quit:  mov ax,3
        int 0x10
        mov ax,0x4C00
        jmp vexit

mdraw:  ; whole menu screen
        push es
        mov ax,0xB800
        mov es,ax
        xor di,di
        mov ax,0x0720
        mov cx,80*25
        rep stosw
        mov ax,ds
        mov es,ax                       ; the row buffer tbuf is in the data segment
        mov si,s_mt1
        mov dx,0x0002
        mov bl,0x0F
        call wtext
        mov si,s_mt2
        mov dx,0x0102
        mov bl,0x07
        call wtext
        ; keep the selection visible
        mov ax,[sel]
        cmp ax,[top]
        jae .t1
        mov [top],ax
.t1:    mov bx,[top]
        add bx,LROWS
        cmp ax,bx
        jb .t2
        sub ax,LROWS-1
        mov [top],ax
.t2:    xor cx,cx                       ; screen row index
.r:     mov bx,[top]
        add bx,cx
        cmp bx,[ecnt]
        jae .rd
        push cx
        mov di,tbuf                     ; "  12h   640x480x16 graphics"
        mov al,' '
        stosb
        stosb
        mov ax,bx
        mov cl,11
        mul cl
        add ax,mtab
        mov si,ax
        mov ah,0
        mov al,[si]                     ; mode
        call bhex2
        mov al,'h'
        stosb
        mov al,' '
        stosb
        stosb
        stosb
        mov ax,[si+2]                   ; xres
        movzx eax,ax
        call bdec
        mov al,'x'
        stosb
        mov ax,[si+4]                   ; yres
        movzx eax,ax
        call bdec
        mov al,'x'
        stosb
        movzx eax,byte [si+6]           ; colours
        call bdec
        push si
        cmp byte [si+1],0
        jne .mg
        mov si,s_text
        jmp .mt
.mg:    mov si,s_gfx
.mt:    call cpy
        pop si
.pad:   cmp di,tbuf+28
        jae .pe
        mov al,' '
        stosb
        jmp .pad
.pe:    xor al,al
        stosb
        pop cx
        push cx
        mov dh,cl
        add dh,LTOP
        mov dl,2
        mov bl,0x07
        mov ax,[top]
        add ax,cx
        cmp ax,[sel]
        jne .nh
        mov bl,0x70
.nh:    mov si,tbuf
        call wtext
        pop cx
        inc cx
        cmp cx,LROWS
        jb .r
.rd:    ; position indicator and status line
        mov di,tbuf
        mov si,s_m
        call cpy
        mov ax,[sel]
        mov cl,11
        mul cl
        add ax,mtab
        mov si,ax
        mov al,[si]                     ; the selected mode, in hex
        call bhex2
        mov al,'h'
        stosb
        mov si,s_ent
        call cpy
        movzx eax,word [sel]
        inc eax
        call bdec
        mov si,s_of
        call cpy
        movzx eax,word [ecnt]
        call bdec
        mov si,s_close
        call cpy
        xor al,al
        stosb
        mov si,tbuf
        mov dx,(LTOP+LROWS+1)*256+2
        mov bl,0x07
        call wtext
        mov si,stat
        mov dx,0x1802
        mov bl,0x0A
        call wtext
        pop es
        ret

wtext:  ; SI zero-terminated text, DH row, DL column, BL attribute
        push es
        mov ax,0xB800
        mov es,ax
        movzx ax,dh
        imul ax,ax,80
        movzx cx,dl
        add ax,cx
        shl ax,1
        mov di,ax
        mov ah,bl
.l:     lodsb
        or al,al
        jz .e
        stosw
        jmp .l
.e:     pop es
        ret

rcpy:   lodsb                           ; copy zero-terminated SI to DI (without the zero)
        or al,al
        jz .r
        stosb
        jmp rcpy
.r:     ret
rcpyz:  jmp rcpy                        ; zero-terminated, like rcpy
rcpyd:  lodsb                           ; copy '$'-terminated SI to DI (the emsg strings)
        cmp al,'$'
        je .r
        stosb
        jmp rcpyd
.r:     ret

rwait:  push es
        push bx
        xor ax,ax
        mov es,ax
        mov bx,[es:0x46C]
.w:     mov ah,1                        ; a key waiting?
        int 0x16
        jz .n
        xor ah,ah
        int 0x16
        cmp al,27
        je .x
.n:     mov ax,[es:0x46C]
        sub ax,bx
        cmp ax,9
        jb .w
        xor al,al
.x:     pop bx
        pop es
        ret

beep:   ; 1 kHz on the PC speaker for about 0.15 s (PIT channel 2)
        cmp byte [robot],1              ; /R: no beep
        jne .b
        ret
.b:     push es
        mov al,0xB6
        out 0x43,al
        mov ax,1193
        out 0x42,al
        mov al,ah
        out 0x42,al
        in al,0x61
        or al,3
        out 0x61,al
        xor ax,ax
        mov es,ax
        mov bx,[es:0x46C]
        add bx,3
.w:     cmp bx,[es:0x46C]
        jne .w
        in al,0x61
        and al,0xFC
        out 0x61,al
        pop es
        ret

efail:  push dx
        mov ax,3
        int 0x10
        mov dx,s_mode
        call dputs
        mov al,[mode]
        call dhex2
        mov dx,s_colon
        call dputs
        pop dx
        call dputs
        mov dx,s_crlf
        call dputs
        mov ax,0x4C01
        jmp vexit

; ---------------------------------------------------------------- text formatting into tbuf
fmt1:   ; "Mode 07h  720x400x2 text"
        push es
        mov ax,ds
        mov es,ax                       ; stosb below writes tbuf in the data segment
        mov di,tbuf
        mov si,s_m
        call cpy
        mov al,[mode]
        call bhex2
        mov al,'h'
        stosb
        mov al,' '
        stosb
        stosb
        movzx eax,word [xres]
        call bdec
        mov al,'x'
        stosb
        movzx eax,word [yres]
        call bdec
        mov al,'x'
        stosb
        movzx eax,byte [ncol]
        call bdec
        cmp byte [kind],0
        jne .g
        mov si,s_text
        call cpy
        jmp .z
.g:     mov si,s_gfx
        call cpy
.z:     xor al,al
        stosb
        pop es
        ret
fmt2:   ; "70.1 Hz  31.5 kHz  449 lines total"
        push es
        mov ax,ds
        mov es,ax
        mov di,tbuf
        movzx eax,word [hz]
        call bdec10
        mov si,s_hz
        call cpy
        movzx eax,word [khz]
        call bdec10
        mov si,s_khz
        call cpy
        movzx eax,word [vtot]
        call bdec
        mov si,s_lines
        call cpy
        xor al,al
        stosb
        pop es
        ret
fmt3:   ; the key line of the info box: "Press any key" (one mode), "Any key: back to the list"
        ; (/I) or "Any key = next mode, Esc = stop" (/A and /R)
        push es
        mov ax,ds
        mov es,ax
        mov di,tbuf
        cmp byte [allm],1
        je .a
        cmp byte [allm],2
        jne .s
        mov si,s_back
        jmp .c
.a:     mov si,s_next
        jmp .c
.s:     mov si,s_key
.c:     call cpy
        xor al,al
        stosb
        pop es
        ret
cpy:    lodsb
        or al,al
        jz .r
        stosb
        jmp cpy
.r:     ret
bhex2:  push ax
        shr al,4
        call .n
        pop ax
        and al,15
.n:     add al,'0'
        cmp al,'9'
        jbe .o
        add al,7
.o:     stosb
        ret
bdec:   push ebx
        push ecx
        push edx
        mov ebx,10
        xor cx,cx
.d:     xor edx,edx
        div ebx
        push dx
        inc cx
        or eax,eax
        jnz .d
.p:     pop ax
        add al,'0'
        stosb
        loop .p
        pop edx
        pop ecx
        pop ebx
        ret
bdec10: xor edx,edx
        mov ebx,10
        div ebx
        push dx
        call bdec
        mov al,'.'
        stosb
        pop ax
        add al,'0'
        stosb
        ret

; ---------------------------------------------------------------- refresh measurement (PIT ch0)
rdcnt:  xor al,al
        out 0x43,al
        in al,0x40
        mov ah,al
        in al,0x40
        xchg al,ah
        ret
pupd:   push ax
        push bx
        call rdcnt
        mov bx,[pprev]
        mov [pprev],ax
        sub bx,ax
        movzx ebx,bx
        add [pel],ebx
        add [pwt],ebx
        pop bx
        pop ax
        ret
waitvr: mov dword [pwt],0
        mov dx,[statusp]                ; 3DAh colour, 3BAh mono (MISC bit 0)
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

; Refresh: PIT channel 0 in mode 2, 30 frames between rising edges of the status port's bit 3,
; Hz x 10 = 1193182 * 10 / median counts per frame. Line frequency: Hz times the CRTC vertical
; total (CR06, CR07 bits 0/5, S3 CR5E bit 0, plus 2), read at the port MISC bit 0 selected.
measure:
        mov word [vfrn],0
        mov word [hz],0
        mov word [khz],0
        pushf
        cli
        mov al,0x34                     ; ch0 mode 2, same 18.2 Hz rate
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
        mov word [vfrn],1
        mov cx,30
.l:     call waitvr
        jc .zd
        add di,4
        mov eax,[pel]
        mov [di],eax
        inc word [vfrn]
        loop .l
        pop di
        call vmedian                    ; median frame period: robust against one long interrupt
        or eax,eax
        jz .z
        mov ecx,eax
        mov eax,11931820                ; Hz*10 = 1193182 * 10 / counts per frame
        xor edx,edx
        div ecx
        mov [hz],ax
.z:     cmp byte [vflag],1              ; /V keeps mode 2 for its call timing (vdone restores)
        je .z3
        pushf
        cli
        mov al,0x36                     ; ch0 back to mode 3
        out 0x43,al
        xor al,al
        out 0x40,al
        out 0x40,al
        popf
.z3:    ; vertical total from the CRTC at [crtcp] (incl. S3 CR5E bit 0) -> line frequency
        mov dx,[crtcp]
        mov ax,0x4838
        out dx,ax
        mov ax,0xA539
        out dx,ax
        mov al,6
        out dx,al
        inc dx
        in al,dx
        movzx bx,al
        dec dx
        mov al,7
        out dx,al
        inc dx
        in al,dx
        dec dx
        test al,1
        jz .v1
        add bx,0x100
.v1:    test al,0x20
        jz .v2
        add bx,0x200
.v2:    mov al,0x5E
        out dx,al
        inc dx
        in al,dx
        test al,1
        jz .v3
        add bx,0x400
.v3:    add bx,2
        mov [vtot],bx
        movzx eax,word [hz]             ; kHz*10 = Hz*10 * lines / 1000
        movzx ebx,bx
        imul eax,ebx
        xor edx,edx
        mov ebx,1000
        div ebx
        mov [khz],ax
        ret
.zd:    pop di                          ; timeout inside the frame loop
        jmp .z

; ---------------------------------------------------------------- /V helpers and exit
vexit:  push ax                         ; AX = exit code (AH=4Ch on entry)
        mov bx,1
        mov ah,0x68                     ; commit a redirected log
        int 0x21
        call vdone                      ; close the /V log
        mov ah,0x0D                     ; SMARTDRV: the log and VGASHOW.DBG
        int 0x21
        pop ax
        int 0x21

; /V debug log (shared with VBESHOW, S3ROM and VALIDATE)
%include "vdebug.inc"

; ---------------------------------------------------------------- DOS output
dputs:  mov ah,9
        int 0x21
        ret
dputz:  push si
        mov si,dx
.l:     lodsb
        or al,al
        jz .e
        mov dl,al
        mov ah,2
        int 0x21
        jmp .l
.e:     pop si
        ret
dputc:  mov ah,2
        int 0x21
        ret
dhex2:  push ax
        shr al,4
        call .n
        pop ax
        and al,15
.n:     add al,'0'
        cmp al,'9'
        jbe .o
        add al,7
.o:     mov dl,al
        push ax
        mov ah,2
        int 0x21
        pop ax
        ret

; ---------------------------------------------------------------- data
s_use   db 'VGASHOW ',VERSION,' - standard video mode viewer (MDA/CGA/EGA/VGA modes 00h-13h)',13,10
        db '  VGASHOW               list the 15 standard modes with resolution and colour depth',13,10
        db '  VGASHOW mode [/S]     show one mode; mode in hex: 0D, 0x0D or 0Dh; any key returns',13,10
        db '  VGASHOW /A [/S]       every mode in turn (00h-13h): beep when shown,',13,10
        db '                        any key = next mode, Esc = stop, summary at the end',13,10
        db '  VGASHOW /R [/S]       robot: as /A, each mode about 0.5 s, no keys (Esc stops); for',13,10
        db '                        logs of every mode switch, e.g. VGASHOW /R /V > VGASHOW.LOG',13,10
        db '  VGASHOW /I [/S]       interactive: arrows select a mode, Enter shows it,',13,10
        db '                        any key returns to the list, Esc quits',13,10
        db '  /V                    debug log: ROM version, BIOS calls, registers and timing in VGASHOW.DBG',13,10
        db '  /S                    silent: no key waits',13,10
        db '  /H, /?, /HELP         this help',13,10
        db 'Each mode shows a test pattern (checker in text modes, 16 bars in graphics modes)',13,10
        db 'with an info box centred on the screen (mode, resolution, measured refresh, line',13,10
        db 'frequency, total lines, and the key that follows), then the result line on return:',13,10
        db 'mode, resolution, measured refresh, line frequency and total lines; any key returns.',13,10
        db 'All standard modes are at most 31.5 kHz and 70 Hz, safe for every VGA monitor.',13,10,'$'
s_vname db 'VGASHOW.DBG',0
s_vnomem db 'VGASHOW ',VERSION,': not enough memory for the /V debug buffer, /V ignored.',13,10,'$'
s_bad   db 'VGASHOW ',VERSION,': bad argument.',13,10,13,10,'$'
s_badmode db 'no such mode (00h-13h)$'
s_list  db 13,10,'Mode  Resolution',13,10,'$'
s_crlf  db 13,10,'$'
s_mode  db 'VGASHOW ',VERSION,': mode $'
s_colon db ': $'
s_ver   db 'VGASHOW ',VERSION,': $'
s_m     db 'Mode ',0
s_text  db ' text',0
s_gfx   db ' graphics',0
s_hz    db ' Hz  ',0
s_khz   db ' kHz  ',0
s_lines db ' lines total',0
s_key   db 'Press any key',0
s_back  db 'Any key: back to the list',0
s_next  db 'Any key = next mode, Esc = stop',0
s_sep   db ', $'
s_sep2  db ', ',0
s_crlf0 db 13,10,0
s_colon0 db ': ',0
s_skip  db ', skipped',13,10,0
s_stopped db 'Stopped with Esc.',13,10,0
s_res   db 'VGASHOW ',VERSION,' /A results:',13,10,'$'
s_resr  db 'VGASHOW ',VERSION,' /R results:',13,10,'$'
s_mt1   db 'VGASHOW ',VERSION,' - standard modes 00h-13h',0
s_mt2   db 'Up/Down/PgUp/PgDn/Home/End select, Enter show, Esc quit',0
s_last  db 'Last: ',0
s_ent   db ' (',0
s_of    db ' of ',0
s_close db ')',0

silent  db 0
allm    db 0
robot   db 0
vreq    db 0
lastkey db 0
mode    dw 0
emsg    dw 0
entp    dw 0
mnum    dw 0
rptr    dw 0
kind    db 0
ncol    db 0
crtcp   dw 0
statusp dw 0
xres    dw 0
yres    dw 0
bpline     dw 0
tseg    dw 0
hz      dw 0
khz     dw 0
vtot    dw 0
pprev   dw 0
ln      db 0                            ; info box: the line being drawn (0-2)
ncols   dw 0                            ; oline text mode: the BDA columns
pcol    db 0                            ; putpix: the colour
pmask   db 0                            ; putpix: the saved sequencer map mask
grow    db 0                            ; drawline: the glyph row being plotted
tx      dw 0
ty      dw 0
tw      dw 0
tch     dw 0
align 4
font    dd 0
pel     dd 0
pwt     dd 0
t0      dd 0
tbuf    times 96 db 0
pat     times 320 db 0
section .bss
rbuf    resb 4096
stat    resb 100
ecnt    resw 1
sel     resw 1
top     resw 1
