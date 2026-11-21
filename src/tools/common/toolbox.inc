; toolbox.inc - shared helpers of S3ROM.COM and VALIDATE.COM (from the split of S3TEST/S3COMPAT)
;
; Everything both tools need identically: the output buffer (obuf, written to stdout by the tool's
; main or flushed per test when stdout is a file), the print helpers, the S3 register read/unlock
; helpers, the PIT helpers, the PASS/FAIL/WARN/INFO/SKIP result machinery with the per-category
; counts, and the BIOS tick run time. measure/waitvr/setbank differ between the tools (register
; contracts) and stay in each tool.
;
; Output: putc appends AL to the buffer at [bp_] (obuf is its start) and tracks the column in
; [col]; puts prints a '$' string at DX; putz a 0-terminated string at SI. result AL=1 PASS, 0 FAIL;
; ccount AL = 0 pass, 1 fail, 2 info, counted by category into catcnt (the category is the 5-column
; field at the start of the current line, [lst]); skip prints a SKIP line (DX text, SI reason).
; flush writes the buffer to stdout and commits it when [tofile], then restarts the buffer.

NCAT    equ 7                           ; ROM MDA CGA EGA VGA VBE S3
catnames db 'ROM  MDA  CGA  EGA  VGA  VBE  S3   '

; Print PASS (AL=1) or FAIL (AL=0) and count it.
result: push ax
        push ax
        xor al,1                        ; ccount: 0 pass, 1 fail
        call ccount
        pop ax
        or al,al
        jz .f
        inc word [npass]
        mov dx,s_pass
        jmp .p
.f:     inc word [nfail]
        mov dx,s_fail
.p:     call puts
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

; Print the test name at DX, the fail bits in [tmp] and PASS (bits 0) or FAIL.
bits_result:
        call puts
        mov al,[tmp]
        call phex2
        cmp byte [tmp],0
        sete al
        call result
        ret

; Count AL (0 pass, 1 fail, 2 info) in the category of the current line ([lst]): the 5-column field
; at its start, one of catnames. catcnt: 4 words per category (PASS, FAIL, WARN, INFO).
ccount: pusha
        push es
        push ds
        pop es
        movzx bx,al
        cmp al,2
        jne .b
        mov bx,3                         ; info is the 4th word
.b:     shl bx,1
        xor cx,cx
.c:     mov si,cx
        imul si,si,5
        add si,catnames
        mov di,[lst]
        push cx
        mov cx,3
        repe cmpsb
        pop cx
        je .f
        inc cx
        cmp cx,NCAT
        jb .c
        jmp .x                          ; no category (cannot happen)
.f:     imul si,cx,8
        add si,bx
        inc word [catcnt+si]
.x:     mov ax,[bp_]                    ; the next line starts after this one
        add ax,8                        ; (the result text and CR LF follow)
        mov [lst],ax
        pop es
        popa
        ret

; Summary by category, one line each with its counts ("VGA  PASS 12  FAIL 0  WARN 0  INFO 1")
catsum: xor cx,cx
.l:     mov bx,cx
        imul bx,bx,8
        mov ax,[catcnt+bx]
        or ax,[catcnt+bx+2]
        or ax,[catcnt+bx+4]
        or ax,[catcnt+bx+6]
        jz .n
        push cx
        mov si,cx
        imul si,si,5
        add si,catnames
        push es
        push ds
        pop es
        mov di,[bp_]
        mov cx,5
        rep movsb
        pop es
        mov [bp_],di
        mov dx,s_cp
        call puts
        movzx eax,word [catcnt+bx]
        call pdec
        mov dx,s_cf
        call puts
        movzx eax,word [catcnt+bx+2]
        call pdec
        mov dx,s_cw
        call puts
        movzx eax,word [catcnt+bx+4]
        call pdec
        mov dx,s_ci
        call puts
        movzx eax,word [catcnt+bx+6]
        call pdec
        mov dx,s_sum3
        call puts
        pop cx
.n:     inc cx
        cmp cx,NCAT
        jb .l
        ret

; A test or step this card does not get: "<text>  SKIP: <reason>" (DX text, SI reason). Not a result,
; not in the counts by category; counts [nskip].
skip:   call puts
        mov dx,s_skip
        call puts
        mov dx,si
        call puts
        mov dx,s_sum3
        call puts
        cmp byte [vflag],1              ; /V: the line into the debug log too, as result does
        jne .nv
        pusha
        mov si,[vls]
        mov cx,[bp_]
        sub cx,si
        call vcopy
        popa
.nv:    mov ax,[bp_]                    ; the next line starts here (ccount and /V find it by [lst]/[vls])
        mov [lst],ax
        mov [vls],ax
        inc word [nskip]
        ret

; Write the buffer to stdout and commit it (INT 21h AH=68h) when stdout is a file ([tofile]), then
; restart the buffer, so a freeze loses nothing.
flush:  cmp byte [tofile],1
        jne .r
        pusha
        mov cx,[bp_]
        sub cx,obuf
        jz .x
        mov dx,obuf
        mov bx,1
        mov ah,0x40
        int 0x21
        mov bx,1
        mov ah,0x68                     ; commit file (DOS 3.3+)
        int 0x21
.x:     mov word [bp_],obuf
        mov ax,obuf
        mov [lst],ax
        mov [vls],ax
        popa
.r:     ret

; Unlock the S3 extended registers: SR08 = 06h, CR38 = 48h, CR39 = A5h.
unlock: push ax
        push dx
        mov dx,0x3C4
        mov ax,0x0608
        out dx,ax
        mov dx,0x3D4
        mov ax,0x4838
        out dx,ax
        mov ax,0xA539
        out dx,ax
        pop dx
        pop ax
        ret

; Read CRTC register AL into AH (port 3D4h/3D5h).
rdcr:   push dx
        mov dx,0x3D4
        out dx,al
        inc dx
        in al,dx
        mov ah,al
        pop dx
        ret

; Read sequencer register AL into AH (port 3C4h/3C5h).
rdsr:   push dx
        mov dx,0x3C4
        out dx,al
        inc dx
        in al,dx
        mov ah,al
        pop dx
        ret

rdcnt:  xor al,al                       ; latch channel 0 -> AX
        out 0x43,al
        in al,0x40
        mov ah,al
        in al,0x40
        xchg al,ah
        ret
pupd:   push ax                         ; add the PIT counts since the last call to [pel] and [pwt]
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

; Run time from the BIOS tick (0040:006C, 18.2 per second; a tick that falls inside a long CLI is lost).
; tickrd: EAX = the tick count. runtime: prints the time since [runt0] as "x.y s" (midnight handled).
tickrd: push es
        xor ax,ax
        mov es,ax
        pushf
        cli
        mov eax,[es:0x46C]
        popf
        pop es
        ret
runtime:
        push edx
        push ecx
        call tickrd
        sub eax,[runt0]
        jae .p
        add eax,0x1800B0                ; past midnight: ticks per day
.p:     mov ecx,655360                  ; tenths of a second: ticks * 10 * 65536 / 1193182
        mul ecx
        mov ecx,1193182
        div ecx
        call pdec10
        pop ecx
        pop edx
        ret

; Output helpers: everything goes to the buffer obuf ([bp_] is the write pointer).
putc:   push di                         ; AL -> buffer
        mov di,[bp_]
        mov [di],al
        inc word [bp_]
        cmp al,10
        jne .c
        mov byte [col],0
        mov [lst],di                    ; a newline: the next line starts here (ccount finds the
        inc word [lst]                  ; category column through [lst])
        jmp .x
.c:     cmp al,32
        jb .x
        inc byte [col]
.x:     pop di
        ret
puts:   push si                         ; DX -> '$' string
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
putz:   push si                         ; SI -> 0-terminated string
        push ax
.l:     lodsb
        or al,al
        jz .e
        call putc
        jmp .l
.e:     pop ax
        pop si
        ret
putf:   push si                         ; ES:SI -> 0-terminated string, CX chars at most; DS stays
        push ax                         ; the tool's segment (putc is DS-relative)
.l:     jcxz .e
        mov al,es:[si]
        inc si
        or al,al
        jz .e
        call putc
        loop .l
.e:     pop ax
        pop si
        ret
sp1:    push ax
        mov al,' '
        call putc
        pop ax
        ret
phex4:  push ax
        mov al,ah
        call phex2
        pop ax
phex2:  push ax
        shr al,4
        call nib
        pop ax
        push ax
        and al,0x0F
        call nib
        pop ax
        ret
nib:    push ax
        add al,'0'
        cmp al,'9'
        jbe .o
        add al,7
.o:     call putc
        pop ax
        ret
pdec:   push eax                        ; EAX unsigned, kept (the VALIDATE code relies on it)
        push ebx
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
        call putc
        loop .p
        pop edx
        pop ecx
        pop ebx
        pop eax
        ret

pdec10: push eax                        ; EAX = value*10 -> "x.y", kept
        push edx
        push ebx
        xor edx,edx
        mov ebx,10
        div ebx
        push dx
        call pdec
        mov al,'.'
        call putc
        pop ax
        add al,'0'
        call putc
        pop ebx
        pop edx
        pop eax
        ret

; ---- data shared by both tools ----
s_pass  db '  PASS',13,10,'$'
s_fail  db '  FAIL',13,10,'$'
s_info  db '  INFO',13,10,'$'
s_skip  db '  SKIP: $'
s_sum3  db 13,10,'$'
s_cp    db 'PASS $'
s_cf    db '  FAIL $'
s_cw    db '  WARN $'
s_ci    db '  INFO $'

npass   dw 0
nfail   dw 0
nwarn   dw 0
ninfo   dw 0
nskip   dw 0                            ; SKIP lines (tests and steps not run on this card)
catcnt  times NCAT*4 dw 0               ; per category: PASS, FAIL, WARN, INFO
runt0   dd 0                            ; BIOS tick at the start
bp_     dw 0                            ; write pointer into obuf
lst     dw 0                            ; start of the current result line in obuf
vls     dw 0                            ; /V: start of the current line in obuf
col     db 0                            ; the column putc is at (tdots)
pel     dd 0
pwt     dd 0
pprev   dw 0
; obuf: is NOT defined here: each tool defines it as its very last line, so the output
; buffer runs to the top of the segment and overwrites nothing (as in the old S3TEST/S3COMPAT).
