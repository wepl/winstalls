;*---------------------------------------------------------------------------
;  :Program.	UmutTarlalari.asm
;  :Contents.	Slave for "Umut Tarlalari" (c) 1993 Silicon Worx
;  :Version.	1.1
;  :History.	10.12.26 1.1 single source, PatchSeg, CRC version check,
;			     CloseFont(NULL) fix moved into kickemu
;		18.11.26 1.0 initial release (Aminet)
;  :Requires.	kick13.s (10.12.26 or later)
;  :Copyright.	Public Domain
;  :Language.	68000 Assembler
;  :Translator.	vasm 2.0
;  :Notes.	The game is a compiled AMOS program. It is started the same
;		way as the original startup-sequence does: first the intro
;		"UMUT_TARLALARI", then the game "S/UMT".
;		The manual based protection (the 1..45 number grid asking for
;		the value referenced by three numbers) is skipped completely:
;		the "Gosub protection" in S/UMT is replaced by a branch.
;		The original volume names "UMT A:" and "UMT B:" are assigned
;		to the install directory, both disks are installed into the
;		same directory.
;---------------------------------------------------------------------------*

	INCLUDE	whdload.i
	INCLUDE	whdmacros.i
	INCLUDE	lvo/dos.i
	INCLUDE	lvo/exec.i
	INCLUDE	dos/dosextens.i

;============================================================================

CHIPMEMSIZE	= $80000	;size of chip memory
FASTMEMSIZE	= $80000	;size of fast memory
NUMDRIVES	= 1		;amount of floppy drives to be configured
WPDRIVES	= %0000		;write protection of floppy drives

;BLACKSCREEN			;set all initial colors to black
;BOOTBLOCK			;enable _bootblock routine
BOOTDOS				;enable _bootdos routine
;BOOTEARLY			;enable _bootearly routine
;CBDOSLOADSEG			;enable _cb_dosLoadSeg routine
;CBDOSREAD			;enable _cb_dosRead routine
;CBKEYBOARD			;enable _cb_keyboard routine
;CACHE				;enable inst/data cache for fast memory with MMU
CACHECHIP			;enable inst cache for chip/fast memory
;CACHECHIPDATA			;enable inst/data cache for chip/fast memory
;DEBUG				;add more internal checks
;DISKSONBOOT			;insert disks in floppy drives
DOSASSIGN			;enable _dos_assign routine
;FONTHEIGHT	= 8		;enable 80 chars per line
HDINIT				;initialize filesystem handler
;HRTMON				;add support for HrtMON
IOCACHE		= 1024		;cache for the filesystem handler (per fh)
;MEMFREE	= $200		;location to store free memory counter
;NEEDFPU			;set requirement for a fpu
;POINTERTICKS	= 1		;set mouse speed
;SEGTRACKER			;add segment tracker
;SETKEYBOARD			;activate host keymap
;SETPATCH			;enable patches from SetPatch 1.38
;SNOOPFS			;trace filesystem handler
STACKSIZE	= 8000		;increase default stack
;TRDCHANGEDISK			;enable _trd_changedisk routine
;WHDCTRL			;add WHDCtrl resident command

;============================================================================

slv_Version	= 17
slv_Flags	= WHDLF_NoError
slv_keyexit	= $59	;F10

;============================================================================

	INCLUDE	whdload/kick13.s

;============================================================================

slv_CurrentDir	dc.b	"data",0
slv_name	dc.b	"Umut Tarlalari",0
slv_copy	dc.b	"1993 Silicon Worx",0
slv_info	dc.b	"adapted for WHDLoad by Onur Buyukcaglar",10
		dc.b	"manual protection removed",10
		dc.b	"Version 1.1 (10.12.2026)",0
slv_config	dc.b	"C1:B:skip intro",0
	EVEN

;============================================================================
; like a program from "startup-sequence" executed, full dos process

_bootdos	lea	(_saveregs,pc),a0
		movem.l	d1-d3/d5-d7/a1-a2/a4-a6,(a0)
		move.l	(_resload,pc),a2	;A2 = resload

	;check version, file size and the code around the patch in hunk 1
	;(the file is too large to be loaded completely for a CRC)
		lea	(_game,pc),a0
		jsr	(resload_GetFileSize,a2)
		cmp.l	#478500,d0
		bne	.wrongver
		lea	(_game,pc),a0
		move.l	#$200,d0		;length
		move.l	#$93c+$1800,d1		;offset, hunk 1 data starts at $93c
		sub.l	d0,a7
		move.l	a7,a1			;buffer
		jsr	(resload_LoadFileOffset,a2)
		move.l	#$200,d0
		move.l	a7,a0
		jsr	(resload_CRC16,a2)
		add.l	#$200,a7
		cmp.w	#$5e85,d0
		bne	.wrongver

	;assign original volume names to the install directory
		lea	(_vol_a,pc),a0
		sub.l	a1,a1
		bsr	_dos_assign
		lea	(_vol_b,pc),a0
		sub.l	a1,a1
		bsr	_dos_assign

	;open doslib
		move.l	(4),a6			;A6 = execbase
		lea	(_dosname,pc),a1
		jsr	(_LVOOldOpenLibrary,a6)
		move.l	d0,a6			;A6 = dosbase

	;intro, skipped with Custom1
		lea	(_ctltags,pc),a0
		move.l	(_resload,pc),a2
		jsr	(resload_Control,a2)
		move.l	(_ctl_custom1,pc),d0
		bne	.nointro
		lea	(_intro,pc),a0
		sub.l	a1,a1			;no patches
		bsr	_exec
.nointro
	;game
		lea	(_game,pc),a0
		lea	(_pl_game,pc),a1
		bsr	_exec

		pea	TDREASON_OK
		move.l	(_resload,pc),a2
		jmp	(resload_Abort,a2)

.wrongver	pea	TDREASON_WRONGVER
		jmp	(resload_Abort,a2)

; hunk 1 of S/UMT:
;	$18d8	lea	(protection).l,a0	41f9 xxxx xxxx
;	$18de	lea	(-4,a7),a1		43ef fffc
;	$18e2	move.l	a1,($9de,a5)		2b49 09de
;	$18e6	jsr	(a0)			4e90
;	$18e8	next statement			49fa fffe
; the branch must only overwrite the opcode word, the absolute address behind
; it gets relocated by the AMOS runtime afterwards
; PatchSeg offsets include the $8f4 bytes of hunk 0.

_pl_game	PL_START
		PL_W	$8f4+$18d8,$600e	;bra.b $18e8
		PL_END

;============================================================================
; load, patch, call and unload a program like the CLI would do
; the program gets the stack and registers the CLI has given _bootdos
; IN:	A0 = CPTR  name
;	A1 = APTR  patchlist or 0
;	A6 = dosbase

_exec		move.l	a0,d5			;D5 = name
		move.l	a1,d6			;D6 = patchlist
		move.l	a0,d1
		jsr	(_LVOLoadSeg,a6)
		move.l	d0,d7			;D7 = segment
		beq	.loaderr
	IFD DEBUG
		clr.l	-(a7)
		move.l	d7,-(a7)
		pea	WHDLTAG_DBGSEG_SET
		move.l	a7,a0
		move.l	(_resload,pc),a2
		jsr	(resload_Control,a2)
		add.w	#12,a7
	ENDC

	;patch hunk 1
		tst.l	d6
		beq	.nopatch
		move.l	d7,a1			;BPTR to segment list
		move.l	d6,a0
		move.l	(_resload,pc),a2
		jsr	(resload_PatchSeg,a2)
.nopatch
	;save our context, the return address is removed from the stack
		lea	(_execregs,pc),a0
		move.l	d7,(a0)+
		move.l	a6,(a0)+
		move.l	(a7)+,(a0)

	;set the argument line as Input() buffer like the CLI does
		jsr	(_LVOInput,a6)
		lsl.l	#2,d0			;BPTR -> APTR
		move.l	d0,a0
		lea	(_args,pc),a1
		move.l	a1,d0
		lsr.l	#2,d0			;APTR -> BPTR
		move.l	d0,(fh_Buf,a0)
		clr.l	(fh_Pos,a0)
		moveq	#_args_end-_args,d0
		move.l	d0,(fh_End,a0)

	;call with the registers the CLI has given us
		lsl.l	#2,d7
		move.l	d7,a3
		lea	(_args,pc),a0
		moveq	#_args_end-_args,d0
		movem.l	(_saveregs,pc),d1-d3/d5-d7/a1-a2/a4-a6
		jsr	(4,a3)

	;unload
		movem.l	(_execregs,pc),d1/a6
		jsr	(_LVOUnLoadSeg,a6)
		move.l	(_execregs+8,pc),-(a7)
		rts

.loaderr	jsr	(_LVOIoErr,a6)
		move.l	d5,-(a7)
		move.l	d0,-(a7)
		pea	TDREASON_DOSREAD
		move.l	(_resload,pc),a2
		jmp	(resload_Abort,a2)

;============================================================================

_vol_a		dc.b	"UMT A",0
_vol_b		dc.b	"UMT B",0
_intro		dc.b	"UMUT_TARLALARI",0
_game		dc.b	"S/UMT",0
	CNOP	0,4
_args		dc.b	10			;must be longword aligned (BPTR)
_args_end
	EVEN
_ctltags	dc.l	WHDLTAG_CUSTOM1_GET
_ctl_custom1	dc.l	0
		dc.l	TAG_DONE
_execregs	ds.l	3			;segment, dosbase, return address
_saveregs	ds.l	11

;============================================================================

	END
