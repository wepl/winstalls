;*---------------------------------------------------------------------------
;  :Program.	Flink.asm
;  :Contents.	Slave for "Flink" from Psygnosis
;  :Author.	Mr.Larmer of Wanted Team, Harry, Wepl
;  :Version.	$Id: Flink.asm 1.7 2009/05/30 23:15:36 wepl Exp wepl $
;  :History.	22.03.99/2.7.2000
;		08.04.04 rework for kickemu
;		23.08.05 JOYPADEMU added
;		30.08.05 auto set of correct language
;		03.12.05 chip memory increased to fix sound
;		30.05.09 auto language fixed for italian->spanish
;		09.06.09 version bump for new joypad emu with force option
;		08.11.26 adapted for repo build (vasm/basm)
;		15.12.26 CD audio via resload_Audio
;  :Requires.	kick31.s
;  :Copyright.	Public Domain
;  :Language.	68000 Assembler
;  :Translator.	BASM 2.16, vasm
;  :To Do.
;---------------------------------------------------------------------------*

Trainer		=	0	; 0-off, 1-on

	INCLUDE	whdload.i
	INCLUDE	whdmacros.i
	INCLUDE	lvo/dos.i

	IFD BARFLY
	OUTPUT	"wart:fi/flink/Flink.Slave"
	BOPT	O+				;enable optimizing
	BOPT	OG+				;enable optimizing
	BOPT	ODd-				;disable mul optimizing
	BOPT	ODe-				;disable mul optimizing
	BOPT	w4-				;disable 64k warnings
	BOPT	wo-				;disable optimize warnings
	SUPER
	MC68020
	ENDC

;============================================================================

CHIPMEMSIZE	= $200000-$40000
FASTMEMSIZE	= $80000-$33000
NUMDRIVES	= 1
WPDRIVES	= %0000

;BLACKSCREEN
;BOOTBLOCK
BOOTDOS
;BOOTEARLY
;CBDOSLOADSEG
;CBDOSREAD
CACHE
;DEBUG
;DOSASSIGN
;DISKSONBOOT
;FONTHEIGHT	= 8
HDINIT
;INITAGA
;INIT_AUDIO
;INIT_GADTOOLS
;INIT_MATHFFP
INIT_LOWLEVEL
JOYPADEMU
;HRTMON
;IOCACHE	= 1024
;MEMFREE	= $200
;NEEDFPU
;POINTERTICKS	= 1
;STACKSIZE	= 6000
;TRDCHANGEDISK

;============================================================================

slv_Version	= 21		;resload_Audio
slv_Flags	= WHDLF_NoError|WHDLF_Examine|WHDLF_ReqAGA|WHDLF_Req68020
slv_keyexit	= $5d

;============================================================================

	INCLUDE	whdload/kick31.s

;============================================================================

slv_CurrentDir	dc.b	"data",0
slv_config	= slv_base
slv_MemConfig	= slv_base
slv_name	dc.b	"Flink",0
slv_copy	dc.b	"1994 Psygnosis",0
slv_info	dc.b	"adapted by Mr.Larmer, Harry, Wepl",10
		dc.b	"Version 2.5 "
		INCBIN	".date"
		dc.b	0
_programreq	dc.b	"cannot loadseg "
_program	dc.b	"flink",0
	EVEN

;============================================================================
; like a program from "startup-sequence" executed, full dos process,
; HDINIT is required

	IFD BOOTDOS

_bootdos	move.l	(_resload),a2		;A2 = _resload

	;alloc mem for blitter faults
		move.l	4,a6
		move.l	#$10000,d0
		moveq	#MEMF_CHIP,d1
		jsr	(_LVOAllocMem,a6)

	;open doslib
		lea	(_dosname,pc),a1
		move.l	(4),a6
		jsr	(_LVOOldOpenLibrary,a6)
		move.l	d0,a6			;A6 = dosbase

	;load exe
		lea	(_program,pc),a0
		move.l	a0,d1
		jsr	(_LVOLoadSeg,a6)
		move.l	d0,d7			;D7 = segment
		bne	.programok
		pea	_program
		pea	ERROR_OBJECT_NOT_FOUND
		pea	TDREASON_DOSREAD
		jmp	(resload_Abort,a2)
.programok

	;set language in patch list
	;the game does not use lowlevel.GetLanguageSelection, it always starts
	;in English and the language can only be changed in the options menu
	;the variable at $918cc is an offset into tables of text pointers:
	;0=English 4=French 8=German 12=Spanish 16=Dutch
		move.l	_language,d0
		moveq	#4,d1
		cmp.w	#LANG_FRENCH,d0
		beq	.set
		moveq	#8,d1
		cmp.w	#LANG_GERMAN,d0
		beq	.set
		moveq	#12,d1
		cmp.w	#LANG_SPANISH,d0
		beq	.set
		moveq	#16,d1
		cmp.w	#LANG_DUTCH,d0
		bne	.skip
.set		lea	_pl_program+6,a0
		move.w	d1,(a0)
.skip

	;patch
		lea	(_pl_program,pc),a0
		move.l	d7,a1
		jsr	(resload_PatchSeg,a2)

	IFD DEBUG
	;set debug
		clr.l	-(a7)
		move.l	d7,-(a7)
		pea	WHDLTAG_DBGSEG_SET
		move.l	a7,a0
		jsr	(resload_Control,a2)
		add.w	#12,a7
	ENDC

	;call
		sub.l	a0,a0			;basm bug
		jmp	(4,d7.l*4)		;will be (4,a0,d7.l*4)

_pl_program	PL_START
		PL_W	$918cc,0		;language, must be the first entry, value is set above
		PL_S	$1d6,4			;skip reading vbr
		PL_S	$11a,$15e-$11a		;dont open cd.device, error code at $40c stays 0 (= opened)
		PL_S	$af2,$b0e-$af2		; dont force lowlevel port0 to GAMECTLR
		PL_S	$b72,6			; skip set NTSC mode
		PL_S	$c6c,6			; skip read DSKDATR
	PL_PS	$102e,.bw1
	PL_PS	$10aa,.bw1
	PL_PS	$1116,.bw1
	PL_PS	$1fc0,.bw1
	PL_PS	$5512,.bw1
	PL_PS	$5588,.bw1
	PL_PS	$55ee,.bw1
	PL_PS	$199e0,.af1
		PL_R	$21ec0			; skip init disk drive (motor off)
		PL_W	$221fe,$207B		; REMOVE CRASH IN SEVERAL SPELLS
	;play CD track, the original enables the system for using the cd.device
		PL_S	$21ba0,$21c2e-$21ba0	;skip enabling the system, abort old request
		PL_PS	$21c36,.cdplay
		PL_S	$21c3c,$21c52-$21c3c	;skip check request
		PL_S	$21c62,$21c9c-$21c62	;skip disabling the system
	;stop CD audio
		PL_PS	$21cb0,.cdstop
		PL_S	$21cb6,$21d22-$21cb6	;skip enabling the system, abort old request
		PL_S	$21d44,$21d7e-$21d44	;skip disabling the system
	;loading, the original stops the CD audio because the CD drive cannot
	;read data while playing, this is not required here, the music continues
	;until the game stops it or starts another track after loading
		PL_S	$21dba,$21f00-$21dba	;skip stopping CD audio, enabling the system
		PL_P	$21f26,.load
	IFD DEBUG
		PL_PS	$225d6,.bw
	ENDC
	ifne	Trainer
		PL_S	$78AE,6
		PL_B	$7956,$4a
		PL_B	$18144,$4a
		PL_B	$19536,$4a
		PL_B	$1BCD4,$4a
		PL_B	$1BE62,$4a
		PL_B	$1C35A,$4a
		PL_B	$1C624,12
		PL_B	$1C898,12
		PL_B	$1C950,$4a
		PL_B	$1CC0E,12
		PL_B	$1CDD4,$4a
		PL_B	$1CEE2,$4a
		PL_B	$1D16E,$4a
		PL_W	$20B56,$4e71
	endc
		PL_END

.af1	;	move.l	(4,a6),(a0)+
	;	dbf	d0,.af1
		rts

.bw1		BLITWAIT
		move.w	#INTF_BLIT,_custom+intreq
		addq.l	#4,(a7)
		rts

	IFD DEBUG
.bw		tst.w	(_custom+dmaconr)
		move.w	#INTF_BLIT,(_custom+intreq)
		addq.l	#2,(a7)
		rts
	ENDC

	;all registers are saved by the game
	;a track is played once, the game counts its length in the vbi and
	;starts the next (mostly the same) track afterwards
.cdplay		move.l	d0,d1			;track number
		moveq	#WHDLAUDC_PLAY,d0
		bra	.cdaudio
.cdstop		moveq	#WHDLAUDC_STOP,d0
		moveq	#0,d1
.cdaudio	moveq	#0,d2			;flags
		move.l	(_resload,pc),a0
		jmp	(resload_Audio,a0)

.load		movem.l	d0-d1/a0-a2,-(a7)
		move.l	d1,a0			;name
		move.l	d4,a1			;destination
		move.l	_resload,a2
		jsr	(resload_LoadFileDecrunch,a2)
		movem.l	(a7)+,_MOVEMREGS
		rts

	IFEQ 1
;		move.l	#$70004E71,$154(A1)	; open cd device
		move.l	#$91C84E71,$37A(A1)	; skip read VBR

		move.w	#$6004,$B72(A1)		; skip set NTSC mode

		move.w	#$6002,$C6C(A1)		; skip read DSKDATR

;		add.l	#$21C3A,A1
;		move.l	#$70004E71,(A1)		; skip SendIO for cd.device
;		sub.l	#$21C3A,A1

		add.l	#$21EC0,A1
		move.w	#$4E75,(A1)		; skip init disk drive
		sub.l	#$21EC0,A1
	MOVE.L	A1,A0			;REMOVE CRASH IN  SEVERAL SPELLS
	ADD.L	#$3C106-$19F08,A0
	MOVE.W	#$207B,(A0)
	ENDC

	ENDC

;============================================================================

	END
