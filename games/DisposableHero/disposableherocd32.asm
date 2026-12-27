;*---------------------------------------------------------------------------
;  :Modul.      disposableherocd32.asm
;  :Contents.   Slave for "Disposable Hero" CD32
;  :Author.     CFou!, based on kick31.asm by Wepl
;  :History.    04.03.03 started
;               22.06.03 rework for whdload v16
;               22.12.26 repo import, kick31cd32.s replaced by kick31.s with
;                        INIT_LOWLEVEL/INIT_CDDEVICE
;               27.12.26 skip intro and trainers via Custom added, keys F1/F2/F9
;                        removed, patch lists used, keyboard can be used to enter
;                        the highscore name, outro can be left with fire
;  :Requires.   kick31.s, WHDLoad 21+
;  :Copyright.  Public Domain
;  :Language.   68000 Assembler
;  :Translator. BASM 2.16, vasm
;  :To Do.
;---------------------------------------------------------------------------*

        INCLUDE whdload.i
        INCLUDE whdmacros.i
        INCLUDE lvo/dos.i

        IFD BARFLY
        OUTPUT  "wart:di/disposablehero/DisposableHeroCD32.Slave"
        BOPT    O+                              ;enable optimizing
        BOPT    OG+                             ;enable optimizing
        BOPT    ODd-                            ;disable mul optimizing
        BOPT    ODe-                            ;disable mul optimizing
        BOPT    w4-                             ;disable 64k warnings
        BOPT    wo-                             ;disable optimize warnings
        SUPER
        ENDC

;  ============================================================================

CHIPMEMSIZE     = $130000    ; game allocates $f400-$130000
FASTMEMSIZE     = $20000     ; system structures and stack
NUMDRIVES       = 0
WPDRIVES        = %1000

;BLACKSCREEN
;BOOTBLOCK
BOOTDOS
;BOOTEARLY
;CBDOSLOADSEG
;CBDOSREAD
;CACHE
;DEBUG;
;DOSASSIGN
;DISKSONBOOT
;;FONTHEIGHT     = 8
HDINIT
;INITAGA
;INIT_AUDIO
INIT_CDDEVICE
;INIT_GADTOOLS
INIT_LOWLEVEL
;INIT_MATHFFP
;INIT_NONVOLATILE			;opened but not used by the game
;HRTMON
;IOCACHE        = 1024
;MEMFREE        = $200
;NEEDFPU
;POINTERTICKS   = 1
;STACKSIZE      = 6000
;TRDCHANGEDISK
;SETPATCH
;============================================================================

slv_Version     = 21             ;cddevice.s requires resload_Audio
slv_Flags       = WHDLF_NoError|WHDLF_Examine|WHDLF_EmulTrap|WHDLF_NoKbd
slv_keyexit     = $59   ;F10

;============================================================================

	INCLUDE	whdload/kick31.s

;============================================================================

slv_CurrentDir	dc.b	"data",0
slv_name	dc.b	"Disposable Hero CD32",0
slv_copy	dc.b	"1994 Gremlin/Euphoria",0
slv_info	dc.b	"Coded by CFou! using Wepl's KickEmul",10
		dc.b	"Version 1.8 "
	INCBIN  ".date"
                dc.b    0
slv_config	dc.b	"C1:X:Skip Intro:2;"
		dc.b	"C4:L:Game Mode:Normal,Hard,Arcade,Easy;"
		dc.b	"C1:X:Enable Cheat Menu:0;"
		dc.b	"C2:L:Lives:3,5,7,9,Unlimited;"
		dc.b	"C3:L:Start Level:1,2,3,4,5;"
		dc.b	"C1:X:Collision Off:1;"
		dc.b	"C1:X:Shop Unlimited Power:3;"
		dc.b	"C1:X:Shop All Parts:4;"
		dc.b 0
slv_MemConfig	= slv_base		; disabled
_program1	dc.b    "boot",0
_args           dc.b    10
_args_end       dc.b    0
save_game_name	dc.b	'DisposableHero.save',0
        EVEN

;============================================================================
; like a program from "startup-sequence" executed, full dos process,
; HDINIT is required

        IFD BOOTDOS

_bootdos	move.l	(_resload),a2		;A2 = resload

        ;get tags
                lea     (_tag,pc),a0
                jsr     (resload_Control,a2)
        
	;open doslib
		lea	(_dosname,pc),a1
		move.l	(4),a6
		jsr	(_LVOOldOpenLibrary,a6)
		move.l	d0,a6			;A6 = dosbase

	;load the program
		lea	(_program1,pc),a0
		move.l	a0,d1
		jsr	(_LVOLoadSeg,a6)
		move.l	d0,d7			;D7 = segment
		beq	.notfound

		bsr	_patch_main

	;call the program, it only returns if there is not enough memory
		lsl.l	#2,d7
		move.l	d7,a1
		lea	(_args,pc),a0
		moveq	#_args_end-_args,d0
		jsr	(4,a1)

		pea	TDREASON_OK
		bra	.abort

.notfound	pea	(_program1,pc)
		pea	205			; file not found
		pea	TDREASON_DOSREAD
.abort		move.l	(_resload,pc),-(a7)
		add.l	#resload_Abort,(a7)
		rts

        ENDC

;======================================================================

_FlushCache	movem.l	d0-d1/a0-a2,-(a7)
		move.l	_resload(pc),a2
		jsr	resload_FlushCache(a2)
		movem.l	(sp)+,d0-d1/a0-a2
		rts

;======================================================================

; patch the loaded program
; IN:	d7 = BPTR segment

_patch_main
	movem.l d0-a6,-(a7)
        ;call
        move.l  d7,a1
        add.l   a1,a1
        add.l   a1,a1
	add.l	#4,a1
	
	move.l	a1,a5

	lea	_PL_Boot(pc),a0	;Patch boot
	move.l	_resload(pc),a2
	jsr	resload_Patch(a2)

	move.w	#$83d0,$dff096	;Turn on DMA

	move.l	a5,a0
	add.l	#$13872-$13808,a0
	patch	0(a0),_intro
	bsr 	instal_touche

	bsr	_FlushCache
	movem.l (a7)+,d0-a6
	rts

; the intro has been loaded and relocated
; IN:	a0 = base address of the game, a multiple of $10000 depending on free memory
;	(sp) = base address

_intro		add.l	#$50000,(sp)		; original, entry of the intro
		movem.l	d0-d1/a0-a2,-(sp)
		lea	(_base,pc),a1
		move.l	a0,(a1)
		lea	(_pl_intro,pc),a0
		move.l	(5*4,sp),a1
		move.l	(_resload,pc),a2
		jsr	(resload_Patch,a2)
		movem.l	(sp)+,d0-d1/a0-a2
		move.l	(sp),a1			; original
		rts

; the intro relocates itself after this, therefore longwords which will be
; relocated must not be changed

_pl_intro	PL_START
	PL_IFC1X	2
		PL_S	$5e0e,$5f4c-$5e0e	; no music, no graphics
		PL_S	$5f76,$60cc-$5f76	; continue with loading the game
	PL_ENDIF
		PL_P	$6180,_game
		PL_END

; the game has been loaded
; IN:	a0 = base address
;	a2 = offset of the main program

_game		add.l	a0,a2			; original
		movem.l	d0-d1/a0-a2,-(sp)
		move.l	a0,a1
		add.l	#$16734,a1
		bsr	_loadcd32
		move.l	a0,a1
		lea	(_pl_game,pc),a0
		move.l	(_resload,pc),a2
		jsr	(resload_Patch,a2)
		movem.l	(sp)+,d0-d1/a0-a2
		move.l	a0,a1			; original
		jmp	(a2)			; original

_pl_game	PL_START
		PL_PSS	$e5bc,_main,2		; main program has been relocated
		PL_PSS	$eb5a,_parts,2		; parts available at game start
		PL_END

_main		movem.l	d1/a1-a2,-(sp)
		lea	(_pl_main,pc),a0
		move.l	(_base,pc),a1
		move.l	(_resload,pc),a2
		jsr	(resload_Patch,a2)
		movem.l	(sp)+,d1/a1-a2
		move.w	#$3f0,d0		; original
		lea	(-$6119,a5),a0		; original
		rts

_pl_main	PL_START
		PL_PS	$ea74,_menu
		PL_PS	$ecb2,_shop
		PL_PSS	$ef08,_waitlevel,2	; level has been loaded
		PL_PSS	$ef50,_waitlevel,2	; the same before loading the outro
		PL_PS	$ef90,_outro
		PL_P	$1005a,_weaponbuf	; larger buffers for the ship parts
		PL_P	$1059e,_weaponbuf+WEAPON1
		PL_PSS	$1158c,_weapons,16
		PL_PSS	$115bc,_weapons1,10
		PL_W	$115d8,WEAPON1+WEAPON2-2
		PL_P	$115e4,_weapons3
		PL_PSS	$10c20,_maprow,2	; access beyond end of table
		PL_END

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
		clr.w	(-$6071,a5)		; start of section 1
		move.w	#WEAPON1,(-$606f,a5)	; start of section 2
		move.w	#WEAPON1+WEAPON2,(-$606d,a5)	; start of section 3
		rts

_weapons1	move.l	a0,-(sp)
		move.w	#$4ef9,(a4,d0.w)	; jmp
		move.l	(_base,pc),a0
		add.l	#$103ca,a0		; code behind the first gap
		move.l	a0,(2,a4,d0.w)
		move.l	(sp)+,a0
		rts

_weapons3	tst.w	(-$606b,a5)
		bne	.rts
		move.l	#$4eed5bad,(a4,d0.w)	; original, jmp (x,a5)
		bra	_FlushCache
.rts		move.w	#$4e75,(a4,d0.w)	; original, rts
		bra	_FlushCache

; the next level has been loaded or the outro will be loaded, keep the animation
; visible, there is no wait if the menu follows (next level is 1)
; IN:	a5 = base address + $7fff

_waitlevel	movem.l	d0-d1/a0-a1,-(sp)
		cmp.w	#1,(-$62ab,a5)		; next level
		beq	.skip
		move.l	#30*10,d0		; 30 seconds or button
		move.l	(_resload,pc),a0
		jsr	(resload_Delay,a0)
.skip		move.l	(_base,pc),a0
		add.l	#$ae150,a0
		move.w	#1,(a0)			; original, finish the animation
		movem.l	(sp)+,d0-d1/a0-a1
		rts

; menu has been loaded, it gets loaded each time

_menu		lea	(_menubase,pc),a1
		move.l	a0,(a1)
		lea	(_pl_menu,pc),a1
		bsr	_relocpatch
		bsr	_cheats
		lea	(good,pc),a0
		move.l	#1,(a0)
		bra	instal_touche

_pl_menu	PL_START
	PL_IFC1X	0
		PL_NOP	$752c,2			; always enable the cheat page
	PL_ENDIF
		PL_PSS	$752e,_cheaton,2	; cheat set
		PL_PSS	$10216,_cheaton,2	; cheat code entered
		PL_PS	$102c0,_nameinit		; enter name for highscore
		PL_PS	$103a4,_namekey
		PL_PS	$10304,_savecd32
		PL_END

; start of entering the highscore name, forget old key presses

_nameinit	clr.l	(a4)+			; original
		clr.l	(a4)+			; original
		clr.l	(a4)+			; original
		move.l	a0,-(sp)
		lea	(_key,pc),a0
		clr.b	(a0)
		move.l	(sp)+,a0
		rts

; called each vbi while entering the highscore name, the original supports only
; the joypad, handle the last key pressed using the routines for the joypad
; IN:	d0 = joypad state
;	a6 = custom

_namekey	and.l	#$00fe000f,d0		; original
		movem.l	d0-a6,-(sp)
		lea	(_key,pc),a0
		moveq	#0,d0
		move.b	(a0),d0
		beq	.end
		clr.b	(a0)
		move.l	(_menubase,pc),a3
		add.l	#$10000,a3
		cmp.b	#$41,d0			; Backspace
		beq	.back
		cmp.b	#$43,d0			; Enter
		beq	.done
		cmp.b	#$44,d0			; Return
		beq	.done
		cmp.b	#$4e,d0			; cursor right
		beq	.right
		cmp.b	#$4f,d0			; cursor left
		beq	.left
		move.l	(_keytrans,pc),a0
		move.b	(a0,d0.w),d1		; rawkey -> ascii
		cmp.b	#"a",d1
		blo	.search
		cmp.b	#"z",d1
		bhi	.search
		sub.b	#"a"-"A",d1
.search		moveq	#0,d0			; index of the empty character
		cmp.b	#" ",d1
		beq	.found
		lea	($4ed,a3),a0		; possible characters
		moveq	#1,d0
.next		cmp.b	(a0)+,d1
		beq	.found
		addq.w	#1,d0
		cmp.w	#40,d0
		bne	.next
		bra	.end
.found		cmp.w	#$ac,($606,a3)		; name complete?
		beq	.end
		movem.l	d1/a3,-(sp)
		jsr	($49e,a3)		; set character
		movem.l	(sp)+,d1/a3
		move.l	($608,a3),a0
		move.b	d1,(a0)			; the original stores 0 instead of space
.right		jsr	($3f2,a3)		; next position
		bra	.end
.left		jsr	($416,a3)		; previous position
		bra	.end
.back		jsr	($43a,a3)		; clear and previous position
		bra	.end
.done		jsr	($3ea,a3)		; finished
.end		movem.l	(sp)+,d0-a6
		rts

; shop has been loaded, it gets loaded each time

_shop		lea	(_pl_shop,pc),a1
		bra	_relocpatch

; outro has been loaded

_outro		lea	(_pl_outro,pc),a1

; relocate and patch an executable
; IN:	a0 = executable
;	a1 = patch list

_relocpatch	movem.l	a0-a1,-(sp)
		move.l	(_base,pc),a1
		jsr	(-$bb4,a1)		; original
		movem.l	(sp)+,a0-a1
		exg	a0,a1
		move.l	(_resload,pc),a2
		jmp	(resload_Patch,a2)

_pl_shop	PL_START
	PL_IFC1X	3
		PL_NOP	$830,4			; power required by the new part
		PL_NOP	$9ce,4			; power required by the installed parts
	PL_ENDIF
		PL_END

; the original can only be left with the play button of the joypad, a joystick
; doesn't have it, therefore accept fire/red too

_pl_outro	PL_START
		PL_L	$462,$00420000		; JPF_BUTTON_RED|JPF_BUTTON_PLAY
		PL_END

; parts available in the shop at game start, depends on the start level
; IN:	d0 = start level 0-4
;	d1 = start level 0-4
; OUT:	d0 = start level 1-5
;	d1 = amount of parts - 1, 0 = none
;	flags = d1

_parts		addq.w	#1,d0			; original
		add.w	d1,d1			; original
		move.l	(_base,pc),a0
		add.l	#$eb86,a0
		move.w	(a0,d1.w),d1		; original
	;the original unlocks the second ship if starting in level 3 or later, but
	;then overwrites that using its table of initial values
		add.l	#$1118a-$eb86,a0
		move.w	#$8000,(a0)		; second ship locked
		cmp.w	#3,d0
		blo	.locked
		move.w	#$c000,(a0)		; second ship available
.locked
		btst	#4,(_custom1+3,pc)
		beq	.end
		moveq	#22-1,d1		; all, usually they must be collected
.end		tst.w	d1
		rts

; set the game variables on the first call of the menu

_cheats		lea	(_cheatsdone,pc),a0
		tst.b	(a0)
		bne	.end
		st	(a0)
		move.l	(_base,pc),a1
		moveq	#%11000,d0		; shop cheats
		and.l	(_custom1,pc),d0
		beq	.noshop
		lea	(_cheatused,pc),a0
		st	(a0)
.noshop		moveq	#4,d1			; highest valid value
		move.l	(_custom2,pc),d0
		cmp.l	d1,d0
		bhi	.nolives
		move.w	d0,($1d8e,a1)		; 3,5,7,9,unlimited
.nolives	move.l	(_custom3,pc),d0
		cmp.l	d1,d0
		bhi	.nolevel
		move.w	d0,($1d90,a1)		; level 1-5
.nolevel	btst	#1,(_custom1+3,pc)
		beq	.nocoll
		move.w	#1,($1d92,a1)		; collision off
.nocoll		move.l	(_custom4,pc),d0	; normal,hard,arcade,easy
		cmp.l	d1,d0
		bhs	.end
		addq.w	#1,d0
		and.w	#3,d0
		move.w	d0,($1d94,a1)		; 0=easy,1=normal,2=hard,3=arcade
.end		rts

; the menu enables its cheat page, either because one of the cheats is set (also
; via Custom) or the cheat code has been entered
; the flag stays set until quit because the highscore table in memory may
; contain scores reached with cheats

_cheaton	move.l	a0,-(sp)
		move.l	(_menubase,pc),a0
		move.w	#1,($7cdc,a0)		; original
		lea	(_cheatused,pc),a0
		st	(a0)
		move.l	(sp)+,a0
		rts

_PL_Boot
	PL_START
	PL_W	$510,$4e71	;Waits forever loading otherwise
	PL_END

;======================================================================

instal_touche:
	move.w	#$7fff,$dff09a
	move.w	#$7fff,$dff09c
	LEA	touchecd32(PC),A0
	MOVE.L	A0,$68
	LEA	$BFE001,A1
	MOVE.B	#$88,$D00(A1)
	TST.B	$D00(A1)
	AND.B	#$BF,$E00(A1)
	MOVE.W	#8,$DFF09C

	
	MOVE.W	#$E01c,$DFF09A
	MOVE.W	#$87e0,$DFF09C
	RTS

touchecd32:
	MOVEM.l	D0/D1/A1,-(SP)
	LEA	$BFE001,A1
	BTST	#3,$D00(A1)
	BEQ.S	fintouchecd32
	MOVE.B	$C00(A1),D0
	CLR.B	$C00(A1)
	OR.B	#$40,$E00(A1)
	NOT.B	D0
	ROR.B	#1,D0

	move.l	good(pc),d1
	beq 	_pasencorecd32

	tst.b	d0
	bmi	.up
	lea	(_key,pc),a1
	move.b	d0,(a1)	; for the highscore name
.up

	cmp.b	#$5f,d0
	bne 	pas_helpcd32
	move.w	#$f0,$dff180
	move.w	#$f0,$dff180
	move.w	#$f0,$dff180
	move.w	#$0,$dff180
	move.l	(_base,pc),a1
	move.b	#1,($1f51,a1)	; skip level
pas_helpcd32
	cmp.b	#$46,d0
	bne 	pas_delcd32
	move.w	#$f0,$dff180
	move.w	#$f0,$dff180
	move.w	#$f0,$dff180
	move.w	#$0,$dff180
	move.l	(_base,pc),a1
	move.b	#1,($1f51,a1)	; skip level
pas_delcd32

_pasencorecd32:

	MOVEQ	#2,D1
w2:
	MOVE.B	$DFF006,D0
w1:
	CMP.B	$DFF006,D0
	BEQ.S	w1
	DBRA	D1,w2
	LEA	$BFE001,A1
	AND.B	#$BF,$E00(A1)
fintouchecd32:
	MOVE.W	#8,$DFF09C
	MOVEM.l	(SP)+,D0/D1/A1
	RTE


; load highscores, if there is no file the original table of the game is used
; IN:	a1 = highscore table

_loadcd32	movem.l	d0-d1/a0-a3,-(sp)
		move.l	a1,a3
		lea	(save_game_name,pc),a0
		move.l	(_resload,pc),a2
		jsr	(resload_GetFileSize,a2)
		tst.l	d0
		beq	.end
		move.l	#$80,d0
		moveq	#0,d1
		lea	(save_game_name,pc),a0
		move.l	a3,a1
		jsr	(resload_LoadFileOffset,a2)
.end		movem.l	(sp)+,d0-d1/a0-a3
		rts

_savecd32
	move.l	(_menubase,pc),a1
	move.l	($7734,a1),a1	; original, save high score in mem
	movem.l	d0-d7/a0-a6,-(a7)
	move.b	(_cheatused,pc),d0
	bne	.end
	move.l	a0,a1
	lea	save_game_name(pc),a0
	move.l	#$80,d0
	move.l	(_resload,pc),a2
	jsr 	(resload_SaveFile,a2)
.end
	movem.l	(a7)+,d0-d7/a0-a6
	rts

;============================================================================

	CNOP 0,4
_tag		dc.l	WHDLTAG_CUSTOM1_GET
_custom1	dc.l	0
		dc.l	WHDLTAG_CUSTOM2_GET
_custom2	dc.l	0
		dc.l	WHDLTAG_CUSTOM3_GET
_custom3	dc.l	0
		dc.l	WHDLTAG_CUSTOM4_GET
_custom4	dc.l	0
		dc.l	WHDLTAG_KEYTRANS_GET
; uninitialized data, must be at the end, cleared on load
_keytrans	dx.l	2
_base		dx.l	1			; base address of the game
_menubase	dx.l	1			; base address of the menu
good		dx.l	1			; set if the menu has been loaded
_weaponbuf	dx.b	WEAPON1+WEAPON2+WEAPON3	; code for the installed ship parts
_cheatsdone	dx.b	1
_cheatused	dx.b	1			; if set highscores are not saved
_key		dx.b	1			; last key pressed (rawkey)

;============================================================================

        END
