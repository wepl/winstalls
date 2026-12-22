_FAST	; to use $80000 fast mem if not at $80000
;*--------------------------------------------------------------------------- 
;	:Program.	Disposable Hero.asm
;	:Contents.	Slave for "Disposable Hero" from Digital integratio
;	:Author.	CFou!
;	:History.	03.04.06
;	:Requires.	-
;	:Copyright.	Public Domain 
;	:Language.	68000 Assembler 
;	:Translator.	Barfly
;	:To Do.
;---------------------------------------------------------------------------* 
	IFD _FAST
	OUTPUT	DisposableHero-fast.slave
	else
	OUTPUT	DisposableHero.slave
	ENDC

	BOPT	O+		;enable optimizing
	BOPT	OG+		;enable optimizing
	BOPT	ODd-		;disable mul optimizing
	BOPT	ODe-		;disable mul optimizing
	BOPT	w4-		;disable 64k warnings
	BOPT	wo-		;disable optimizer warnings
	;BOPT	c-		;loawcase	= uppervase
	SUPER	

	INCDIR	Include:
	INCLUDE	whdload.i
	INCLUDE	whdmacros.i

lgsave		=	2048
_DestLoad	=	$a000
fastmem		=	$80000

	IFD _FAST
CHIPMEMSIZE	=	$80000
FASTMEMSIZE	=	$80000
	else
CHIPMEMSIZE	=	$80000*2
FASTMEMSIZE	=	$80000*0
	ENDC
BASEMEM		=	CHIPMEMSIZE
EXPMEM		=	FASTMEMSIZE

_base
		SLAVE_HEADER		;ws_Security + ws_ID
		dc.w	17		;ws_Version
		dc.w	WHDLF_NoError|WHDLF_EmulTrap|WHDLF_ClearMem|WHDLF_NoKbd	;ws_flags
		dc.l	BASEMEM		;ws_BaseMemSize
		dc.l	0		;ws_ExecInstall
		dc.w	_start-_base	;ws_GameLoader
		dc.w	_data-_base	;ws_CurrentDir
		dc.w	0		;ws_DontCache
_keydebug	dc.b	$5f		;ws_keydebug
_keyexit	dc.b	$5d		;ws_keyexit = *
_expmem		dc.l	EXPMEM		;ws_ExpMem
		dc.w	_name-_base	;ws_name
		dc.w	_copy-_base	;ws_copy
		dc.w	_info-_base	;ws_info
                dc.w	0					;ws_kickname
                dc.l	0					;ws_kicksize
                dc.w	0					;ws_kickcrc
                dc.w	_config-_base				;ws_config   		; V17

;===========================================================================

	IFD BARFLY
	DOSCMD	"WDate	>T:date"
	ENDC

_data		dc.b	'data',0
	IFD _FAST
_name		dc.b	"Disposable Hero - fast- (disks version)",0
	else
_name		dc.b	"Disposable Hero (disks version) ",0
	ENDC
_copy		dc.b	"1994 EUPHORIA ",0
_info		dc.b	"Install done by CFou!",10
		dc.b	"Version 1.7 "
	IFD BARFLY
		INCBIN	"T:date"
	ENDC
		dc.b	0
_config		dc.b    0
		even


;====================================================================== 
	even

;====================================================================== 
_start	;	A0 = resident loader
;====================================================================== 
	
StackSSP=$45800-$100
StackUSP=$45800
	
		lea	_resload(pc),a1
		move.l	a0,(a1)		;save for later use

		lea	_trap0(pc),a0
		move.l	a0,$80
	
		LEA	_FastBaseAdr(PC),A0
		move.l	_expmem(pc),(a0)

	
	IFD _FAST
		;nothing
	else
		MOVE.L	#fastmem,(A0)
	ENDC

		move.w	#$700,sr
		move.l	(a0),a1
		add.l	#StackUSP,a1
		move.l	a1,a7
		trap	#0
_trap0
		move.l	(a0),a1
		add.l	#StackSSP,a1
		move.l	a1,a7

		LEA	$30000,A0
		MOVEQ	#0,D0
		MOVE.L	#$1600,D1
		MOVEQ	#0,D2
		bsr	_ReadDiskPart

		LEA	$30000,A0

		MOVE.W	#$4E40,$cac(A0)

		LEA	.modif1(PC),A1
		MOVE.L	A1,$80
		MOVE.l	#$80000,D5
		MOVE.L	_FastBaseAdr(PC),D6

		move.l	#$4e714e71,$d8(a0)	; cacr

		move.w	#$601a,$ec(a0)	; cia bug

		patch	$12a(a0),.modif1b
		bsr	_FlushCache
		JMP	$B8(A0)
.modif1b
.enc
		move.w	(a0)+,(a1)+
		dbf	d0,.enc

		move.l	#$4eb80090,$c6c

		patch	$90,.decode0

		patch	$c88,.decode
;		lea	$7000,a7

		bsr	_FlushCache
		jmp	$c34
.decode0
		jsr	$c88
		move.b d1,-(a1)
		rts

.decode		MOVEQ	#0,D1
.enc3		LSR.L	#1,D5
		BEQ.b	.skip
		ADDX.W	D1,D1
		DBRA	D0,.enc3
		RTS
.skip		MOVE.L	-(A2),D5
		ROXR.L	#1,D5
		ADDX.W	D1,D1
		DBRA	D0,.enc3
		RTS

.modif1		MOVE.L	A1,-(SP)

		move.l	#$4cdf7fff,$14d2
		patch	$1366,_interuptFix	; warning modify checksum 
						; paramam main loader file
						; $177c & A2	=$7006
						; D6		=$14
		patch	$db6,loader0
		
		move.w	#$1a0,$1588	;rippe $1fc dans copperlist
		bsr	_FlushCache

		MOVE.L	(SP)+,A1
		PEA	_RTS(PC)
		MOVE.L	(SP),6(SP)
		ADDq.L	#4,SP
		RTE
_RTS		RTS

_interuptFix
		lea	$57a8,a5
		lea	$dff000,a6
		movem.l	d0-a6,-(a7)
		tst.w	-$424e(a5)
		beq	_1444
		jmp 	$1372
_1444
		jmp	$1444

_DecodedRegister
		dc.l	$00000001,$0000030c,$ffff87f5,$ffffc012
		dc.l	$ffff97fb,$ffffc004,$00000014,$0000ffff
		dc.l	$00bfe001,$00007aff,$00007006,$00bfd100
		dc.l	$00dff024,$000057a8,$00dff000,$0
loader0
		lea	_DecodedRegister,a6
		movem.l	(a6)+,d0-a6
		lea	$dff000,a6
		MOVE.L	a2,-$3FDC(A5)
		MOVEM.l	D0-D2/A0-A1/a3-a6,-(SP)
		movem.l	d0,-(a7)
		move.l	#$4000*2,d0
		bsr	BeamDelay
		movem.l	(a7)+,d0
;		move.w	#$f0,$dff180
.enc
		lea	$57a8,a5
		lea	$dff000,a6
		BTST	#7,$BFE001	; press fire 0 skip text
		BNE	.enc
		TST.W	-$401C(A5)
		BEQ	.endload

		MOVE.L	-$3FDC(A5),A1

.endload
		move.l	#$14,d6
.next

		lea	$57a8,a5
		lea	$dff000,a6

		MOVE.L	_Numdisk(PC),D0
		MOVE.L	#$1800,D1
		MOVE.L	_StartTrack(PC),D2
		MULU	#$1800,D2
		MOVE.L	-$3FDC(A5),A0
		SUBQ.L	#6,A0
		sub.l	#$200,d2

		bsr	_ReadDiskPart
		LEA	_StartTrack(PC),A0
		ADDQ.L	#1,(A0)
		ADD.L	#$1800-8,-$3FDC(A5)
		SUBQ.W	#1,D6
		BCC	.next
		lea	$57a8,a5
		lea	$dff000,a6

		CLR.W	-$401C(A5)
		SUBQ.L	#6,A1

		LEA	(A1),A0
		move.w	#$4e41,$d8(a0)

		LEA	.modif2(PC),A1
		MOVE.L	A1,$84
.endload2	MOVEM.l	(SP)+,D0-D2/A0-A1/a3-a6

		move.w	#$700f,$dff096	; debug sound
		MOVEQ	#0,D1
;		jmp	$7004
		JMP	$E0A

.modif2		move.w	#$4e41,$446

		PEA	.cont(PC)
		MOVE.L	(SP)+,$84
		PEA	_RTS(PC)
		MOVE.L	(SP),6(SP)
		ADDQ.L	#4,SP
		RTE

.cont		MOVE.L	A0,-(SP)
		MOVE.L	6(SP),A0
		PEA	.cont2(PC)

		MOVE.L	(A0),-(SP)
		MOVE.L	8(SP),A0
		RTS

.cont2		MOVE.L	A1,A0

		MOVEM.l	A0-A1,-(SP)
		MOVE.L	#$45800,$14+2(A0)	; fix stack


		patch	$5c(A0),_loader2
		MOVEM.l	(SP)+,A0-A1

		move.l	a1,a0
		move.w	#$4e41,$11c(a0)

		bsr	_FlushCache

		LEA	_SaveAdr(PC),A0
		MOVE.L	A1,(A0)
		LEA	patch(PC),A0
		MOVE.L	A0,$84
		MOVE.L	(SP)+,A0
		PEA	_RTS(PC)
		MOVE.L	(SP),6(SP)
		ADDQ.L	#4,SP
		RTE

_loader2	MOVEM.l	D0-D2/A0/A1,-(SP)
		MOVE.L	$3BDC(A4),A1

		cmp.l	#$1d0f2,$6c
		bne	.no4
		move.l	#$1afd4,$6c
		move.w	#$f0,$dff180	; fix SMC outro
.no4


.next		MOVE.L	_Numdisk(PC),D0
		MOVE.L	#$1800,D1
		MOVEQ	#0,D2
		MOVE.W	$3BE0(A4),D2
		MULU	#$1800,D2
		MOVE.L	$3BDC(A4),A0
		SUBQ.L	#6,A0

		sub.l	#$200,d2
		bsr	_ReadDiskPart

		ADDQ.W	#1,$3BE0(A4)
		ADD.L	#$1800-8,$3BDC(A4)
		SUBQ.W	#1,D6
		BNE	.next

		CLR.W	$3BE2(A4)

		MOVEM.l	(SP)+,D0-D2/A0/A1
		MOVEQ	#0,D1
		MOVE.W	#1,$BE
		MOVE.L	_SaveAdr(PC),-(SP)
		ADD.L	#$BA,(SP)
		RTS

patch		MOVE.L	A0,-(SP)
		MOVE.L	6(SP),A0
		MOVE.L	(A0),A0

		cmp.l	#$32000,$1982+2(a0)
		bne	.pas2
		patchs	$1982(a0),.patchOutro
.pas2
		patchs	$188c(a0),.WaitMouseBetweenLevels

		move.w	#$4e41,$726(a0)

		MOVE.L	D0,-(SP)

		MOVEM.l	A0,-(SP)
		add.L	#$1396,a0

		MOVE.W	#$4E71,(A0)+	; rippe protection
		MOVE.W	#$4E71,(A0)+
		MOVE.W	#$4E71,(A0)+
		bsr	_FlushCache
		MOVEM.l	(SP)+,A0

		MOVE.L	(SP)+,D0
		MOVE.L	A0,6(SP)
		LEA	.modif3(PC),A0
		MOVE.L	A0,$84
		MOVE.L	(SP)+,A0
		RTE

.WaitMouseBetweenLevels
		bsr	.WaitMouse
		move.w	#$80,$b6
		rts

.WaitMouse	
.w		btst	#6,$bfe001
		beq.s	.e
		btst	#7,$bfe001
		bne.s	.w
.e		rts
	
.modif3		MOVE.L	A0,-(SP)
		LEA	(A3),A0

		MOVEM.l	A0/A1,-(SP)
;		MOVE.L	#$86,D0
		patchs	$86(A0),loader3
		move.w	#$4e71,$86+6(a0)	;fix access fault 68000 (odd adress) 

		cmp.l	#$1d0f2,$6c
		bne	.no4
		move.l	#$1afd4,$6c
		move.w	#$f0,$dff180	; fix SMC outro
.no4

		lea	$1d0f4,a0
		lea	.patchbug(pc),a1
		cmp.w	#$287a,(a0)
		bne	.no
		move.w	#$4ef9,(a0)+
		move.l	a1,(a0)+
		move.w	#$4e71,(a0)
	
		move.l	#$4e714e71,$1d00c
		move.w	#$4e71,$1d00c+4	;fix access fault 68000 (odd adress) 
.no
		lea	$1cfba,a0
		lea	.patch_SMC(pc),a1
		cmp.l	#$22b8006c,(a0)
		bne	.no1
		move.w	#$4eb9,(a0)+	; other self modifying code
		move.l	a1,(a0)+
		move.l	#$4e714e71,(a0)+

		lea	$1d150,a0
		pea	.SMCOutro(pc)
		move.w	#$4ef9,(a0)
		move.l	(a7)+,2(a0)
		move.l	#$4e714e75,_SaveAdr3
.no1

		lea	$1d0fc,a0
		lea	.patch_SMC(pc),a1
		cmp.l	#$285f6050,(a0)
		bne	.no2
		nop
;		lea	$1d0f2,a0
;		move.w	#$4ef9,(a0)+	; other self modifying code
;		move.l	a1,(a0)+
		
.no2
		bsr	_FlushCache

		MOVEM.l	(SP)+,A0/A1
		MOVE.L	(SP)+,A0
		JSR	(A3)
		cmp.l	#$1d0f2,$6c
		bne	.no5
		move.l	#$1afd4,$6c
	;	move.w	#$f0,$dff180	; fix SMC outro
.no5
		RTE

.patchOutro
		patchs	$32180,.patchOutro2
		bsr	_FlushCache
		jsr	$32000
		rts

.patchOutro2	cmp.l	#$33682508,$34d1e
		bne	.no6
	;	move.w	#$4e75,$34d1e	; Fix access fault at $100000 no-GFX bug
		patch	$34d1e,.patchOutro3
.no6		lea	$1f400,a1
		bsr	_PatchBlt
		bsr	_FlushCache
		rts
.patchOutro3
	move.l	a0,-(a7)
	sub.l	_FastBaseAdr(pc),a0
	add.l	#$2508,a0
	cmp.l	#$80000-1,a0
	bhi	.skip
	move.l	(a7)+,a0
	move.w	$2508(a0),$f6e(a1)
	move.w	$2508(a0),$f6e(a2)
	rts
.skip
	move.l	(a7)+,a0
	rts

_SaveAdr1=$a4
_SaveAdr2=_SaveAdr1+4
_SaveAdr3=_SaveAdr1+8

.SMCOutro	move.l	a0,_SaveAdr1
		move.l	_SaveAdr2,a0
		pea	(a0)			
		move.l	_SaveAdr1,a0
		rts
.patch_SMC2
		jmp	$1d150

.patch_SMC	;move.l	$6c,(a1)
		move.l $6c,_SaveAdr2
		cmp.l	#$ffffffff,$1d150+2
		bne	.pas
		pea	.SMCOutro(pc)
		move.w	#$4ef9,$1d150
		move.l	(a7)+,$1d150+2
		jsr	_SaveAdr3
.pas
		nop
		nop
		nop
		nop
		move.b	#0,-$1e75(a2)
		nop
		rts

.patchbug	move.l	$1d382,a4
		subq.w	#1,$12(a4)

;		cmp.l	#$1d0f2,$1d152
		cmp.l	#$1d0f2,_SaveAdr2
		bne	.no3
;		move.l	#$1afd4,$1d152
		move.l	#$1afd4,_SaveAdr2
;		move.w	#$f0,$dff180
.no3
		jmp $1d0fc


touche		move.b	$bfec01,d0
		movem.l	d0,-(sp)
		not.b	d0
		ror.b	#1,d0

		cmp.b	_keyexit(pc),D0
		beq	_Exit

		cmp.b	#$58,d0
		bne	.no_f9
		move.w	#$f0,$dff180
.no_f9:
		cmp.b	#$46,d0
		bne	.no_del
		move.b	#$1,$1f4f
		move.w	#$f0,$dff180
.no_del
		cmp.b	#$5f,d0
		bne	.no_help
		move.b	#$1,$1f4f
		move.w	#$f0,$dff180
.no_help

		cmp.b	#$50,d0
		bne	.no_f1
		add.b	#$1,$1f33
	;	move.w	#$f0f,$dff180
.no_f1:
		cmp.b	#$51,d0
		bne	.no_f2
		move.b	#$1,$17d10
		move.w	#$ff0,$dff180
.no_f2:
		movem.l	(sp)+,d0
		rts

_load		lea	$17508,a1
		Movem.l d0-a6,-(a7)
		move.l	_FastBaseAdr(pc),a3

		lea	save_game_name(pc),a0
		move.l	a3,a1
		add.l	#$b230,a1
		clr.l	d1
		move.l	#$80,d0
		move.l	(_resload,pc),a2
		jsr (resload_LoadFileOffset,a2)

		move.l	_FastBaseAdr(pc),a3
		cmp.l	#$23f800b0,$2066(a3)	; patch cache bug on 060 (keyboard crash)
		bne	.no
		pea	_debug060key(pc)
		move.w	#$4ef9,$2066(a3)
		move.l	(a7)+,$2066+2(a3)

.no		cmp.l	#$1773a,$6c5c4+2
		bne	.no2
		pea	_save(pc)
		move.w	#$4eb9,$6c5c4
		move.l	(a7)+,$6c5c4+2)
.no2		Movem.l (a7)+,d0-a6
		rts

_debug060key
;		move.w	#$4ef9,$82070
;		move.l	$b0,$82072	; just cache pb
		move.l	a0,_SaveAdr1
		move.l	_FastBaseAdr(pc),a0
		add.l	#$2070,a0
		move.w	#$4ef9,(a0)+
		move.l	$b0,(a0)		
		move.l	_SaveAdr1,a0
	
		tst.l	$b0
		beq	.pas
		nop
		nop
		nop
		move.l	a0,_SaveAdr1
		move.l	_FastBaseAdr(pc),a0
		add.l	#$2070,a0
		pea	(a0)			
		move.l	_SaveAdr1,a0
		rts
;		move.w	#$f0,$dff180
;		jmp	$82070
.pas
		move.l	a0,_SaveAdr1
		move.l	_FastBaseAdr(pc),a0
		add.l	#$2076,a0
		pea	(a0)			
		move.l	_SaveAdr1,a0
		rts
		;jmp	$82076

_save		move.l	$1773a,a1	; save high score in mem
		Movem.l d0-a6,-(a7)
		move.l	a0,a1
		lea	save_game_name(pc),a0
;		lea	fastmem+$b230,a1
		clr.l	d1
		move.l	#$80,d0
		move.l	(_resload,pc),a2
		jsr (resload_SaveFileOffset,a2)
	
		Movem.l (a7)+,d0-a6
		rts

save_game_name	dc.b	'DisposableHero.save',0
		even

preptouche	movem.l	a0-a2,-(a7)
		move.l	_FastBaseAdr(pc),a2
		cmp.l	#$17508,$1632+2(a2)
		bne	.no
		pea	_load(pc)
		move.w	#$4eb9,$1632(a2)
		move.l	(a7)+,$1632+2(a2)
.no
		lea	touche(pc),a0
		move.l	a2,a1
		lea	$2080(a1),a1
;		lea	fastmem+$2080,a1
		cmp.w	#$1039,(a1)
		bne	.no1
		move.w	#$4eb9,(a1)+
		move.l	a0,(a1)
.no1		movem.l	(a7)+,a0-a2
		rts

loader3		MOVEM.l	D0-D2/A0/A1,-(SP)
		bsr	preptouche
		MOVE.w	$16(A4),$1C(A4)
		MOVE.w	$16+2(A4),$1C+2(A4)

		MOVE.W	$20(A4),$24(A4)
		MOVE.W	$1A(A4),D6
		SUBQ.W	#1,D6
		MOVE.l	$1C(A4),A1

.next		MOVEQ	#0,D0
		MOVE.W	$22(A4),D0
		MOVE.L	#$1800,D1
		MOVEQ	#0,D2
		MOVE.W	$24(A4),D2
		MULU	#$1800,D2
		MOVE.L	$1C(A4),A0
		SUBQ.L	#6,A0

		sub.l	#$200,d2
		bsr _ReadDiskPart

		ADDQ.W	#1,$24(A4)
		ADD.L	#$1800-8,$1C(A4)
		SUBQ.W	#1,D6
		BCC	.next
	
		MOVEQ	#0,D0
		MOVE.W	$22(A4),D0
		MOVEQ	#0,D1
		MOVE.W	$26(A4),D1
		MOVE.L	D1,D2
		LSR.L	#6,D2
		AND.L	#$3F,D1
		ADD.L	D1,D1
		MULU	D2,D1

		MOVE.L	D1,-(SP)
		MOVEQ	#0,D2
		MOVE.W	$24(A4),D2
		MULU	#$1800,D2
		MOVE.L	$1C(A4),A0
		SUBQ.L	#6,A0

		sub.l	#$200,d2
		bsr	_ReadDiskPart

		MOVE.L	(SP)+,D1
		AND.L	#$FFFF,D1
		ADD.L	D1,$1C(A4)
		MOVE.W	#1,$24(A4)
		CLR.W	$B6

		MOVEM.l	(SP)+,D0-D2/A0/A1
		RTS


;--------------------------------
_resload	dc.l	0			;address of resident loader 
		even
;--------------------------------
_ReadDiskPart	add.l	#1,d0
		exg.l	d0,d2
		bsr	_LoadDisk
		rts
;--------------------------------
; IN:	d0=offset d1=size d2=disk a0=dest
; OUT:	d0=success

_LoadDisk	movem.l	d0-d1/a0-a2,-(a7)
		move.l	_resload(pc),a2
		jsr	resload_DiskLoad(a2)
		movem.l	(a7)+,d0-d1/a0-a2
		rts
;--------------------------------
_ReadFile	movem.l	d1/a0-a2,-(a7)
		move.l	_resload(pc),a2
		jsr	resload_LoadFile(a2)
		movem.l	(a7)+,d1/a0-a2
		rts
;--------------------------------
_GetFileSize	movem.l	d1-a6,-(a7)
;		lea	save_game_name(pc),a0
		move.l	(_resload,pc),a2
		jsr	(resload_GetFileSize,a2)
		movem.l	(a7)+,d1-a6
		rts
;--------------------------------
BeamDelay
.enc2	move.w	d0,-(a7)
	move.b	$dff006,d0	; VPOS
.enc
	cmp.b	$dff006,d0
	beq.s	.enc
	move.w	(a7)+,d0
	dbf	d0,.enc2
	rts
;--------------------------------
;*****************************************************
;*********** Blitter delay sub-routine ***************
;*****************************************************

_PatchBlt
	;rts
	movem.l	a0-a1,-(a7)
	lea	$32382,a0
	lea	_Blit_DC1_A6(pc),a1
	bsr	.BltPtchJSR

	lea	$32b76,a0
	lea	_Blit_697_A6(pc),a1
	bsr	.BltPtchJSR

	lea	$323e2,a0
	lea	_Blit_A0_A6(pc),a1
	bsr	.BltPtchJMP

	lea	$325c0,a0
	lea	_Blit_D0_A5(pc),a1
	bsr	.BltPtchJSR

	lea	$32e90,a0
	lea	_Blit_D0_A6(pc),a1
	bsr	.BltPtch_8C
	lea	$32ebe,a0
	bsr	.BltPtch_8C


	lea	$32c60,a0
	lea	_Blit_D3_A6(pc),a1
	bsr	.BltPtch_9C
	lea	$32c7c,a0
	bsr	.BltPtch_9C
	lea	$32c90,a0
	bsr	.BltPtch_9C
	lea	$32ca4,a0
	bsr	.BltPtch_9C
	lea	$32cb8,a0
	bsr	.BltPtch_9C

	movem.l	(a7)+,a0-a1
	rts
.BltPtchJSR
	move.w	#$4eb9,(a0)+
	move.l	a1,(a0)
	rts
.BltPtch_8C
	pea	(a1)
	move.l	#$4eb80000+$8c,(a0)
	move.w	#$4ef9,$8c
	move.l	(a7)+,$8c+2
	rts
.BltPtch_9C
	pea	(a1)
	move.l	#$4eb80000+$9c,(a0)
	move.w	#$4ef9,$9c
	move.l	(a7)+,$9c+2
	rts

.BltPtchJMP
	move.w	#$4eF9,(a0)+
	move.l	a1,(a0)
	rts

_Blit_D0_A5
	move.w	d1,(a3)
	move.w	d1,(a4)
	move.w	d0,(a5)
	bra	_WaitBlit

_Blit_697_A6
	move.w	#$697,$58(a6)
	bra	_WaitBlit
_Blit_DC1_A6
	move.w	#$dc1,$58(a6)
	bra	_WaitBlit

_Blit_A0_A6
	move.w	(a0)+,$58(a6)
	bsr	_WaitBlit
	jmp	$32cdc

_Blit_D0_A6
	move.w	d0,$58(a6)
	bra	_WaitBlit
_Blit_D3_A6
	move.w	d3,$58(a6)
	bra	_WaitBlit

_WaitBlit
	BLITWAIT
	RTS	

;--------------------------------
;======================================================================
_FlushCache	movem.l	d0-d1/a0-a2,-(a7)
		move.l	_resload(pc),a2
		jsr	resload_FlushCache(a2)
		movem.l	(sp)+,d0-d1/a0-a2
		rts
        
;======================================================================

_Exit		pea	TDREASON_OK.w
		bra.b	_end
_NoSupported	pea	TDREASON_WRONGVER
		bra	_end
_debug		pea	TDREASON_DEBUG.w
_end		move.l	_resload(pc),-(a7)
		addq.l	#resload_Abort,(a7)
		rts

_FastBaseAdr	dc.l	0
_Numdisk	dc.l	0
_StartTrack	dc.l	1
_SaveAdr	dc.l	1
		;blk.b	100

;====================================================================== 
	end

;======================================================================
_FlushCache	movem.l	d0-d1/a0-a2,-(a7)
		move.l	_resload(pc),a2
		jsr	resload_FlushCache(a2)
		movem.l	(sp)+,d0-d1/a0-a2
		rts
        
;======================================================================
_CRC16		movem.l	d1/a0-a2,-(a7)
		move.l	_resload(pc),a2
		jsr	resload_CRC16(a2)
		movem.l	(sp)+,d1/a0-a2
		rts
;======================================================================
;======================================================================

_exit		pea	TDREASON_OK
		bra	_end
_debug		pea	TDREASON_DEBUG
		bra	_end
_wrongver	pea	TDREASON_WRONGVER
		bra	_end
_mustregister	pea	TDREASON_MUSTREG
_end		move.l	(_resload),-(a7)
		add.l	#resload_Abort,(a7)
		rts

;======================================================================
