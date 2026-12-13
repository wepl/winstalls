;*---------------------------------------------------------------------------
;  :Program.	LaleSavascilari.asm
;  :Contents.	Slave for "Istanbul Efsaneleri - Lale Savascilari"
;		(c) 1995 Silicon Worx
;  :Version.	1.1
;  :History.	10.12.26 1.1 single source, patchlists, reduced memory,
;		             partial CRC and kickemu CloseFont fix
;		18.11.26 1.0 initial release on Aminet
;  :Requires.	kick13.s (10.12.26 or later)
;  :Copyright.	Public Domain
;  :Language.	68000 Assembler
;  :Translator.	vasm 2.0
;  :Notes.	The game is a compiled AMOS Professional program. Its code
;		hunks are compressed by the AMOS Pro compiler ("xVdg"), the
;		loader in hunk 0 unpacks and relocates them and finally
;		starts the program via "jsr (a0)" at hunk0+$434.
;		Just before that call the Slave gets control and patches the
;		unpacked code.
;		Removed manual protections (asking for a word of the manual):
;		 - at the program start ("kelime :" prompt before the menu)
;		 - inside the scenario script (battle/script command)
;		Both disks are installed into the same directory, exactly as
;		the original "hdinstall" script does.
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
slv_name	dc.b	"Istanbul Efsaneleri - Lale Savascilari",0
slv_copy	dc.b	"1995 Silicon Worx",0
slv_info	dc.b	"adapted for WHDLoad by Onur Buyukcaglar",10
		dc.b	"manual protections removed",10
		dc.b	"Version 1.1 (10.12.2026)",0
slv_config	= slv_base
	EVEN

;============================================================================
; like a program from "startup-sequence" executed, full dos process

_bootdos	lea	(_saveregs,pc),a0
		movem.l	d1-d3/d5-d7/a1-a2/a4-a6,(a0)
		move.l	(_resload,pc),a2	;A2 = resload

	;check size and the first 512 bytes of the packed game in hunk 1
		lea	(_game,pc),a0
		jsr	(resload_GetFileSize,a2)
		cmp.l	#203276,d0
		bne	.wrongver
		lea	(_game,pc),a0
		move.l	#$200,d0		;length
		move.l	#$bac,d1		;offset of xVdg header
		sub.l	d0,a7
		move.l	a7,a1
		jsr	(resload_LoadFileOffset,a2)
		move.l	#$200,d0
		move.l	a7,a0
		jsr	(resload_CRC16,a2)
		add.l	#$200,a7
		cmp.w	#$abd7,d0
		bne	.wrongver

	;the original disks are named "Lale-1" and "lale-2"
		lea	(_vol_1,pc),a0
		sub.l	a1,a1
		bsr	_dos_assign
		lea	(_vol_2,pc),a0
		sub.l	a1,a1
		bsr	_dos_assign

	;open doslib
		move.l	(4),a6			;A6 = execbase
		lea	(_dosname,pc),a1
		jsr	(_LVOOldOpenLibrary,a6)
		move.l	d0,a6			;A6 = dosbase

	;load game
		lea	(_game,pc),a0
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

	;patch loader in hunk 0
		lea	(_pl_loader,pc),a0
		move.l	d7,a1
		move.l	(_resload,pc),a2
		jsr	(resload_PatchSeg,a2)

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

		pea	TDREASON_OK
		move.l	(_resload,pc),a2
		jmp	(resload_Abort,a2)

.wrongver	pea	TDREASON_WRONGVER
		jmp	(resload_Abort,a2)

.loaderr	jsr	(_LVOIoErr,a6)
		pea	(_game,pc)
		move.l	d0,-(a7)
		pea	TDREASON_DOSREAD
		move.l	(_resload,pc),a2
		jmp	(resload_Abort,a2)

; hunk 0 = loader of the AMOS Pro compiler, hook in before the program start
;	$428	movea.l	($18,a4),a0	;start of program
;	$42c	movea.l	($67e,a5),a3
;	$430	movea.l	($1c,a4),a4
;	$434	jsr	(a0)
; the three moves are done by _start_hook, so the program itself is still
; called by the original "jsr (a0)"

_pl_loader	PL_START
		PL_PS	$428,_start_hook
		PL_NOPS	$42e,3
		PL_END

;============================================================================
; called from hunk0+$428, does the replaced instructions and patches the
; unpacked and relocated main program, all other registers must be kept

_start_hook	move.l	($18,a4),a0		;main program
		move.l	($67e,a5),a3
		move.l	($1c,a4),a4
		movem.l	d0-d1/a0-a2,-(a7)
		move.l	a0,a1
		lea	(_pl_main,pc),a0
		move.l	(_resload,pc),a2
		jsr	(resload_Patch,a2)
		movem.l	(a7)+,d0-d1/a0-a2
		rts

; unpacked main program
_pl_main	PL_START
	; start of the game, after the colours for the prompt have been set:
	;	$5a2	move.l	#"sOyleyin bakalIm kitapCIGInIzIn",-(a3)
	;	...	print prompt
	;	$626	move.l	($3f8,a6),d3	;restore variable
	;	$62a	move.l	d3,($380,a6)
	;	$62e	move.l	($3f2,a6),-(a3)	;expected word
	;	...	input word, repeat at $4bc if wrong
	;	$65c	main menu
		PL_S	$5a2,$626-$5a2		;skip prompt
		PL_S	$62e,$65c-$62e		;skip input and check
	; script command asking for a manual word during the game:
	;	$4c62	move.l	($380,a6),d3	;save variable
	;	...	print prompt, restore variable, input word
	;	$4cdc	move.l	#"",d3		;validation of script data
	;	...
	;	$4e50	beq.w	$4ac8		;ask again if wrong
	;	$4e54	jmp	next_command
		PL_S	$4c62,$4cdc-$4c62	;skip prompt and input
		PL_NOPS	$4e50,2			;accept any word
		PL_END

;============================================================================

_vol_1		dc.b	"Lale-1",0
_vol_2		dc.b	"lale-2",0
_game		dc.b	"Lale Savascilari",0
	CNOP	0,4
_args		dc.b	10			;must be longword aligned (BPTR)
_args_end
	EVEN
_saveregs	ds.l	11

;============================================================================

	END
