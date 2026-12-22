;_Flash1
;_Flash2
;_Flash3
;*---------------------------------------------------------------------------
;  :Modul.      kick31.asm
;  :Contents.   kickstart 3.1 booter
;  :Author.     Wepl
;  :Version.    $Id: kick31.asm 1.2 2003/04/06 20:30:52 wepl Exp $
;  :History.    04.03.03 started
;               22.06.03 rework for whdload v16
;  :Requires.   kick31.s
;  :Copyright.  Public Domain
;  :Language.   68000 Assembler
;  :Translator. Barfly V2.9
;  :To Do.
;---------------------------------------------------------------------------*

        INCDIR  Includes:
        INCLUDE whdload.i
        INCLUDE whdmacros.i
        INCLUDE lvo/dos.i

        IFD BARFLY
        OUTPUT  "DisposableHeroCD32.Slave"
        BOPT    O+                              ;enable optimizing
        BOPT    OG+                             ;enable optimizing
        BOPT    ODd-                            ;disable mul optimizing
        BOPT    ODe-                            ;disable mul optimizing
        BOPT    w4-                             ;disable 64k warnings
        BOPT    wo-                             ;disable optimize warnings
        SUPER
        ENDC

;  ============================================================================

CHIPMEMSIZE     = $100000*2  ; 178000
FASTMEMSIZE     = $80000*0   ; 0
NUMDRIVES       = 1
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
;INIT_GADTOOLS
;INIT_MATHFFP
;HRTMON
;IOCACHE        = 1024
;MEMFREE        = $200
;NEEDFPU
;POINTERTICKS   = 1
;STACKSIZE      = 6000
;TRDCHANGEDISK
;SETPATCH
;============================================================================

slv_Version     = 17
slv_Flags       = WHDLF_NoError|WHDLF_Examine|WHDLF_EmulTrap|WHDLF_NoKbd
slv_keyexit     = $59   ;F10

;============================================================================
DUMMY_CD_DEVICE = 1
;USE_DISK_LOWLEVEL_LIB
;USE_DISK_NONVOLATILE_LIB
QUIT_AFTER_PROGRAM_EXIT
        INCDIR 	sources:		; normal both incdir needed not working with new version
        INCDIR 	sources:whdload/	; new version not working 18.5
        INCDIR 	sources:whdload/jotd/	; new version not working 18.5
	

	INCLUDE	kick31cd32.s		; new version

;============================================================================

        IFD BARFLY
        IFND    .passchk
        DOSCMD  "WDate  >T:date"
.passchk
        ENDC
        ENDC

slv_CurrentDir          dc.b    "data",0
slv_name                dc.b    "Disposable Hero CD32",0
slv_copy                dc.b    "1994 Gremlin/Euphoria",0
slv_info                dc.b    "Coded by CFou! using Wepl's KickEmul",10
                dc.b    "Version 1.7 "
        IFD BARFLY
                INCBIN  "T:date"
        ENDC
                dc.b    0
	IFGE slv_Version-17
slv_config	;dc.b	"C1:X:HELP key to skip level:0;"
		;dc.b	"C1:X:One shot to kill monster (Arcade):1;"
		;dc.b	"C2:L:Language:Italian,French,English;"
		;dc.b	"C3:X:Skip intro:0;"
		dc.b 	"BW;"
		dc.b 0
	ENDC
        EVEN

;============================================================================
; entry before any diskaccess is performed, no dos.library available

        IFD BOOTEARLY

_bootearly      blitz
                rts

        ENDC

;============================================================================
; bootblock from "Disk.1" has been loaded, no dos.library available

        IFD BOOTBLOCK

; A0 = buffer (1024 bytes)
; A1 = ioreq
; A6 = execbase

_bootblock      blitz
                jmp     (12,a4)

        ENDC



                                            

;============================================================================
; like a program from "startup-sequence" executed, full dos process,
; HDINIT is required

; the following example is extensive because it saves all registers and
;   restores them before executing the program, the reason for this that some
;   programs (e.g. MANX Aztec-C) require specific registers properly setup on
;   calling
; in most cases a simpler routine is sufficient :-)

        IFD BOOTDOS

_bootdos      
;        clr.l   $0.W

        move.l  (_resload),a2           ;A2 = resload


        ;get tags
                lea     (_tag,pc),a0
                jsr     (resload_Control,a2)
        
;        ;enable cache
;                move.l  #WCPUF_Base_NC|WCPUF_Exp_CB|WCPUF_Slave_CB|WCPUF_IC|WCPUF_DC|WCPUF_BC|WCPUF_SS|WCPUF_SB,d0
;                move.l  #WCPUF_All,d1
;                jsr     (resload_SetCPU,a2)

	IFD _Flash1
.t	move.w	#$f,$dff180
	btst	#6,$bfe001
	bne	.t
	ENDC
                                         


        ;open doslib
                lea     (_dosname,pc),a1
                move.l  (4),a6
                jsr     (_LVOOldOpenLibrary,a6)
                lea     (_dosbase,pc),a0
                move.l  d0,(a0)
                move.l  d0,a6                   ;A6 = dosbase



       ; patch some functions
                move.w #$4ef9,d0
                move.w  D0,_LVOOpen(a6)
                pea     Open(pc)

                move.w	d0,$80
		move.l  _LVOOpen+2(a6),$80+2		; save

                move.l  (A7)+,_LVOOpen+2(a6)
		bsr	_FlushCache



       ;assigns
;               lea     (_disk0,pc),a0
;               sub.l   a1,a1
;               lea     (_disk0b,pc),a1
;               bsr     _dos_assign

                bsr _patch_cd32_libs

.main
                lea     _program1(pc),a0        ; "boot"
                lea     _args(pc),a1
                moveq   #_args_end-_args,d0
                lea 	_patch_main(pc),a5
                bsr     _load_exe


        IFD QUIT_AFTER_PROGRAM_EXIT
                pea     TDREASON_OK
                move.l  (_resload,pc),a2
                jmp     (resload_Abort,a2)
        ELSE
                rts
        ENDC

                rts
_quit
	       pea     TDREASON_OK
               move.l  (_resload,pc),a2
               jmp     (resload_Abort,a2)



; < a0: program name
; < a1: arguments
; < d0: argument string length
; < a5: patch routine (0 if no patch routine)

_load_exe:
        movem.l d0-a6,-(a7)
        move.l  d0,d2
        move.l  a0,a3
        move.l  a1,a4
        move.l  a0,d1
        jsr     (_LVOLoadSeg,a6)
        move.l  d0,d7                   ;D7 = segment
        beq     .end                    ;file not found

        ;patch here
        cmp.l   #0,A5
        beq.b   .skip
        movem.l d2/d7/a4,-(a7)
        jsr     (a5)
        movem.l (a7)+,d2/d7/a4
.skip
        ;call
        move.l  d7,a1
        add.l   a1,a1
        add.l   a1,a1

        move.l  a4,a0
        move.l  ($44,a7),d0             ;stacksize
        sub.l   #5*4,d0                 ;required for MANX stack check
        movem.l d0/d7/a2/a6,-(a7)
        move.l  d2,d0                   ; argument string length
;-----
        jsr     (4,a1)
;-----
        movem.l (a7)+,d1/d7/a2/a6



        ;remove exe
        move.l  d7,d1
        jsr     (_LVOUnLoadSeg,a6)

        movem.l (a7)+,d0-a6
        rts
                

.end
        move.l  a3,-(a7)
        pea     205                     ; file not found
        pea     TDREASON_DOSREAD
        move.l  (_resload,pc),-(a7)
        add.l   #resload_Abort,(a7)
        rts     



_pl_program     PL_START
                PL_END

_disk0          dc.b    "Unregistred",0
_disk0b         dc.b    0
_program0	dc.b    "benefactor",0
_program1	dc.b    "boot",0
		even

_args           dc.b    10
_args_end       dc.b    0
 
          even
_saveregs       ds.l    11
_saverts        dc.l    0
;_dosbase        dc.l    0



        ENDC




;============================================================================
; callback/hook which gets executed after each successful call to dos.LoadSeg
; can also be used inspead of _bootdos, requires the presence of
; "startup-sequence"

; the following example uses a parameter table to patch different executables
; after they get loaded

        IFD CBDOSLOADSEG

; D0 = BSTR name of the loaded program as BCPL string
; D1 = BPTR segment list of the loaded program as BCPL pointer

_cb_dosLoadSeg  lsl.l   #2,d0           ;-> APTR
                move.l  d0,a0
                moveq   #0,d0
                move.b  (a0)+,d0        ;D0 = name length
        ;remove leading path
                move.l  a0,a1
                move.l  d0,d2
.2              move.b  (a1)+,d3
                subq.l  #1,d2
                cmp.b   #":",d3
                beq     .1
                cmp.b   #"/",d3
                beq     .1
                tst.l   d2
                bne     .2
                bra     .3
.1              move.l  a1,a0           ;A0 = name
                move.l  d2,d0           ;D0 = name length
                bra     .2
.3      ;get hunk length sum
                move.l  d1,a1           ;D1 = segment
                moveq   #0,d2
.add            add.l   a1,a1
                add.l   a1,a1
                add.l   (-4,a1),d2      ;D2 = hunks length
                subq.l  #8,d2           ;hunk header
                move.l  (a1),a1
                move.l  a1,d7
                bne     .add
        ;search patch
                lea     (.patch,pc),a1
.next           move.l  (a1)+,d3
                movem.w (a1)+,d4-d5
                beq     .end
                cmp.l   d2,d3           ;length match?
                bne     .next
        ;compare name
                lea     (.patch,pc,d4.w),a2
                move.l  a0,a3
                move.l  d0,d6
.cmp            move.b  (a3)+,d7
                cmp.b   #"a",d7
                blo     .l
                cmp.b   #"z",d7
                bhi     .l
                sub.b   #$20,d7
.l              cmp.b   (a2)+,d7
                bne     .next
                subq.l  #1,d6
                bne     .cmp
                tst.b   (a2)
                bne     .next
        ;patch
                lea     (.patch,pc,d5.w),a0
                move.l  d1,a1
                move.l  (_resload,pc),a2
                jsr     (resload_PatchSeg,a2)
        ;end
.end
        IFD DEBUG
        ;set debug
                clr.l   -(a7)
                move.l  d1,-(a7)
                pea     WHDLTAG_DBGSEG_SET
                move.l  a7,a0
                move.l  (_resload,pc),a2
                jsr     (resload_Control,a2)
                add.w   #12,a7
        ENDC
                rts

PATCH   MACRO
                dc.l    \1              ;cumulated size of hunks (not filesize!)
                dc.w    \2-.patch       ;name
                dc.w    \3-.patch       ;patch list
        ENDM

.patch          PATCH   2516,.n_run,_p_run2568
                dc.l    0

        ;all upper case!
.n_run          dc.b    "RUN",0
        EVEN

_p_run2568      PL_START
        ;       PL_P    0,.1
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
                move.l  a0,a2
.1              tst.b   (a2)+
                bne     .1
                lea     (.name,pc),a3
                move.l  a3,a4
.2              tst.b   (a4)+
                bne     .2
                sub.l   a4,a2
                add.l   a3,a2           ;first char to check
.4              move.b  (a2)+,d2
                cmp.b   #"A",d2
                blo     .3
                cmp.b   #"Z",d2
                bhi     .3
                add.b   #$20,d2
.3              cmp.b   (a3)+,d2
                bne     .no
                tst.b   d2
                bne     .4

        ;check position
                move.l  d0,d2
                add.l   d1,d2
                lea     (.data,pc),a2
                moveq   #0,d3
.next           movem.w (a2)+,d3-d4
                tst.w   d3
                beq     .no
                cmp.l   d1,d3
                blo     .next
                cmp.l   d2,d3
                bhs     .next
                sub.l   d1,d3
                move.b  d4,(a1,d3.l)
                bra     .next

.no             rts

.name           dc.b    "tables01",0    ;lower case!
        EVEN
        ;offset, new data
.data           dc.w    $4278,$c        ;original = 0b
                dc.w    $45b4,$c        ;original = 0b
                dc.w    0

        ENDC


;======================================================================
_keyboard1
	move.b	$bfec01,d0
	movem.l d0,-(a7)
	not.b	d0
	ror 	#1,d0
	bsr 	_cb_keyboard
	movem.l	(a7)+,d0
	rts

_cb_keyboard
	cmp.B	_keyexit(pc),d0
	beq	_exit

	cmp.B	#$58,d0
	bne	.no
	move.w 	#$f0,$dff180
	move.w 	#$f0,$dff180
	move.w 	#$f0,$dff180
	move.w 	#$f0,$dff180
	move.w 	#$f0,$dff180
	move.w 	#$f0,$dff180
	move.w 	#$f0,$dff180
	move.w 	#$f0,$dff180
	move.w 	#$f0,$dff180
	move.w 	#$f0,$dff180
	move.w 	#$f0,$dff180
	move.w 	#$f0,$dff180
	move.w 	#$f0,$dff180
	move.w 	#$f0,$dff180
	move.w 	#$f0,$dff180
	move.w 	#$0,$dff180
.no
	cmp.B	#$5f,d0
	bne	.noH
	move.w 	#$f,$dff180
	move.w 	#$f,$dff180
	move.w 	#$f,$dff180
	move.w 	#$f,$dff180
	move.w 	#$f,$dff180
	move.w 	#$f,$dff180
	move.w 	#$f,$dff180
	move.w 	#$f,$dff180
	move.w 	#$f,$dff180
	move.w 	#$f,$dff180
	move.w 	#$f,$dff180
	move.w 	#$f,$dff180
	move.w 	#$f,$dff180
	move.w 	#$f,$dff180
	move.w 	#$f,$dff180
	move.w 	#$0,$dff180
.noH
	rts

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
_FlushCache
		movem.l	d0-d1/a0-a2,-(a7)
		move.l	_resload(pc),a2
		jsr	resload_FlushCache(a2)
		movem.l	(sp)+,d0-d1/a0-a2
		rts
;======================================================================

_patch_main
	movem.l d0-a6,-(a7)
        ;call
        move.l  d7,a1
        add.l   a1,a1
        add.l   a1,a1
	add.l	#4,a1
	
	move.l	a1,a5

	IFD _Flash2
.t	move.w	#$f0,$dff180
	btst	#6,$bfe001
	bne	.t

	ENDC

	lea	_PL_Boot(pc),a0	;Patch boot
	move.l	_resload(pc),a2
	jsr	resload_Patch(a2)

	move.l	a5,a1
	sub.l	a0,a0	;No command line
	moveq	#0,d0;

	move.w	#$83d0,$dff096	;Turn on DMA

	move.l	a5,a0
	add.l	#$13872-$13808,a0
	patch	0(a0),modif
	bsr 	instal_touche

	bsr	_FlushCache
	movem.l (a7)+,d0-a6
	rts

modif:
	add.l	#$50000,(a7)
	move.l	(a7),a1
	movem.l	a0-a1,-(a7)
	move.l	a1,a0
	add.l	#$6180,a0
	patch	0(a0),modif1
	bsr	_FlushCache
	movem.l	(a7)+,a0-a1
	rts

modif1:
	move.l	a0,a1
	add.l	a0,a2
	move.l	a1,-(a7)
	move.l	a2,a1
	add.l	#$36734-$2cc00,a1
	bsr 	_loadcd32
	move.l	(a7)+,a1

	movem.l	a0-a1,-(a7)
	lea	adrtmp(pc),a0
	move.l	a2,(a0)

	move.l	a2,a1
	add.l	#$2e73a-$2cc00,a1
	patchs	0(a1),modif2
	bsr	_FlushCache
	movem.l	(a7)+,a0-a1
	jmp 	(a2)

adrtmp	dc.l	0

modif2:
	movem.l	d0/a0-a1,-(a7)
	move.l	adrtmp(pc),a1
	add.l	#$2ea74-$2cc00,a1
	lea	modif3(pc),a0
	move.l	2(a0),d0
	bne 	.dejafait
	move.l	2(a1),2(a0)	; save relocate routine adr
	move.l	a0,2(a1)	; replace
.dejafait
	bsr	_FlushCache
	movem.l	(a7)+,d0/a0-a1
	lea	$dff000,a6
	rts


modif3
	dc.w	$4eb9,0,0
	nop
	nop
	nop
	movem.l	a0-a1,-(a7)
	cmp.l	#$a7734,$b0304+2
	bne 	.pashs2
	patchs	$b0304,_savecd32
	lea	good(pc),a0
	move.l	#$1,(a0)
	bsr 	instal_touche
	bsr	_FlushCache
.pashs2
	movem.l	(a7)+,a0-a1
	rts

_PL_Boot
	PL_START
	PL_W	$510,$4e71	;Waits forever loading otherwise
	PL_END
	;======================================================================

;_resload	dc.l	0	;address of resident loader
;_DosBase
	dc.l	0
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
good:
	dc.l	0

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

	cmp.b	#$5f,d0
	bne 	pas_helpcd32
	move.w	#$f0,$dff180
	move.w	#$f0,$dff180
	move.w	#$f0,$dff180
	move.w	#$0,$dff180
	move.b	#1,$21f51	; cheat menu
pas_helpcd32
	cmp.b	#$46,d0
	bne 	pas_delcd32
	move.w	#$f0,$dff180
	move.w	#$f0,$dff180
	move.w	#$f0,$dff180
	move.w	#$0,$dff180
	move.b	#1,$21f51	; cheat menu
pas_delcd32

	cmp.b	#$51,d0
	bne 	pas_f2cd32
	move.w	#$f0,$dff180
	move.w	#$f0,$dff180
	move.w	#$f0,$dff180
	move.w	#$0,$dff180
	move.w	#1,$a7cdc	; skip level
pas_f2cd32

	cmp.b	#$50,d0
	bne 	pas_f1cd32
	move.w	#$f0,$dff180
	move.w	#$f0,$dff180
	move.w	#$f0,$dff180
	move.w	#$0,$dff180
	add.b	#1,$21f35	; add live
pas_f1cd32

	cmp.b	#$58,d0
	bne 	pas_f9cd32
	move.w	#$f0,$dff180
	move.w	#$f0,$dff180
	move.w	#$f0,$dff180
	move.w	#$0,$dff180
pas_f9cd32

	cmp.b	#$44,d0
	bne 	pas_retcd32
	move.w	#$f0,$dff180
	move.w	#$f0,$dff180
	move.w	#$f0,$dff180
	move.w	#$0,$dff180
	move.w	#1,$b039c	; return to quit high score
pas_retcd32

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


_loadcd32
	movem.l	d0-d7/a0-a6,-(a7)
 
	lea	save_game_name(pc),a0
;	lea	fastmem+$b230,a1
	clr.l	d1
	move.l	#$80,d0
	move.l	(_resload,pc),a2
	jsr 	(resload_LoadFileOffset,a2)

	movem.l	(a7)+,d0-d7/a0-a6
	rts

_savecd32
	move.l	$a7734,a1	; save high score in mem
	movem.l	d0-d7/a0-a6,-(a7)
	move.l	a0,a1
	lea	save_game_name(pc),a0
;	lea	fastmem+$b230,a1
	clr.l	d1
	move.l	#$80,d0
	move.l	(_resload,pc),a2
	jsr 	(resload_SaveFileOffset,a2)

	movem.l	(a7)+,d0-d7/a0-a6
	rts

save_game_name		dc.b	'DisposableHero.save',0
			even		


Open:
	movem.l	a0,-(a7)
	move.l	d1,a0
	IFD _Flash3
.t	move.w	#$f,$dff180
	btst	#6,$bfe001
	bne	.t
	ENDC

	cmp.b	#'L',$f(a0)		; wait file 'LEVELS'
	bne	.skip
	cmp.b	#'E',$10(a0)		; wait file 
	bne	.skip
	cmp.b	#'V',$11(a0)		; wait file 
	bne	.skip
	cmp.b	#'2',$14(a0)		; wait file 
	beq	.ok
	cmp.b	#'3',$14(a0)		; wait file 
	beq	.ok
	cmp.b	#'4',$14(a0)		; wait file 
	beq	.ok
	cmp.b	#'5',$14(a0)		; wait file 
	beq	.ok
	bra	.skip
.ok
	bsr	.WB
 ;    	bsr 	.wait
.skip
	movem.l	(a7)+,a0
	jmp 	$80

.WB
	move.l	_ButtonWait(PC),d0
	TST.L	d0
	BEQ.S	.go

.waitB
	BTST	#6,$BFE001
	beq	.go
	BTST	#7,$BFE001
	BNE.S	.waitB
.go	
	rts

.wait2
  	movem.l	 d0-a6,-(a7)
  	move.l 	#$160,d0
  	bra 	.enc
.wait
  	movem.l	 d0-a6,-(a7)
  	move.l 	#$160*14,d0
.enc
 	bsr	waitvbl
 	move.w	d0,$dff180
 	dbf 	d0,.enc
 	movem.l	(a7)+,d0-a6
  	rts
                      
;------------------
waitvbl:
_DelayVBL_NTSC
	movem.l d0,-(a7)
;	move.w #$90,$dff180
.wait	move.l	$dff004,d0
	and.l	#$1ff00,d0
	cmp.l	#262<<8,d0
	bne .wait
	movem.l	(a7)+,d0
;	move.w #$000,$dff180
	rts


_DelayVBL_PAL
;	move.w #$90,$dff180
	movem.l d0,-(a7)
.wait	move.l	$dff004,d0
	and.l	#$1ff00,d0
	cmp.l	#303<<8,d0
	bne .wait
	movem.l	(a7)+,d0
;	move.w #$000,$dff180
	rts


_tag
;		dc.l	WHDLTAG_CUSTOM1_GET
;_custom1	dc.l	0
;		dc.l	WHDLTAG_CUSTOM2_GET
;_custom2	dc.l	0
;		dc.l	WHDLTAG_CUSTOM3_GET
;_custom3	dc.l	0
;		dc.l	WHDLTAG_CUSTOM4_GET
;_custom4	dc.l	0
;		dc.l	WHDLTAG_CUSTOM5_GET
;_custom5	dc.l	0
		dc.l	WHDLTAG_BUTTONWAIT_GET
_ButtonWait	dc.l	0
		dc.l	0
;==========================================


;============================================================================

        END
