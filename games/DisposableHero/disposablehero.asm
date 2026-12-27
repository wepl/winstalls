;*---------------------------------------------------------------------------
; :Program.	Disposable Hero.asm
; :Contents.	Slave for "Disposable Hero" from Euphoria/Gremlin Graphics
; :Author.	CFou!, Wepl
; :History.	03.04.06
;		22.12.26 repo import, uses 512 KiB Chip + 512 KiB Exp
; :Requires.	WHDLoad 18+
; :Copyright.	Public Domain
; :Language.	68000 Assembler
; :Translator.	BASM 2.16, vasm
; :To Do.
;---------------------------------------------------------------------------*

	IFD BARFLY
	OUTPUT	"wart:di/disposablehero/DisposableHero.Slave"
	BOPT	O+		;enable optimizing
	BOPT	OG+		;enable optimizing
	BOPT	ODd-		;disable mul optimizing
	BOPT	ODe-		;disable mul optimizing
	BOPT	w4-		;disable 64k warnings
	BOPT	wo-		;disable optimizer warnings
	SUPER
	ENDC

	INCLUDE	whdload.i
	INCLUDE	whdmacros.i

_base		SLAVE_HEADER		;ws_Security + ws_ID
		dc.w	18		;ws_Version
		dc.w	WHDLF_NoError|WHDLF_EmulTrap|WHDLF_ClearMem|WHDLF_NoKbd	;ws_flags
		dc.l	$80000		;ws_BaseMemSize
		dc.l	0		;ws_ExecInstall
		dc.w	_start-_base	;ws_GameLoader
		dc.w	_data-_base	;ws_CurrentDir
		dc.w	0		;ws_DontCache
_keydebug	dc.b	$5f		;ws_keydebug
_keyexit	dc.b	$59		;ws_keyexit = F10
_expmem		dc.l	$80000		;ws_ExpMem
		dc.w	_name-_base	;ws_name
		dc.w	_copy-_base	;ws_copy
		dc.w	_info-_base	;ws_info
                dc.w	0		;ws_kickname
                dc.l	0		;ws_kicksize
                dc.w	0		;ws_kickcrc
                dc.w	_config-_base	;ws_config

;===========================================================================

_data		dc.b	'data',0
_name		dc.b	"Disposable Hero",0
_copy		dc.b	"1994 Euphoria",0
_info		dc.b	"Install done by CFou!, Wepl",10
		dc.b	"Version 1.8 "
	INCBIN	".date"
		dc.b	0
_config		dc.b	"C1:X:Skip Intro:2;"
		dc.b	"C4:L:Game Mode:Normal,Hard,Arcade,Easy;"
		dc.b	"C1:X:Enable Cheat Menu:0;"
		dc.b	"C2:L:Lives:3,5,7,9,Unlimited;"
		dc.b	"C3:L:Start Level:1,2,3,4,5;"
		dc.b	"C1:X:Collision Off:1;"
		dc.b	"C1:X:Shop Unlimited Power:3;"
		dc.b	"C1:X:Shop All Parts:4",0
save_game_name	dc.b	'DisposableHero.save',0
	EVEN

;======================================================================
_start	;	A0 = resident loader
;======================================================================

StackSSP=$45800-$100

		lea	_resload(pc),a1
		move.l	a0,(a1)		;save for later use
		move.l	a0,a2
		lea	(_customtags,pc),a0
		jsr	(resload_Control,a2)

		move.l	(_expmem,pc),a7
		add.l	#StackSSP,a7
		move.w	#$2700,sr

		btst	#2,(_custom1+3,pc)
		bne	_skipintro

		lea	$30000,a0
		moveq	#0,d0
		move.l	#$1600,d1
		moveq	#0,d2
		bsr	_ReadDiskPart

		lea	(_pl_boot,pc),a0
		lea	$30000,a1
		move.l	(_resload,pc),a2
		jsr	(resload_Patch,a2)
		move.l	(_expmem,pc),d6		; will be stored in $b8
		jmp	$300b8

; the boot code copies $3012a to $c0 and $30134 to $100 and decrunches itself
; there, the patches are copied too

_pl_boot	PL_START
		PL_NOP	$d8,4			; movec d0,cacr
		PL_S	$ec,$108-$ec		; skip access of wrong CIA registers
		PL_P	$c74,_bootdecr		; executed at $c40
		PL_END

_bootdecr	pea	(a1)			; original, start of decrunched code
		pea	(_bootpatch,pc)		; continue there after decrunching
		move.l	a1,a3			; original
		moveq	#3,d6			; original
		jmp	$c46

_bootpatch	movem.l	d0-d1/a0-a2,-(sp)
		lea	(_pl_intro,pc),a0
		sub.l	a1,a1
		move.l	(_resload,pc),a2
		jsr	(resload_Patch,a2)
		movem.l	(sp)+,d0-d1/a0-a2
		rts

BLKB_EXP	=	0			; destination is relative to ExpMem
BLKB_COPY	=	1			; copy only, not decrunch
BLKF_EXP	=	1<<BLKB_EXP
BLKF_COPY	=	1<<BLKB_COPY

; entry of the table of blocks to load
; \1 = block number, \2 = destination, \3 = flags

BLOCK	MACRO
	dc.w	\1*4,\3			; table offset, flags
	dc.l	\2
	ENDM

; load the main program directly without the text page and the intro, does the
; same as the loader at the end of the intro
; the main program is stored on track 22-62 as 8 blocks with a table of offsets

_skipintro	lea	(_custom),a6
		move.l	(_expmem,pc),d7
		move.l	d7,$b8
		move.w	#1,$be			; game mode normal

		lea	$24000,a5		; A5 = packed data
		move.l	a5,a0
		moveq	#22,d0
		moveq	#41,d1
		bsr	_loadtracks

	;block 6 contains the original decruncher at its start
		movem.l	(6*4,a5),d0-d1
		lea	(a5,d0.l),a0
		sub.l	d1,d0
		neg.l	d0			; packed length
		move.l	d7,a1
		add.l	#$360da,a1
		movem.l	d7/a5,-(a7)
		bsr	_ppdecrunch
		movem.l	(a7)+,d7/a5
		bsr	_FlushCache

		lea	(.blocks,pc),a4
.block		movem.w	(a4)+,d0/d2		; table offset, flags
		move.l	(a4)+,a1
		btst	#BLKB_EXP,d2
		beq	.chip
		add.l	d7,a1
.chip		movem.l	(a5,d0.w),d0-d1
		lea	(a5,d0.l),a0
		lea	(a5,d1.l),a2
		btst	#BLKB_COPY,d2
		bne	.copy
		movem.l	d7/a4-a6,-(a7)
		move.l	d7,a3
		add.l	#$360da,a3
		jsr	(a3)
		movem.l	(a7)+,d7/a4-a6
		bra	.next
.copy		move.l	(a0)+,(a1)+
		cmp.l	a0,a2
		bhi	.copy
.next		tst.w	(a4)
		bpl	.block

	;the alarm of CIA-B calls the music player once per frame, each call sets
	;the counter again
		lea	(_introint6,pc),a0
		move.l	a0,$78
		lea	(_ciab),a0
		move.b	#$7f,(ciaicr,a0)
		sf	(ciacra,a0)
		move.b	#CIACRBF_ALARM,(ciacrb,a0)
		sf	(ciatodhi,a0)
		move.b	#$138>>8,(ciatodmid,a0)
		move.b	#$138&$ff,(ciatodlow,a0)
		sf	(ciacrb,a0)
		sf	(ciatodhi,a0)
		sf	(ciatodmid,a0)
		sf	(ciatodlow,a0)
		move.b	#$80,(ciatalo,a0)
		move.b	#$01,(ciatahi,a0)
		tst.b	(ciaicr,a0)
		move.b	#CIAICRF_SETCLR|CIAICRF_ALRM|CIAICRF_TA,(ciaicr,a0)
		bsr	_settod
		move.w	#INTF_SETCLR|INTF_INTEN|INTF_EXTER,(intena,a6)

		move.l	d7,a7
		add.l	#$45800,a7
		bra	_main

	;block 7 contains the graphics of the shop, which decrunches them itself
.blocks		BLOCK	0,$c0,0
		BLOCK	1,$9300,0
		BLOCK	2,$c01c,BLKF_COPY
		BLOCK	3,$200,BLKF_EXP
		BLOCK	4,$b200,BLKF_EXP
		BLOCK	5,$d758,BLKF_EXP|BLKF_COPY
		BLOCK	7,$38b80,BLKF_EXP|BLKF_COPY
		dc.w	-1

; only active until the main program sets its own handler

_introint6	movem.l	d0-d1/a0,-(a7)
		bsr	_settod
		movem.l	(a7)+,d0-d1/a0
		tst.b	(ciaicr+_ciab)
		move.w	#INTF_EXTER,(_custom+intreq)
		tst.w	(_custom+intreqr)
		rte

; set counter of CIA-B according to the current raster line

_settod		lea	(_ciab),a0
		move.l	(_custom+vposr),d0
		and.l	#$1ff00,d0
		sub.l	#$6000,d0
		move.l	d0,d1
		swap	d1
		rol.l	#8,d0
		move.b	d0,(ciatodhi,a0)
		move.b	d1,(ciatodmid,a0)
		swap	d0
		move.b	d0,(ciatodlow,a0)
		rts

; decrunch PP20
; IN:	a0 = packed data
;	a1 = destination
;	d0 = packed length

_ppdecrunch	move.l	a1,a2
		lea	(4,a0),a5			;efficiency table
		add.l	d0,a0
		move.l	-(a0),d5
		moveq	#0,d1
		move.b	d5,d1				;bits to skip
		lsr.l	#8,d5
		add.l	d5,a1				;end of unpacked data
		move.l	-(a0),d5
		lsr.l	d1,d5
		move.b	#32,d7
		sub.b	d1,d7

.loop		bsr	.getbit
		tst.b	d1
		bne	.match
	;literal bytes
		moveq	#0,d2
.litlen		moveq	#2,d0
		bsr	.getbits
		add.w	d1,d2
		cmp.w	#3,d1
		beq	.litlen
.lit		moveq	#8,d0
		bsr	.getbits
		move.b	d1,-(a1)
		dbf	d2,.lit
		cmp.l	a1,a2
		bcs	.match
		rts

	;copy from already decrunched data
.match		moveq	#2,d0
		bsr	.getbits
		moveq	#0,d0
		move.b	(a5,d1.w),d0
		move.l	d0,d4				;D4 = offset bits
		move.w	d1,d2
		addq.w	#1,d2				;D2 = length
		cmp.w	#4,d2
		bne	.short
		bsr	.getbit
		move.l	d4,d0
		tst.b	d1
		bne	.long
		moveq	#7,d0
.long		bsr	.getbits
		move.w	d1,d3				;D3 = offset
.len		moveq	#3,d0
		bsr	.getbits
		add.w	d1,d2
		cmp.w	#7,d1
		beq	.len
		bra	.copy
.short		bsr	.getbits
		move.w	d1,d3
.copy		move.b	(a1,d3.w),d0
		move.b	d0,-(a1)
		dbf	d2,.copy
		cmp.l	a1,a2
		bcs	.loop
		rts

.getbit		moveq	#1,d0
; IN:	d0 = number of bits
; OUT:	d1 = bits
.getbits	moveq	#0,d1
		subq.w	#1,d0
.bit		lsr.l	#1,d5
		roxl.l	#1,d1
		subq.b	#1,d7
		bne	.next
		move.b	#32,d7
		move.l	-(a0),d5
.next		dbf	d0,.bit
		rts

; warning modify checksum
; param main loader file: $177c & A2=$7006, D6=$14

_pl_intro	PL_START
		PL_P	$db6,_loadintro
		PL_PS	$ed6,_blitinit		; missing blitter waits in text output
		PL_PS	$fa8,_blitchar
		PL_P	$1366,_interuptFix
		PL_L	$14d2,$4cdf7fff		; restore all registers
		PL_ORW	$1576,$200		; bplcon0 color burst in copperlist
		PL_W	$1588,$1a0		; rippe $1fc dans copperlist
		PL_END

_pl_intro2	PL_START
		PL_PS	$294,_introkbd
		PL_PS	$a9a,_introvbi		; VBI: set both blitter masks for scrolling
		PL_NOP	$b92,6			; VBI: destroys blitter mask of text output
		PL_P	$c42,_ackint3		; fix interrupt acknowledge on fast machines
		PL_P	$440,_loaderdecr
		PL_ORW	$13c2,$200		; bplcon0 color burst in copperlists
		PL_ORW	$1442,$200
		PL_ORW	$1472,$200
		PL_W	$14be,$9200		; no interlace, Euphoria logo stays black otherwise
		PL_ORW	$14f2,$200
		PL_ORW	$157a,$200
		PL_ORW	$1582,$200
		PL_ORW	$1592,$200
		PL_ORW	$15ba,$200
		PL_ORW	$1a20,$200
		PL_ORW	$1efa,$200
		PL_END

; second part of the intro has disabled all interrupts of CIA-A

_introkbd	move.w	#$7fff,($9c,a6)		; original
		bra	_SetupKeyboard

; the interrupt may occur while a blit of the main code is running

_introvbi	bsr	_WaitBlit
		moveq	#-1,d0
		move.l	d0,($44,a6)		; bltafwm + bltalwm
		rts

; switch keyboard handler off before the main program starts, it has its own

_kbdoff		move.w	#INTF_PORTS,(_custom+intena)
		move.b	#$7f,(ciaicr+_ciaa)
		tst.b	(ciaicr+_ciaa)
		sf	(ciacra+_ciaa)
		move.w	#INTF_PORTS,(_custom+intreq)
		tst.w	(_custom+intreqr)
		rts

_blitinit	bsr	_WaitBlit
		moveq	#0,d0			; original
		move.w	d0,($4c,a6)		; original
		rts

_blitchar	bsr	_WaitBlit
		lea	($10bc,a5),a1		; original
		add.w	d2,d2			; original
		rts

_interuptFix
		lea	$57a8,a5
		lea	$dff000,a6
		movem.l	d0-a6,-(a7)
		tst.w	-$424e(a5)
		beq	_1444
		jmp 	$1372
_1444
		jmp	$1444


; replaces the loader of the original which loads the second part of the intro

_loadintro	bsr	_SetupKeyboard		; the intro doesn't support the keyboard
		movem.l	d0-d7/a0-a6,-(sp)
		move.l	#$4000*2,d0
		bsr	BeamDelay
.wait		btst	#7,$bfe001		; press fire to skip text
		bne	.wait
		lea	$7000,a0
		moveq	#1,d0
		moveq	#21,d1
		bsr	_loadtracks
		lea	(_pl_introload,pc),a0
		lea	$7000,a1
		move.l	(_resload,pc),a2
		jsr	(resload_Patch,a2)
		movem.l	(sp)+,d0-d7/a0-a6
		clr.w	(-$401c,a5)		; loading finished
		lea	$7006,a2		; original
		move.w	#$700f,($96,a6)		; debug sound
		jmp	$e0a

; load tracks, the last 8 bytes of a track will be overwritten by the next one
; IN:	d0 = first track
;	d1 = number of tracks
;	a0 = destination
; OUT:	d0-d2/d5-d6/a0 destroyed

_loadtracks	move.l	d1,d6
		subq.w	#1,d6
		mulu	#$1800,d0
		sub.l	#$200,d0		; first track is shorter
		move.l	d0,d5
.next		moveq	#0,d0
		move.l	#$1800,d1
		move.l	d5,d2
		bsr	_ReadDiskPart
		add.l	#$1800-8,a0
		add.l	#$1800,d5
		dbf	d6,.next
		rts

; the second part of the intro copies itself to ExpMem and decrunches to $c0

_pl_introload	PL_START
		PL_P	$36,_introdecr
		PL_ORW	$ea,$200		; bplcon0 color burst in copperlist
		PL_END

_introdecr	pea	(a1)			; original, start of decrunched code
		pea	(_intropatch,pc)	; continue there after decrunching
		move.l	a1,a3			; original
		moveq	#3,d6			; original
		jmp	$703c

; the cache flush done by resload_Patch is required for the code in ExpMem

_intropatch	bsr	_WaitBlit		; last blit of the text output, the intro does not wait
		movem.l	d0-d1/a0-a2,-(sp)
		lea	(_pl_intro2,pc),a0
		sub.l	a1,a1
		move.l	(_resload,pc),a2
		jsr	(resload_Patch,a2)
		movem.l	(sp)+,d0-d1/a0-a2
		rts

; the loader of the main program will be decrunched to $7fc00

_loaderdecr	move.w	$29b8,d7		; original
		pea	(a1)			; original, start of decrunched code
		pea	(_loaderpatch,pc)	; continue there after decrunching
		jmp	$446

_loaderpatch	movem.l	d0-d1/a0-a2,-(sp)
		lea	(_pl_loader,pc),a0
		lea	$7fc00,a1
		move.l	(_resload,pc),a2
		jsr	(resload_Patch,a2)
		movem.l	(sp)+,d0-d1/a0-a2
		rts

_pl_loader	PL_START
		PL_L	$16,$45800		; stack to ExpMem, gets relocated
		PL_P	$5c,_loadmain
		PL_P	$118,_main
		PL_END

_loadmain	movem.l	d0-d7/a0-a6,-(sp)
		lea	$24000,a0
		moveq	#22,d0
		moveq	#41,d1
		bsr	_loadtracks
		movem.l	(sp)+,d0-d7/a0-a6
		moveq	#0,d1			; original
		move.w	#1,$be			; game mode normal
		jmp	$7fcba

; patch and start the main program

_main		move.w	#$2500,sr		; original
		bsr	_kbdoff
		movem.l	d0-d1/a0-a2,-(sp)
		lea	(.pl_main,pc),a0
		move.l	(_expmem,pc),a1
		add.l	#$208,a1
		move.l	(_resload,pc),a2
		jsr	(resload_Patch,a2)
		lea	(_pl_chip,pc),a0
		sub.l	a1,a1
		jsr	(resload_Patch,a2)
		movem.l	(sp)+,d0-d1/a0-a2
		move.l	(_expmem,pc),-(sp)
		add.l	#$208,(sp)
		rts

.pl_main	PL_START
		PL_PS	$71c,_loader		; disk loader has been decrunched
		PL_P	$834,_relocate		; add missing cache flush
		PL_PSS	$1140,_levelstart,2	; add missing cache flush
		PL_ORW	$1216,$200		; bplcon0 color burst
		PL_PS	$121a,_levelinit	; patch data loaded for the level
		PL_NOP	$1396,6			; rippe protection
		PL_PS	$1400,_music
		PL_PSS	$140a,_musicmenu,2	; add missing cache flush
		PL_PS	$147e,_menu
		PL_PS	$14e6,.lives		; set lives for all start levels
		PL_PS	$15fe,_shop
		PL_PS	$1664,_message
		PL_PS	$1744,_title
		PL_PSS	$1970,_musicoutro,2	; add missing cache flush
		PL_PS	$1982,_outro
		PL_PS	$1f20,_kbddelay
		PL_P	$1f32,_ackint2		; fix interrupt acknowledge on fast machines
		PL_P	$27a4,_ackint3
		PL_P	$27b6,_ackint3
		PL_PS	$27be,_ackint3rts
		PL_PS	$27d6,_ackint3rts
		PL_PS	$27f2,_ackint3rts
		PL_P	$2924,_weaponbuf	; larger buffers for the ship parts
		PL_P	$2e46,_weaponbuf+WEAPON1
		PL_PSS	$3e02,_weapons,16
		PL_PSS	$3e32,_weapons1,10
		PL_W	$3e4e,WEAPON1+WEAPON2-2
		PL_P	$3e5a,_weapons3
		PL_PSS	$34c4,_maprow,2	; access beyond end of table
		PL_PS	$3956,_ackint6rts
		PL_PS	$399a,_ackint6rts
		PL_P	$3691a,_ackint6
		PL_P	$3697a,_ackint6
		PL_PS	$188c,.waitlevel	; loading from disk took longer
		PL_PS	$192a,.waitlevel	; the same before the outro
		PL_END

; the original sets the selected lives only if the game starts in level 1
.lives		move.w	$1d94,d0		; 3,5,7,9,unlimited
		addq.w	#1,d0
		add.w	d0,d0			; spare lives
		cmp.w	#10,d0
		bne	.setlives
		moveq	#-1,d0			; unlimited
.setlives	move.w	d0,$1f32
		move.w	$1d96,d0		; original
		move.w	d0,d1			; original
		btst	#4,(_custom1+3,pc)
		beq	.partsend
	;make all parts available in the shop, usually they must be collected
		movem.l	d2/a0-a1,-(sp)
		move.l	(_expmem,pc),a1
		lea	($180,a1),a0		; parts to collect
		lea	($c8,a1),a1		; available parts, there are already two
		moveq	#22-1,d1
.part		move.l	(a0),d2
		st	(a0)			; collected
		addq.l	#4,a0
		clr.w	d2			; no development time
		move.l	d2,(a1)+
		dbf	d1,.part
		movem.l	(sp)+,d2/a0-a1
		moveq	#0,d1			; no additional parts because of start level
.partsend	rts

; the next level or the outro has been loaded, keep the animation visible

.waitlevel	movem.l	d0-d1/a0-a1,-(sp)
		move.l	#30*10,d0		; 30 seconds or button
		move.l	(_resload,pc),a0
		jsr	(resload_Delay,a0)
		movem.l	(sp)+,d0-d1/a0-a1
		move.w	#$80,$b6		; original
		rts

; the disk loader has been decrunched to $1cf80, called again if loading failed

_loader		movem.l	(4,sp),d0/a0/a3		; original
		movem.l	d0-d1/a0-a2,-(sp)
		lea	(_pl_loader3,pc),a0
		lea	$1cf80,a1
		move.l	(_resload,pc),a2
		jsr	(resload_Patch,a2)
		movem.l	(sp)+,d0-d1/a0-a2
		move.l	(sp),a4			; address behind LEA.L is still there
		move.l	(a4),a4			; original
		addq.l	#4,(sp)
		rts

; replaces the setup of the disk interrupts and the VBI which controls the drive

_pl_loader3	PL_START
		PL_PSS	$86,loader3,14
		PL_END

touche		move.b	$bfec01,d0
		movem.l	d0,-(sp)
		not.b	d0
		ror.b	#1,d0

		cmp.b	_keyexit(pc),D0
		beq	_Exit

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

		movem.l	(sp)+,d0
		rts

_load		lea	$17508,a1
		Movem.l d0-a6,-(a7)
		move.l	(_expmem,pc),a3

	;load highscores, if there is no file the original table of the game is used
		lea	(save_game_name,pc),a0
		move.l	(_resload,pc),a2
		jsr	(resload_GetFileSize,a2)
		tst.l	d0
		beq	.nohighs
		move.l	#$80,d0
		moveq	#0,d1
		lea	(save_game_name,pc),a0
		move.l	a3,a1
		add.l	#$b230,a1
		jsr	(resload_LoadFileOffset,a2)
.nohighs

		move.l	(_expmem,pc),a3
		cmp.l	#$23f800b0,$2066(a3)	; patch cache bug on 060 (keyboard crash)
		bne	.no
		pea	_debug060key(pc)
		move.w	#$4ef9,$2066(a3)
		move.l	(a7)+,$2066+2(a3)

.no		cmp.l	#$1773a,$6c5c4+2
		bne	.no2
		pea	_save(pc)
		move.w	#$4eb9,$6c5c4
		move.l	(a7)+,$6c5c4+2
.no2		bsr	_FlushCache
		Movem.l (a7)+,d0-a6
		rts

; title screen has been decrunched to $1ae50
; IN:	d0 = argument for the title screen

_title		movem.l	d0-d1/a0-a2,-(sp)
		lea	(_pl_title,pc),a0
		sub.l	a1,a1
		move.l	(_resload,pc),a2
		jsr	(resload_Patch,a2)
		movem.l	(sp)+,d0-d1/a0-a2
		jmp	$1ae50

_pl_title	PL_START
		PL_PS	$1af60,_blitfirst	; missing blitter waits
		PL_PS	$1af86,_Blit_17C6_A6
		PL_PS	$1af9c,_Blit_17C6_A6
		PL_PS	$1afb2,_Blit_17C6_A6
		PL_P	$1b1ce,_ackint3		; fix interrupt acknowledge on fast machines
		PL_P	$1b3a6,_ackint3
		PL_ORW	$1b446,$200		; bplcon0 color burst in copperlist
		PL_END

; equipment shop between the levels has been decrunched to $70000

_shop		movem.l	d0-d1/a0-a2,-(sp)
		lea	(_pl_shop,pc),a0
		sub.l	a1,a1
		move.l	(_resload,pc),a2
		jsr	(resload_Patch,a2)
		movem.l	(sp)+,d0-d1/a0-a2
		jmp	$70000

_pl_shop	PL_START
	PL_IFC1X	3
		PL_NOP	$708a6,4		; power required by the new part
		PL_NOP	$70a44,4		; power required by the installed parts
	PL_ENDIF
		PL_PS	$703dc,_blitfirst	; missing blitter waits
		PL_PS	$706b6,_blitshop1
		PL_PS	$706d4,_blitshop1
		PL_PS	$706f2,_blitshop2
		PL_PS	$70758,_blitshop3
		PL_PS	$70dd4,_blitshop4
		PL_PSS	$70e4a,_blitshop5,2
		PL_P	$707a4,_ackint3		; fix interrupt acknowledge on fast machines
		PL_ORW	$7154a,$200		; bplcon0 color burst in copperlist
		PL_END

; text screen at the end of the game in easy mode has been decrunched to $70000

_message	movem.l	d0-d1/a0-a2,-(sp)
		lea	(_pl_message,pc),a0
		sub.l	a1,a1
		move.l	(_resload,pc),a2
		jsr	(resload_Patch,a2)
		movem.l	(sp)+,d0-d1/a0-a2
		jmp	$70000

_pl_message	PL_START
		PL_P	$7017a,_ackint3		; fix interrupt acknowledge on fast machines
		PL_ORW	$7020a,$200		; bplcon0 color burst in copperlist
		PL_END

_blitshop1	move.w	#$2582,($58,a6)		; original
		bra	_WaitBlit

_blitshop2	move.w	#$2802,($58,a6)		; original
		bra	_WaitBlit

; the text is drawn by the cpu into the blitted box

_blitshop3	move.w	d0,($58,a6)		; original
		move.l	a2,a0			; original
		bra	_WaitBlit

_blitshop4	bsr	_WaitBlit
		move.l	d1,($4c,a6)		; original
		addq.l	#2,d1			; original
		rts

_blitshop5	bsr	_WaitBlit
		move.l	(a0),($48,a6)		; original
		move.l	(a0),($54,a6)		; original
		rts

; part of the main program which is always located in ChipMem

_pl_chip	PL_START
		PL_ORW	$de,$200		; bplcon0 color burst in copperlists
		PL_PS	$180e,_blitobj		; missing blitter waits
		PL_PS	$1846,_blitobj2
		PL_PS	$1862,_blitobj2
		PL_PS	$a3b6,_blitfirst
		PL_PSS	$a3d6,_blitclear,2
		PL_PSS	$a408,_blitcopy,2
		PL_PSS	$a4de,_blitscreen,2
		PL_ORW	$afc2,$200
		PL_END

_blitobj	bsr	_WaitBlit
		move.w	d0,($46,a6)		; original
		add.w	(a0),d3			; original
		rts

_blitobj2	bsr	_WaitBlit
		moveq	#-1,d1			; original
		move.w	d1,($46,a6)		; original
		rts

_blitobj3	bsr	_WaitBlit
		move.w	#$ffff,($46,a6)		; original
		rts

_blitobj4	bsr	_WaitBlit
		add.w	#10,d5			; original
		add.w	#48,d6			; original
		rts

_blitscreen	bsr	_WaitBlit
		move.l	(-$608b,a5),d0		; original
		move.l	d0,($50,a6)		; original
		rts

_blitfirst	bsr	_WaitBlit
		moveq	#-1,d0			; original
		move.l	d0,($44,a6)		; original
		rts

_blitclear	move.w	d1,(a4)			; original
		move.w	d0,(a5)			; original
		bsr	_WaitBlit
		movem.w	(a1)+,d0-d2		; original
		rts

_blitcopy	move.w	d1,(a4)			; original
		move.w	d0,(a5)			; original
		bsr	_WaitBlit
		movem.w	(a0)+,d0-d2		; original
		rts

; outro has been decrunched to $32000 and its music player to $7000
; the patches are applied before the relocator of the outro runs

_outro		movem.l	d0-d1/a0-a2,-(sp)
		lea	(_pl_outro,pc),a0
		sub.l	a1,a1
		move.l	(_resload,pc),a2
		jsr	(resload_Patch,a2)
		movem.l	(sp)+,d0-d1/a0-a2
		jmp	$32000

_pl_outro	PL_START
		PL_P	$7156,_ackint6		; fix interrupt acknowledge on fast machines
		PL_P	$71b6,_ackint6
		PL_PS	$32180,_outro2
		PL_P	$329b2,_ackint3
		PL_PS	$329d2,_ackint3rts
		PL_ORW	$32ab8,$200		; bplcon0 color burst in created copperlist
		PL_ORW	$32aea,$200
		PL_ORW	$3408e,$200		; bplcon0 color burst in copperlists
		PL_ORW	$341d2,$200
		PL_ORW	$342be,$200
		PL_END

; called after the outro has created its code at $34d1e

_outro2		cmp.l	#$33682508,$34d1e
		bne	.no6
		patch	$34d1e,.code
.no6		lea	$1f400,a1
		bsr	_PatchBlt
		bsr	_FlushCache
		rts
.code
	move.l	a0,-(a7)
	sub.l	(_expmem,pc),a0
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

; the music interrupt in ExpMem is shared by menu and outro, the address of
; the player called is changed there
; IN:	a0 = interrupt routine

_musicmenu	move.l	#$4e824,($2e,a0)	; original
		bra	_FlushCache

_musicoutro	move.l	#$7004,($2e,a0)		; original
		bra	_FlushCache

; music player for the menu has been decrunched to $4e820
; IN:	d0-d1 = arguments for the player

_music		movem.l	d0-d1/a0-a2,-(sp)
		lea	(_pl_music,pc),a0
		sub.l	a1,a1
		move.l	(_resload,pc),a2
		jsr	(resload_Patch,a2)
		movem.l	(sp)+,d0-d1/a0-a2
		jmp	$4e820

_pl_music	PL_START
		PL_P	$4e976,_ackint6		; fix interrupt acknowledge on fast machines
		PL_P	$4e9d6,_ackint6
		PL_END

; menu has been decrunched to $17508 and $62782
; IN:	d0-d5/a0-a3 = arguments for the menu

_menu		movem.l	d0-d1/a0-a2,-(sp)
		lea	$6802e,a0
		bsr	_colorburst
		lea	$6c8da,a0
		bsr	_colorburst
		lea	$6dd5a,a0
		bsr	_colorburst
		lea	(_pl_menu,pc),a0
		sub.l	a1,a1
		move.l	(_resload,pc),a2
		jsr	(resload_Patch,a2)
		bsr	_cheats
		movem.l	(sp)+,d0-d1/a0-a2
		jmp	$17508

; preset the variables of the original menu, only before the first menu to keep
; changes made there, the menu enables its cheat page itself if a cheat is set
; IN:	d2 = game mode
; OUT:	d2 = game mode

_cheats		lea	(_cheatsdone,pc),a0
		tst.b	(a0)
		bne	.end
		st	(a0)
		moveq	#%11000,d0		; shop cheats
		and.l	(_custom1,pc),d0
		beq	.noshop
		lea	(_cheatused,pc),a0
		st	(a0)
.noshop		moveq	#4,d1			; highest valid value
		move.l	(_custom2,pc),d0
		cmp.l	d1,d0
		bhi	.nolives
		move.w	d0,$1d94		; 3,5,7,9,unlimited
.nolives	move.l	(_custom3,pc),d0
		cmp.l	d1,d0
		bhi	.nolevel
		move.w	d0,$1d96		; level 1-5
.nolevel	btst	#1,(_custom1+3,pc)
		beq	.nocoll
		move.w	#1,$1d98		; collision off
.nocoll		move.l	(_custom4,pc),d0	; normal,hard,arcade,easy
		cmp.l	d1,d0
		bhs	.end
		addq.w	#1,d0
		and.w	#3,d0
		move.w	d0,$be			; 0=easy,1=normal,2=hard,3=arcade
		move.w	d0,d2
.end		rts

_customtags	dc.l	WHDLTAG_CUSTOM1_GET
_custom1	dc.l	0
		dc.l	WHDLTAG_CUSTOM2_GET
_custom2	dc.l	0
		dc.l	WHDLTAG_CUSTOM3_GET
_custom3	dc.l	0
		dc.l	WHDLTAG_CUSTOM4_GET
_custom4	dc.l	0
		dc.l	TAG_DONE

; the menu enables its cheat page, either because one of the cheats is set (also
; via Custom) or the cheat code has been entered
; the flag stays set until quit because the highscore table in memory may
; contain scores reached with cheats

_cheaton	move.w	#1,$17d10		; original
		move.l	a0,-(sp)
		lea	(_cheatused,pc),a0
		st	(a0)
		move.l	(sp)+,a0
		rts

_pl_menu	PL_START
	PL_IFC1X	0
		PL_NOP	$175c4,2		; always enable the cheat page
	PL_ENDIF
		PL_PSS	$175c6,_cheaton,2	; cheat set
		PL_PSS	$6c4e8,_cheaton,2	; cheat code entered
		PL_PSS	$17e6e,_credits,10	; credits lose characters if a line takes too long
		PL_P	$17e9e,_ackint3		; fix interrupt acknowledge on fast machines
		PL_PS	$6c4fa,_kbddelay
		PL_P	$6c50c,_ackint2
		PL_PS	$6c71a,_kbddelay
		PL_P	$6c72c,_ackint2
		PL_END

; print up to 8 instead of 4 characters of the scrolling credits per main loop,
; the vbi starts the next line every 24 frames even if the current isn't complete

_credits	moveq	#8-1,d7
.loop		jsr	$1b34c			; original, print one character
		dbf	d7,.loop
		rts

; called at level start before the display is enabled, some levels load
; additional code to ChipMem

_levelinit	move.w	#$7fff,($9c,a6)		; original
		movem.l	d0-d1/a0-a2,-(sp)
		move.l	(_resload,pc),a2
		cmp.l	#$3d7cffff,$8bc6
		bne	.noblit
		lea	(_pl_levelblit,pc),a0
		sub.l	a1,a1
		jsr	(resload_Patch,a2)
.noblit		cmp.l	#$4eb90007,$5980
		bne	.noshop
		lea	(_pl_levelshop,pc),a0
		sub.l	a1,a1
		jsr	(resload_Patch,a2)
.noshop		lea	$afa8,a0		; copperlist built from the level data,
		bsr	_colorburst		; may contain more than one bplcon0
		movem.l	(sp)+,d0-d1/a0-a2
		rts

_pl_levelblit	PL_START
		PL_PS	$8bc6,_blitobj3		; missing blitter waits
		PL_PSS	$8bf4,_blitobj4,2
		PL_END

_pl_levelshop	PL_START
		PL_PS	$5980,_shop		; shop called inside the level
		PL_END

; set the color burst bit in all bplcon0 of a copperlist
; IN:	a0 = copperlist
; OUT:	a0 = end of copperlist

_colorburst	cmp.w	#$100,(a0)
		bne	.next
		or.w	#$200,(2,a0)
.next		addq.l	#4,a0
		cmp.l	#$fffffffe,(a0)
		bne	_colorburst
		rts

; the destroyed ship falls down, get the map row 12 pixels below it
; the original reads behind the table if the ship is near the bottom
; IN:	d2 = y position 0..255
;	a4 = table of 64 pointers, one for each 4 pixels
; OUT:	a0 = map row

_maprow		and.w	#$fc,d2			; original
		add.w	#12,d2			; original
		cmp.w	#$fc,d2
		bls	.ok
		move.w	#$fc,d2			; last row
.ok		move.l	(a4,d2.w),a0		; original
		rts

; keyboard handshake, original uses an empty loop

_kbddelay	moveq	#3-1,d0			; at least 2 raster lines = 127 us
		bra	BeamDelay

; the read makes sure that the write has reached the chip before the rte

_ackint2	move.w	#$0008,($9c,a6)
		tst.w	($1e,a6)
		rte

_ackint3	move.w	#$0010,($9c,a6)
		tst.w	($1e,a6)
		rte

_ackint6	move.w	#$2000,($9c,a6)
		tst.w	($1e,a6)
		rte

; the same, but the original code continues before the rte

_ackint3rts	move.w	#$0010,($9c,a6)
		tst.w	($1e,a6)
		rts

_ackint6rts	move.w	#$2000,($9c,a6)
		tst.w	($1e,a6)
		rts

; the game builds the code for the installed ship parts in two gaps of the main
; program, with the shop cheats that can be more than the gaps can hold, therefore
; larger buffers are used, each large enough for all parts of a ship
; there are 3 sections, the first two continue with the next code
; IN:	a4 = buffer
;	d0 = offset of the end of the section

WEAPON1		= 1560
WEAPON2		= 1760
WEAPON3		= 560

_weapons	lea	(_weaponbuf,pc),a4
		clr.w	(-$606b,a5)		; start of section 1
		move.w	#WEAPON1,(-$6069,a5)	; start of section 2
		move.w	#WEAPON1+WEAPON2,(-$6067,a5)	; start of section 3
		rts

_weapons1	move.l	a0,-(sp)
		move.w	#$4ef9,(a4,d0.w)	; jmp
		move.l	(_expmem,pc),a0
		add.l	#$2e9c,a0		; code behind the first gap
		move.l	a0,(2,a4,d0.w)
		move.l	(sp)+,a0
		rts

_weapons3	tst.w	(-$6065,a5)
		bne	.rts
		move.l	#$4eed21e3,(a4,d0.w)	; original, jmp (x,a5)
		bra	_FlushCache
.rts		move.w	#$4e75,(a4,d0.w)	; original, rts
		bra	_FlushCache

; relocate main program and level code, both may be located in ExpMem
; IN:	a0 = relocation table, entries < 0 are inverted offsets in ExpMem

_relocate	move.l	$b8,d1
.next		move.l	(a0)+,d0
		beq	_FlushCache
		bpl	.abs
		not.l	d0
		add.l	d1,d0
.abs		move.l	d0,a1
		add.l	d1,(a1)
		bra	.next

; at level start the main program copies code into its own gaps and changes
; some operands

_levelstart	bsr	_FlushCache
		move.l	(sp),a0
		pea	($b88,a0)		; original, called routine
		lea	($29b2,a0),a0		; original, argument
		rts

; replaces self modifying code: jump to the routine in $b0 if there is one

_debug060key	move.l	$b0,-(a7)
		beq	.pas
		rts

.pas		move.l	a0,-(a7)
		move.l	(_expmem,pc),a0
		add.l	#$2076,a0
		move.l	a0,(4,a7)
		move.l	(a7)+,a0
		rts

_save		move.l	$1773a,a1	; save high score in mem
		Movem.l d0-a6,-(a7)
		move.b	(_cheatused,pc),d0
		bne	.nosave
		move.l	a0,a1
		lea	save_game_name(pc),a0
		move.l	#$80,d0
		move.l	(_resload,pc),a2
		jsr	(resload_SaveFile,a2)

.nosave		Movem.l (a7)+,d0-a6
		rts

preptouche	movem.l	a0-a2,-(a7)
		move.l	(_expmem,pc),a2
		cmp.l	#$17508,$1632+2(a2)
		bne	.no
		pea	_load(pc)
		move.w	#$4eb9,$1632(a2)
		move.l	(a7)+,$1632+2(a2)
.no
		lea	touche(pc),a0
		move.l	a2,a1
		lea	$2080(a1),a1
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
; IN:	d0=disk (0..1) d1=size d2=offset a0=dest
; OUT:	d0=offset d2=disk (1..2)

_ReadDiskPart	add.l	#1,d0
		exg.l	d0,d2
		movem.l	d0-d1/a0-a2,-(a7)
		move.l	_resload(pc),a2
		jsr	resload_DiskLoad(a2)
		movem.l	(a7)+,d0-d1/a0-a2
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

_Blit_17C6_A6
	move.w	#$17c6,($58,a6)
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

_WaitBlit
	BLITWAIT
	RTS

;======================================================================

_FlushCache	movem.l	d0-d1/a0-a2,-(a7)
		move.l	_resload(pc),a2
		jsr	resload_FlushCache(a2)
		movem.l	(sp)+,d0-d1/a0-a2
		rts

;======================================================================

	INCLUDE	whdload/keyboard.s

;======================================================================

_Exit		pea	TDREASON_OK.w
		move.l	(_resload,pc),-(a7)
		addq.l	#resload_Abort,(a7)
		rts

;======================================================================

_resload	dx.l	1			;address of resident loader
_weaponbuf	dx.b	WEAPON1+WEAPON2+WEAPON3	; code for the installed ship parts
_cheatsdone	dx.b	1
_cheatused	dx.b	1			; if set highscores are not saved

;======================================================================

	END
