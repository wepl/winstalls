;*---------------------------------------------------------------------------
;  :Modul.	dreamwebaga.asm
;  :Contents.	DreamWeb by Empire
;  :Author.	Wepl
;  :Original.
;  :Version.	$Id: kick31.asm 1.9 2006/05/07 19:01:59 wepl Exp wepl $
;  :History.	07.11.07 recreated from Dr.Zarkovs install (resourced)
;			 obsolete stuff removed, full caches now
;			 more fastmem for iocache
;		28.11.07 int init fixed
;  :Requires.	kick31.s
;  :Copyright.	Public Domain
;  :Language.	68000 Assembler
;  :Translator.	BASM 2.16, ASM-One 1.44, Asm-Pro 1.17, PhxAss 4.38
;  :To Do.
;---------------------------------------------------------------------------*

	INCDIR	Includes:
	INCLUDE	whdload.i
	INCLUDE	whdmacros.i
	INCLUDE	lvo/dos.i

	IFD BARFLY
	OUTPUT	"wart:dr/dreamweb/DreamWebAGA.Slave"
	BOPT	O+				;enable optimizing
	BOPT	OG+				;enable optimizing
	BOPT	ODd-				;disable mul optimizing
	BOPT	ODe-				;disable mul optimizing
	BOPT	w4-				;disable 64k warnings
	BOPT	wo-				;disable optimize warnings
	SUPER
	ENDC

;============================================================================

CHIPMEMSIZE	= $200000
FASTMEMSIZE	= $100000
NUMDRIVES	= 1
WPDRIVES	= %0000

;BLACKSCREEN
;BOOTBLOCK
BOOTDOS
;BOOTEARLY
;CBDOSLOADSEG
;CBDOSREAD
CACHE
DEBUG
;DISKSONBOOT
DOSASSIGN
;FONTHEIGHT	= 8
HDINIT
HRTMON
INITAGA
;INIT_AUDIO
;INIT_GADTOOLS
;INIT_LOWLEVEL
;INIT_MATHFFP
IOCACHE		= 50000
;JOYPADEMU
MEMFREE	= $100
;NEEDFPU
;NO68020
POINTERTICKS	= 1
;PROMOTE_DISPLAY
;STACKSIZE	= 6000
;TRDCHANGEDISK

;============================================================================

slv_Version	= 16
slv_Flags	= WHDLF_NoError|WHDLF_Examine
slv_keyexit	= $5d	;num*

;============================================================================

	INCLUDE	Sources:whdload/kick31.s

;============================================================================

	IFD BARFLY
	IFND	.passchk
	DOSCMD	"WDate  >T:date"
.passchk
	ENDC
	ENDC

slv_CurrentDir	dc.b	"data",0
slv_name	dc.b	"DreamWeb",0
slv_copy	dc.b	"1994 Emp¡re Software",0
slv_info	dc.b	"An Adventure by Creative Reality",10
		dc.b	"by JOTD/Dr.Zarkov/Wepl",10
		dc.b	"Version AGA 1.1 "
	IFD BARFLY
		INCBIN	"T:date"
	ENDC
		dc.b	0
	EVEN

;============================================================================
; like a program from "startup-sequence" executed, full dos process,
; HDINIT is required
;
; the following example is simple and wont work for BCPL programs and 
; programs build using MANX Aztec-C
; for a more compatible routine check kick13.s

	IFD BOOTDOS

_bootdos	move.l	(_resload,pc),a2	;A2 = resload

	;open doslib
		lea	(_dosname,pc),a1
		move.l	(4),a6
		jsr	(_LVOOldOpenLibrary,a6)
		lea	(_dosbase,pc),a0
		move.l	d0,(a0)
		move.l	d0,a6			;A6 = dosbase

	;assigns
		lea	(_disk1,pc),a0
		sub.l	a1,a1
		bsr	_dos_assign
		lea	(_disk2,pc),a0
		sub.l	a1,a1
		bsr	_dos_assign
		lea	(_disk3,pc),a0
		sub.l	a1,a1
		bsr	_dos_assign
		lea	(_disk4,pc),a0
		sub.l	a1,a1
		bsr	_dos_assign
		lea	(_disk5,pc),a0
		sub.l	a1,a1
		bsr	_dos_assign

	;check version
		lea	(_program,pc),a0
		move.l	a0,d1
		move.l	#MODE_OLDFILE,d2
		jsr	(_LVOOpen,a6)
		move.l	d0,d1
		beq	.program_err
		move.l	#300,d3
		sub.l	d3,a7
		move.l	a7,d2
		jsr	(_LVORead,a6)
		move.l	d3,d0
		move.l	a7,a0
		jsr	(resload_CRC16,a2)
		add.l	d3,a7
		
		cmp.w	#$bd35,d0		;en
		beq	.versionok
		cmp.w	#$40bf,d0		;de
		beq	.versionok
		pea	TDREASON_WRONGVER
		jmp	(resload_Abort,a2)
.versionok

	;load exe
		lea	(_program,pc),a0
		move.l	a0,d1
		jsr	(_LVOLoadSeg,a6)
		move.l	d0,d7			;D7 = segment
		beq	.program_err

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
		move.l	d7,a1
		add.l	a1,a1
		add.l	a1,a1
		moveq	#_args_end-_args,d0
		lea	(_args,pc),a0
		jsr	(4,a1)

QUIT_AFTER_PROGRAM_EXIT=1

	IFD QUIT_AFTER_PROGRAM_EXIT
		pea	TDREASON_OK
		move.l	(_resload,pc),a2
		jmp	(resload_Abort,a2)
	ELSE
	;remove exe
		move.l	d7,d1
		move.l	(_dosbase,pc),a6
		jsr	(_LVOUnLoadSeg,a6)

		moveq	#0,d0
		rts
	ENDC

.program_err	jsr	(_LVOIoErr,a6)
		pea	(_program,pc)
		move.l	d0,-(a7)
		pea	TDREASON_DOSREAD
		jmp	(resload_Abort,a2)

_pl_program	PL_START
		;PL_BKPT	$8a		;before intro
		PL_PS	$6da6,_bs1
		PL_S	$11ca2,6		;skip dma off
		PL_PS	$11d20,_intfix
		PL_PS	$1179c,_dbf
		PL_PS	$117b2,_dbf
		PL_W	$11a5e,9		;aud0vol.b
		;PL_P	$11a5e,.4
		;PL_BKPT	$11cb4			;init clist
		;PL_PS	$11cba,.1
		;PL_BKPT	$11f5e			;int_coper
		PL_P	$11daa,_intack
		PL_S	$11f78,6
		PL_END

.4	cmp.l	#$dff0a0,a5
	beq	.3
	illegal
.3	move.b	d5,(9,a5)
	rts


.1	movem.l	d0-a6,-(a7)
	move.l	a5,a3
.2	move.l	(a4),(a5)+
	cmp.l	#-2,(a4)+
	bne	.2
	move.l	_resload,a2
	move.l	a3,a0
	moveq	#2,d0
	jsr	(resload_ProtectWrite,a2)
	lea	(4,a3),a0
	moveq	#2,d0
	jsr	(resload_ProtectWrite,a2)
	lea	(8,a3),a0
	moveq	#2,d0
	jsr	(resload_ProtectWrite,a2)
	lea	(12,a3),a0
	moveq	#2,d0
	jsr	(resload_ProtectWrite,a2)
	lea	(16,a3),a0
	moveq	#2,d0
	jsr	(resload_ProtectWrite,a2)
	lea	(20,a3),a0
	moveq	#2,d0
	jsr	(resload_ProtectWrite,a2)
	lea	(24,a3),a0
	moveq	#2,d0
	jsr	(resload_ProtectWrite,a2)
	lea	(28,a3),a0
	moveq	#2,d0
	jsr	(resload_ProtectWrite,a2)
	movem.l	(a7)+,_MOVEMREGS
	add.l	#6,(a7)
	rts

	;calls blit routine with witdh/height=0
_bs1		and.l	#$ffff,d0		;original
		tst.w	d2
		beq	.i
		tst.w	d3
		beq	.i
		rts
.i		addq.l	#4,a7
		rts

_intack		tst.w	(intreqr,a6)
		move.l	(a7)+,a6
		move.l	(a7)+,a0
		rte

_intfix		move.l	a3,(IS_CODE,a2)		;original
		moveq	#INTB_COPER,d0		;original
		move.l	a2,a1
		rts

_dbf		moveq	#$12c/$28,d0
		move.l	d1,-(a7)
.loop		move.b	$dff006,d1
.wait		cmp.b	$dff006,d1
		beq	.wait
		dbf	d0,.loop
		move.l	(a7)+,d1
		addq.l	#2,(a7)
		rts

_disk1		dc.b	"1",0		;for Assign
_disk2		dc.b	"2",0		;for Assign
_disk3		dc.b	"3",0		;for Assign
_disk4		dc.b	"4",0		;for Assign
_disk5		dc.b	"5",0		;for Assign
_program	dc.b	"DreamWeb",0
_args		dc.b	10
_args_end
	EVEN

_dosbase	dc.l	0

	ENDC

;============================================================================
; callback/hook which gets executed after each successful call to dos.LoadSeg
; can also be used instead of _bootdos, requires the presence of
; "startup-sequence"

; the following example uses a parameter table to patch different executables
; after they get loaded

	IFD CBDOSLOADSEG

; D0 = BSTR name of the loaded program as BCPL string
; D1 = BPTR segment list of the loaded program as BCPL pointer

_cb_dosLoadSeg	lsl.l	#2,d0		;-> APTR
		move.l	d0,a0
		moveq	#0,d0
		move.b	(a0)+,d0	;D0 = name length
	;remove leading path
		move.l	a0,a1
		move.l	d0,d2
.2		move.b	(a1)+,d3
		subq.l	#1,d2
		cmp.b	#":",d3
		beq	.1
		cmp.b	#"/",d3
		beq	.1
		tst.l	d2
		bne	.2
		bra	.3
.1		move.l	a1,a0		;A0 = name
		move.l	d2,d0		;D0 = name length
		bra	.2
.3	;get hunk length sum
		move.l	d1,a1		;D1 = segment
		moveq	#0,d2
.add		add.l	a1,a1
		add.l	a1,a1
		add.l	(-4,a1),d2	;D2 = hunks length
		subq.l	#8,d2		;hunk header
		move.l	(a1),a1
		move.l	a1,d7
		bne	.add
	;search patch
		lea	(_cbls_patch,pc),a1
.next		move.l	(a1)+,d3
		movem.w	(a1)+,d4-d5
		beq	.end
		cmp.l	d2,d3		;length match?
		bne	.next
	;compare name
		lea	(_cbls_patch,pc,d4.w),a2
		move.l	a0,a3
		move.l	d0,d6
.cmp		move.b	(a3)+,d7
		cmp.b	#"a",d7
		blo	.l
		cmp.b	#"z",d7
		bhi	.l
		sub.b	#$20,d7
.l		cmp.b	(a2)+,d7
		bne	.next
		subq.l	#1,d6
		bne	.cmp
		tst.b	(a2)
		bne	.next
	;set debug
	IFD DEBUG
		clr.l	-(a7)
		move.l	d1,-(a7)
		pea	WHDLTAG_DBGSEG_SET
		move.l	a7,a0
		move.l	(_resload,pc),a2
		jsr	(resload_Control,a2)
		move.l	(4,a7),d1
		add.w	#12,a7
	ENDC
	;patch
		lea	(_cbls_patch,pc,d5.w),a0
		move.l	d1,a1
		move.l	(_resload,pc),a2
		jsr	(resload_PatchSeg,a2)
	;end
.end		rts

LSPATCH	MACRO
		dc.l	\1		;cumulated size of hunks (not filesize!)
		dc.w	\2-_cbls_patch	;name
		dc.w	\3-_cbls_patch	;patch list
	ENDM

_cbls_patch	LSPATCH	2516,.n_run,_p_run2568
		dc.l	0

	;all upper case!
.n_run		dc.b	"RUN",0
	EVEN

_p_run2568	PL_START
	;	PL_P	0,.1
		PL_END

	ENDC

;============================================================================
; callback/hook which gets executed after each successful call to
; dos.LoadRead

; the following example uses a parameter table to patch different files
; after they get loaded

	IFD CBDOSREAD

; D0 = ULONG bytes read
; D1 = ULONG offset in file
; A0 = CPTR name of file
; A1 = APTR memory buffer

_cb_dosRead
		move.l	a0,a2
.1		tst.b	(a2)+
		bne	.1
		lea	(.name,pc),a3
		move.l	a3,a4
.2		tst.b	(a4)+
		bne	.2
		sub.l	a4,a2
		add.l	a3,a2		;first char to check
.4		move.b	(a2)+,d2
		cmp.b	#"A",d2
		blo	.3
		cmp.b	#"Z",d2
		bhi	.3
		add.b	#$20,d2
.3		cmp.b	(a3)+,d2
		bne	.no
		tst.b	d2
		bne	.4

	;check position
		move.l	d0,d2
		add.l	d1,d2
		lea	(.data,pc),a2
		moveq	#0,d3
.next		movem.w	(a2)+,d3-d4
		tst.w	d3
		beq	.no
		cmp.l	d1,d3
		blo	.next
		cmp.l	d2,d3
		bhs	.next
		sub.l	d1,d3
		move.b	d4,(a1,d3.l)
		bra	.next

.no		rts

.name		dc.b	"tables01",0	;lower case!
	EVEN
	;offset, new data
.data		dc.w	$4278,$c	;original = 0b
		dc.w	$45b4,$c	;original = 0b
		dc.w	0

	ENDC

;============================================================================

	END

