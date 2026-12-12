;*---------------------------------------------------------------------------
;  :Module.	amiblaster.s
;  :Contents.	Amiblaster CP driver for the WHDLoad audio plugin WHDLoad.Audio
;  :Author.	Claude & GT76
;  :History.	07.12.26 created
;		07.12.26 level 3/6 hook (personal build): the plugin chains itself
;			 into the level 3 and level 6 vectors of the WHDLoad VBR
;			 table, the card interrupt (INT6) is enabled while playing
;		07.12.26 the VBR table of WHDLoad is write protected and WHDLoad
;			 checks the VBR on resload calls: the entries are written
;			 with the MMU briefly disabled (68060 only)
;		07.12.26 68020/68030/68040 support for the vector hook
;  :Copyright.	Public Domain
;  :Language.	68000 Assembler
;  :Translator.	Barfly, Vasm
;---------------------------------------------------------------------------*
; included by WHDLoad.Audio.asm, the variables are located at _vars which has
; a size of VARS_SIZEOF, the VS1063a patches are shared with the AmiGUS
; driver (amigus_patches)

;############################################################################
; Amiblaster CP (Matthias Hampel)
; clockport card with an Efinix FPGA and a VS1063a codec, A1200 clockport
; at $d80001 (other slots $d84001..$d9c001), registers at base+n*4
; - serial id: 16 reads of register $28, MSB first, bit 3 = $aaaa,
;   bit 4 = "MH", bit 5 = "AB", each read advances the stream, the stream
;   must be left aligned because mhiamiblaster.library expects that too
; - writing $4d to $28 is required before the SCI path works
; - SCI write: $00 = low byte, $04 = high byte, $0c = register, then wait
;   until $10 is 0; SCI read: $08 = register, wait, high $04, low $00
; - stream fifo (6144 words): first stream byte to $18, second to $14
;   (the write to $14 commits the word)
; - $1c control: $80 = VS1063 reset, $20 = play (fifo -> codec), $40 = card
;   interrupt enable; read bit 0 = fifo below threshold ("wants data")
; - $20: write 1 = flush fifo; $24 does NOT show the fill level
; the card signals "wants data" only via INT6, but WHDLoad calls the plugin
; on level 2 interrupts only; this build therefore chains itself into the
; level 3 (VBlank/Copper/Blitter) and level 6 (CIA-B/EXTER) vectors of the
; VBR table set up by WHDLoad (vbr+$6c, vbr+$78), it feeds the fifo there and
; then jumps to the previous vector, the card interrupt is enabled while a
; stream is fed and the vectors are hooked; the level 2 path stays as before
; this is not part of the official plugin interface (personal use only)
; the VS1063 AD mixer stays enabled so that Paula sound fed into the line
; input of the card remains audible while a track plays
;############################################################################

ABL_FIRST		= $d80001	;first clockport slot
ABL_LAST		= $d9c001	;last clockport slot
ABL_STEP		= $4000

ABR_LO			= $00		;SCI data low byte
ABR_HI			= $04		;SCI data high byte
ABR_SCIRD		= $08		;write register number -> SCI read
ABR_SCIWR		= $0c		;write register number -> SCI write
ABR_BUSY		= $10		;<>0 while SCI transfer runs
ABR_FIFOL		= $14		;fifo, 2nd stream byte (commits word)
ABR_FIFOH		= $18		;fifo, 1st stream byte
ABR_CTRL		= $1c		;control/status
ABR_FLUSH		= $20		;write 1 = flush fifo
ABR_CFG			= $24		;written 2 by mhiamiblaster on clockport
ABR_SIG			= $28		;serial id stream

ABC_RESET		= $80
ABC_PLAY		= $20
ABC_IRQ			= $40		;card interrupt enable
ABCB_WANT		= 0		;fifo wants data

ABL_FIFO_WORDS		= 6144
ABL_CHUNK		= 256		;words written while ABCB_WANT is set
ABL_IRQMAX		= 2048		;max words per level 2 interrupt
ABL_ENDFILLBYTES	= 12288		;end fill bytes after stream (FLAC requires 12288)
ABL_CANCELFILL		= 2052		;end fill bytes before SM_CANCEL
ABL_CANCELBLOCKS	= 2048/32	;max 32 byte blocks until SM_CANCEL is cleared
ABL_CANCELPOLL		= 400		;SCI_MODE reads after each block
ABL_SCITIMEOUT		= 20000

	;VS1063 SCI registers and memory (as mhiamiblaster.library 1.6)
ABS_MODE		= 0
ABS_STATUS		= 1
ABS_CLOCKF		= 3
ABS_WRAM		= 6
ABS_WRAMADDR		= 7
ABS_HDAT0		= 8
ABS_HDAT1		= 9
ABS_VOL			= $b
ABS_AICTRL1		= $d
ABS_AICTRL2		= $e
ABM_PLAY		= $4802		;SM_CLK_RANGE|SM_SDINEW|SM_LAYER12
ABM_RESET		= $4806		;... |SM_RESET
ABM_CANCEL		= $0008
ABW_CONFIG1		= $1e03
ABW_ENDFILL		= $1e06
ABW_PLAYMODE		= $1e09		;bit 3 = AD mixer (line in -> output)
ABW_MIXER		= $1e0e
ABL_HDAT1_FLAC		= $664c		;"fL"

	;state
ABST_IDLE		= 0		;not playing
ABST_PLAY		= 1		;audio data are fed
ABST_ENDFILL		= 2		;end fill bytes are fed
ABST_FINISHED		= 3		;everything fed

	;cpu (for writing the write protected VBR table of WHDLoad)
ABCPU_020		= 0
ABCPU_030		= 1
ABCPU_040		= 2
ABCPU_060		= 3

	STRUCTURE	AmiblasterVars,0
		APTR	abv_base		;card base ($d8x001)
		APTR	abv_start		;audio data start
		APTR	abv_end			;audio data end
		APTR	abv_ptr			;actual position
		ULONG	abv_endcnt		;remaining end fill words
		ULONG	abv_flags		;WHDLAUDF_*
		UWORD	abv_state		;ABST_*
		UWORD	abv_volume		;SCI_VOL value
		UWORD	abv_endfill		;end fill word
		UWORD	abv_cfmt		;format (HDAT1) of the stream being canceled
		UWORD	abv_cdvol		;base volume 0..100 % from ENV:Amiblaster/CDVolume
		STRUCT	abv_mem,(3+1)*4		;memory list for WHDLoad
	;statistics, traced on exit
		ULONG	abv_plays		;calls of amiblaster_play
		ULONG	abv_irqs		;level 2 interrupts
		ULONG	abv_feeds		;interrupts which have written data
		ULONG	abv_capped		;interrupts which stopped at ABL_IRQMAX
		ULONG	abv_words		;words written into the fifo
		ULONG	abv_cancels		;successful cancels
		ULONG	abv_resets		;codec resets after failed cancel
		ULONG	abv_lev3		;level 3 interrupts while feeding
		ULONG	abv_lev6		;level 6 interrupts while feeding
		ULONG	abv_hooks		;vector (re)installations
	;level 3/6 hook
		APTR	abv_old3		;previous level 3 vector
		APTR	abv_old6		;previous level 6 vector
		UBYTE	abv_hooked		;<>0 vectors installed
		UBYTE	abv_irqon		;<>0 card interrupt enabled
		UBYTE	abv_pending		;<>0 WAUDIRQF_FINISHED to report on level 2
		UBYTE	abv_susp		;<>0 suspended (operating system active)
		UBYTE	abv_cpu			;ABCPU_*
		UBYTE	abv_pad
		ULONG	abv_tc			;68030: saved TC
		ULONG	abv_tcoff		;68030: TC with translation disabled
		LABEL	abv_SIZEOF

	IFLT VARS_SIZEOF-abv_SIZEOF
	FAIL	VARS_SIZEOF is too small for AmiblasterVars
	ENDC

	CNOP 0,4
amiblaster_driver
		dc.l	amiblaster_name
		dc.l	amiblaster_init
		dc.l	amigus_exts		;same codec, same formats
		dc.l	_vars+abv_mem
		dc.l	amiblaster_exit
		dc.l	amiblaster_play
		dc.l	amiblaster_stop
		dc.l	amiblaster_suspend
		dc.l	amiblaster_resume
		dc.l	amiblaster_volume
		dc.l	amiblaster_irq

;----------------------------------------
; detect and init Amiblaster CP
; IN:	-
; OUT:	d0 = LONG WAUDINIT_*
;	a0 = CPTR error message

amiblaster_init	movem.l	d1-d7/a2-a3/a6,-(a7)	;d1 = stack space for trace args
		lea	(_vars,pc),a3		;A3 = vars
		move.l	(4),a6
		move.b	($129,a6),d0	;AttnFlags
		moveq	#ABCPU_060,d1
		btst	#7,d0			;AFB_68060
		bne	.cpu
		moveq	#ABCPU_040,d1
		btst	#3,d0			;AFB_68040
		bne	.cpu
		moveq	#ABCPU_030,d1
		btst	#2,d0			;AFB_68030
		bne	.cpu
		moveq	#ABCPU_020,d1
.cpu		move.b	d1,(abv_cpu,a3)
		bsr	abi_findcard
		move.l	d0,(abv_base,a3)
		bne	.found
		lea	(amiblaster_trc_nocard,pc),a0
		sub.l	a1,a1
		bsr	_trace
		moveq	#WAUDINIT_NOHW,d0
		bra	.end

.found		move.l	d0,(a7)
		lea	(amiblaster_trc_card,pc),a0
		move.l	a7,a1
		bsr	_trace
	;memory list, the whole 16 KiB slot of the card
		lea	(abv_mem,a3),a1
		move.l	(abv_base,a3),d0
		subq.l	#1,d0
		move.l	d0,(a1)+		;start
		add.l	#ABL_STEP-1,d0
		move.l	d0,(a1)+		;end
		moveq	#WAUDMEM_NCS,d0
		move.l	d0,(a1)+		;flags
		clr.l	(a1)
	;init codec, volume is maximum because vars are cleared
		move.l	(abv_base,a3),a0
		bsr	abi_coldinit
		bne	.fail
		lea	(amiblaster_trc_ok,pc),a0
		sub.l	a1,a1
		bsr	_trace
	;base volume from ENV:Amiblaster/CDVolume (0..100 %, default 100)
		bsr	abi_getcdvol
		move	d0,(abv_cdvol,a3)
		move.l	d0,(a7)
		lea	(amiblaster_trc_cdvol,pc),a0
		move.l	a7,a1
		bsr	_trace
		move.l	#$7fff,d0		;maximum until the Slave sets a volume
		bsr	amiblaster_volume
		moveq	#WAUDINIT_OK,d0
		bra	.end

.fail		move.l	d0,(a7)			;AICTRL readback
		lea	(amiblaster_trc_vsfail,pc),a0
		move.l	a7,a1
		bsr	_trace
		lea	(amiblaster_err_vs,pc),a0
		moveq	#WAUDINIT_ERROR,d0
.end		movem.l	(a7)+,_MOVEMREGS
		rts

;----------------------------------------
; read ENV:Amiblaster/CDVolume, called with operating system active
; IN:	a6 = APTR execbase
; OUT:	d0 = ULONG 0..100, 100 if the variable is missing or invalid

abi_getcdvol	movem.l	d1-d4/a0-a2/a6,-(a7)
		moveq	#100,d4
		lea	(abl_dosname,pc),a1
		moveq	#36,d0
		jsr	(_LVOOpenLibrary,a6)
		tst.l	d0
		beq	.nodos
		move.l	d0,a2
		subq.l	#8,a7
		lea	(abl_cdvolvar,pc),a0
		move.l	a0,d1
		move.l	a7,d2
		moveq	#8,d3
		move.l	#$100,d4		;GVF_GLOBAL_ONLY
		move.l	a2,a6
		jsr	(-906,a6)		;GetVar(name,buf,size,flags)
		moveq	#100,d4			;default
		tst.l	d0
		ble	.close
		move.l	a7,a0
		moveq	#0,d1			;value
		moveq	#0,d2			;digits
.digit		moveq	#0,d0
		move.b	(a0)+,d0
		sub.b	#$30,d0		;"0"
		bcs	.done
		cmp.b	#9,d0
		bhi	.done
		mulu	#10,d1
		add.l	d0,d1
		addq.l	#1,d2
		cmp.l	#1000,d1
		blo	.digit
.done		tst.l	d2
		beq	.close
		cmp.l	#100,d1
		bls	.ok
		moveq	#100,d1
.ok		move.l	d1,d4
.close		addq.l	#8,a7
		move.l	a2,a1
		move.l	(4),a6
		jsr	(_LVOCloseLibrary,a6)
.nodos		move.l	d4,d0
		movem.l	(a7)+,d1-d4/a0-a2/a6
		rts

;----------------------------------------
; search the card in all clockport slots via its serial id
; called with operating system active
; IN:	a6 = APTR execbase
; OUT:	d0 = APTR card base or 0

abi_findcard	movem.l	d2-d7/a2,-(a7)
		lea	(-16,a7),a7
		move.l	#ABL_FIRST,a0
		jsr	(_LVODisable,a6)
.slot		move.l	a7,a1
		moveq	#15,d2
.read		move.b	(ABR_SIG,a0),(a1)+
		dbf	d2,.read
	;try every rotation k (k = index of the MSB read)
		moveq	#0,d7
.rot		moveq	#0,d3			;bit 3 word
		moveq	#0,d4			;bit 4 word
		moveq	#0,d5			;bit 5 word
		moveq	#0,d6			;i
.bit		move	d7,d0
		add	d6,d0
		and	#15,d0
		move.b	(a7,d0.w),d1
		add	d3,d3
		add	d4,d4
		add	d5,d5
		btst	#3,d1
		beq	.b4
		addq	#1,d3
.b4		btst	#4,d1
		beq	.b5
		addq	#1,d4
.b5		btst	#5,d1
		beq	.bn
		addq	#1,d5
.bn		addq	#1,d6
		cmp	#16,d6
		bne	.bit
		cmp	#$aaaa,d3
		bne	.next
		cmp	#$4d48,d4		;"MH"
		bne	.next
		cmp	#$4142,d5		;"AB"
		beq	.found
.next		addq	#1,d7
		cmp	#16,d7
		bne	.rot
		add.l	#ABL_STEP,a0
		cmp.l	#ABL_LAST,a0
		bls	.slot
		moveq	#0,d0
		bra	.end
	;re-align the id stream for the next reader (MSB first)
.found		subq	#1,d7
		bmi	.aligned
.align		tst.b	(ABR_SIG,a0)
		dbf	d7,.align
.aligned	move.l	a0,d0
.end		move.l	d0,d2
		jsr	(_LVOEnable,a6)
		move.l	d2,d0
		lea	(16,a7),a7
		movem.l	(a7)+,_MOVEMREGS
		rts

;----------------------------------------
; free Amiblaster CP
; IN:	-
; OUT:	-

amiblaster_exit	movem.l	d1-d2/a3,-(a7)		;d1 = stack space
		lea	(_vars,pc),a3
		move.l	(abv_base,a3),a0
		move.b	#1,(ABR_FLUSH,a0)
	;leave full volume, Paula via line in stays audible
		moveq	#ABS_VOL,d0
		moveq	#0,d1
		bsr	abi_sciwrite
	;trace statistics
		move.l	(abv_hooks,a3),-(a7)
		move.l	(abv_lev6,a3),-(a7)
		move.l	(abv_lev3,a3),-(a7)
		move.l	(abv_resets,a3),-(a7)
		move.l	(abv_cancels,a3),-(a7)
		move.l	(abv_words,a3),-(a7)
		move.l	(abv_capped,a3),-(a7)
		move.l	(abv_feeds,a3),-(a7)
		move.l	(abv_irqs,a3),-(a7)
		move.l	(abv_plays,a3),-(a7)
		lea	(amiblaster_trc_stat,pc),a0
		move.l	a7,a1
		bsr	_trace
		add	#10*4,a7
		movem.l	(a7)+,_MOVEMREGS
		rts

;----------------------------------------
; start playing
; IN:	d0 = ULONG length
;	d1 = ULONG flags
;	a0 = APTR  audio data
; OUT:	-

amiblaster_play	movem.l	d2/a3,-(a7)
		lea	(_vars,pc),a3
		addq.l	#1,(abv_plays,a3)
		move.l	a0,(abv_start,a3)
		move.l	a0,(abv_ptr,a3)
		addq.l	#3,d0			;round up to longs, the data start is long
		and	#-4,d0			;aligned and the WHDLoad allocation covers it
		add.l	d0,a0
		move.l	a0,(abv_end,a3)
		move.l	d1,(abv_flags,a3)
		move.l	(abv_base,a3),a0
	;stop actual stream, also if it has already finished, because the
	;decoder must be canceled before a new stream can be started
		bsr	abi_stop
		sf	(abv_pending,a3)
		move	#ABST_PLAY,(abv_state,a3)
	;prefill fifo
		move.l	#ABL_FIFO_WORDS,d2
		bsr	abi_fill
	;hook vectors, enable card interrupt
		bsr	abi_hook
		bsr	abi_irqon
		movem.l	(a7)+,_MOVEMREGS
		rts

;----------------------------------------
; stop playing
; IN:	-
; OUT:	-

amiblaster_stop	move.l	a3,-(a7)
		lea	(_vars,pc),a3
		move.l	(abv_base,a3),a0
		bsr	abi_stop
		sf	(abv_pending,a3)
		bsr	abi_unhook
		move.l	(a7)+,a3
		rts

;----------------------------------------
; suspend/resume interrupts
; while the operating system is active the card interrupt is disabled and
; the fifo plays out, on resume the vectors are checked again because the
; VBR table may have been rebuilt
; IN:	-
; OUT:	-

amiblaster_suspend
		move.l	a3,-(a7)
		lea	(_vars,pc),a3
		st	(abv_susp,a3)
		move.l	(abv_base,a3),a0
		bsr	abi_irqoff
		move.l	(a7)+,a3
		rts

amiblaster_resume
		move.l	a3,-(a7)
		lea	(_vars,pc),a3
		sf	(abv_susp,a3)
		move.l	(abv_base,a3),a0
		move	(abv_state,a3),d0
		beq	.idle
		bsr	abi_hook
.idle		bsr	abi_irqon
		move.l	(a7)+,a3
		rts

;----------------------------------------
; set volume
; IN:	d0 = ULONG volume 0..$7fff
; OUT:	-

amiblaster_volume
		move.l	a3,-(a7)
		lea	(_vars,pc),a3
		and.l	#$7fff,d0
		mulu	(abv_cdvol,a3),d0	;scale by the base volume
		divu	#100,d0
		moveq	#-2,d1			;$fe = silent
		tst	d0
		beq	.set
		lsr	#8,d0			;0..127
		move.b	(.voltab,pc,d0.w),d1
.set		move.b	d1,d0
		lsl	#8,d0
		move.b	d1,d0			;left/right
		move	d0,(abv_volume,a3)
		move	d0,d1
		moveq	#ABS_VOL,d0
		move.l	(abv_base,a3),a0
		bsr	abi_sciwrite
		move.l	(a7)+,a3
		rts

	;attenuation in 0.5 dB steps for volume>>8 (same as amigus.s)
	;-40*log10((i+0.5)*256/32767), i = 0..127
.voltab		dc.b	96,77,68,63,58,55,52,49,47,45,43,42,40,39,38,37
		dc.b	36,35,34,33,32,31,30,29,29,28,27,27,26,25,25,24
		dc.b	24,23,23,22,22,21,21,20,20,20,19,19,18,18,18,17
		dc.b	17,17,16,16,15,15,15,15,14,14,14,13,13,13,12,12
		dc.b	12,12,11,11,11,11,10,10,10,10,9,9,9,9,8,8
		dc.b	8,8,8,7,7,7,7,7,6,6,6,6,6,5,5,5
		dc.b	5,5,5,4,4,4,4,4,4,3,3,3,3,3,3,2
		dc.b	2,2,2,2,2,1,1,1,1,1,1,1,0,0,0,0

;----------------------------------------
; interrupt routine, called on each level 2 interrupt
; the card cannot raise level 2 interrupts, the fifo is refilled on every
; call as long as the card wants data, nothing has to be acknowledged
; IN:	-
; OUT:	d0 = ULONG WAUDIRQF_*

amiblaster_irq	movem.l	d2/a3,-(a7)
		lea	(_vars,pc),a3
		addq.l	#1,(abv_irqs,a3)
	;end of stream detected in the level 3/6 hook
		moveq	#WAUDIRQF_FINISHED,d0
		tst.b	(abv_pending,a3)
		beq	.nopend
		sf	(abv_pending,a3)
		bra	.end
.nopend
		moveq	#0,d0
	;hook again if the VBR table was rebuilt
		tst	(abv_state,a3)
		beq	.nohook
		bsr	abi_hook
.nohook		move	(abv_state,a3),d1
		subq	#ABST_PLAY,d1
		cmp	#ABST_ENDFILL-ABST_PLAY,d1
		bhi	.end			;idle or finished
		move.l	(abv_base,a3),a0
		move.l	#ABL_IRQMAX,d2
		bsr	abi_fill
		tst.l	d0
		beq	.nofin
		bsr	abi_irqoff		;everything fed, disable card interrupt
		moveq	#WAUDIRQF_FINISHED,d0
.nofin		cmp.l	#ABL_IRQMAX,d2
		beq	.end			;nothing written
		addq.l	#1,(abv_feeds,a3)
		tst.l	d2
		bgt	.end
		addq.l	#1,(abv_capped,a3)
.end		movem.l	(a7)+,_MOVEMREGS
		rts

;----------------------------------------
; feed the fifo in chunks of ABL_CHUNK words as long as the card wants data
; depending on abv_state with:
;   ABST_PLAY	audio data, at the end of the data either continue at the
;		start (WHDLAUDF_LOOP) or switch to ABST_ENDFILL
;   ABST_ENDFILL end fill bytes, at the end WAUDIRQF_FINISHED is returned
;   other	nothing
; IN:	d2 = LONG  max words to write
;	a0 = APTR  card base
;	a3 = APTR  vars
; OUT:	d0 = ULONG WAUDIRQF_*
;	d2 = LONG  max words minus words written (may be negative)
;	d1/a1 destroyed

abi_fill	movem.l	d3-d5,-(a7)
		moveq	#0,d4			;D4 = rc
		move	sr,d5			;D5 = sr of the caller
	;each chunk is written with all interrupts blocked because the
	;level 2, 3 and 6 paths may interrupt each other, between the
	;chunks the interrupt level of the caller is restored
.loop		move	d5,sr
		ori	#$0700,sr
		tst.l	d2
		ble	.end
		btst	#ABCB_WANT,(ABR_CTRL,a0)
		beq	.end			;fifo above threshold
		move	(abv_state,a3),d0
		cmp	#ABST_PLAY,d0
		beq	.play
		cmp	#ABST_ENDFILL,d0
		bne	.end			;ABST_IDLE or ABST_FINISHED

	;feed end fill words, abv_endcnt counts the remaining words
.endfill	move.l	(abv_endcnt,a3),d3
		cmp.l	#ABL_CHUNK,d3
		bls	.efcnt
		move.l	#ABL_CHUNK,d3
.efcnt		sub.l	d3,(abv_endcnt,a3)
		sub.l	d3,d2
		add.l	d3,(abv_words,a3)
		move	(abv_endfill,a3),d1
		move	d1,d0
		lsr	#8,d0
		subq	#1,d3
.ef_loop	move.b	d0,(ABR_FIFOH,a0)
		move.b	d1,(ABR_FIFOL,a0)
		dbf	d3,.ef_loop
		tst.l	(abv_endcnt,a3)
		bne	.loop
	;all end fill bytes fed, WHDLoad gets notified
		move	#ABST_FINISHED,(abv_state,a3)
		moveq	#WAUDIRQF_FINISHED,d4
		bra	.end

	;feed audio data, the length is a multiple of 4 because
	;amiblaster_play rounds it up and WHDLoad clears the pad bytes
.play		move.l	(abv_ptr,a3),a1
		move.l	(abv_end,a3),d3
		sub.l	a1,d3			;D3 = remaining bytes
		beq	.stream_end
		lsr.l	#1,d3			;remaining words
		cmp.l	#ABL_CHUNK,d3
		bls	.cnt
		move.l	#ABL_CHUNK,d3
.cnt		sub.l	d3,d2
		add.l	d3,(abv_words,a3)
		subq	#1,d3
.copy		move.b	(a1)+,(ABR_FIFOH,a0)
		move.b	(a1)+,(ABR_FIFOL,a0)
		dbf	d3,.copy
		move.l	a1,(abv_ptr,a3)
		bra	.loop

	;end of audio data reached
	;on loop continue directly at the start, the decoder gets a
	;continuous stream
.stream_end	btst	#WHDLAUDB_LOOP,(abv_flags+3,a3)
		beq	.noloop
		move.l	(abv_start,a3),a1
		cmp.l	(abv_end,a3),a1
		beq	.noloop			;empty stream, avoid endless loop
		move.l	a1,(abv_ptr,a3)
		bra	.loop
	;without loop switch to feeding end fill bytes
.noloop		bsr	abi_getendfill
		move.l	#ABL_ENDFILLBYTES/2,(abv_endcnt,a3)
		move	#ABST_ENDFILL,(abv_state,a3)
		bra	.loop

.end		move	d5,sr
		move.l	d4,d0
		movem.l	(a7)+,_MOVEMREGS
		rts

;----------------------------------------
; level 3 and level 6 hook
; installed in the VBR table of WHDLoad, feeds the fifo and continues at the
; previous vector (the exception frame is untouched, the previous handler
; sees the interrupt as usual and acknowledges intreq itself)

amiblaster_lev3	move.l	(_vars+abv_old3,pc),-(a7)
		movem.l	d0-d2/a0-a1/a3,-(a7)
		lea	(_vars,pc),a3
		tst	(abv_state,a3)
		beq	.idle
		addq.l	#1,(abv_lev3,a3)
		bsr	abi_hookfeed
.idle		movem.l	(a7)+,d0-d2/a0-a1/a3
		rts

amiblaster_lev6	move.l	(_vars+abv_old6,pc),-(a7)
		movem.l	d0-d2/a0-a1/a3,-(a7)
		lea	(_vars,pc),a3
		tst	(abv_state,a3)
		beq	.idle
		addq.l	#1,(abv_lev6,a3)
		bsr	abi_hookfeed
.idle		movem.l	(a7)+,d0-d2/a0-a1/a3
		rts

;----------------------------------------
; feed from the level 3/6 hook, the end of the stream is reported to WHDLoad
; on the next level 2 interrupt via abv_pending
; IN:	a3 = APTR vars
; OUT:	-
;	d0-d2/a0-a1 destroyed

abi_hookfeed	move.l	(abv_base,a3),a0
		move	(abv_state,a3),d1
		subq	#ABST_PLAY,d1
		cmp	#ABST_ENDFILL-ABST_PLAY,d1
		bhi	.off			;idle or finished
		move.l	#ABL_IRQMAX,d2
		bsr	abi_fill
		tst.l	d0
		beq	.rts
		st	(abv_pending,a3)
.off		bra	abi_irqoff
.rts		rts

;----------------------------------------
; install the level 3/6 hook in the VBR table of WHDLoad
; WHDLoad checks the VBR on each resload call, therefore its table is used,
; but it is write protected by the MMU: the two entries are written with
; address translation briefly disabled (see abi_poke)
; must be called in supervisor mode, does nothing if the VBR is 0 (then the
; vectors belong to the installed program)
; IN:	a3 = APTR vars
; OUT:	-
;	all registers preserved

abi_hook	movem.l	d0/a0-a1,-(a7)
		dc.l	$4e7a9801		;movec vbr,a1
		move.l	a1,d0
		beq	.end
		lea	(amiblaster_lev3,pc),a0
		cmp.l	($6c,a1),a0
		beq	.lev6
		move.l	($6c,a1),(abv_old3,a3)
		move.l	a0,d0
		add	#$6c,a1
		bsr	abi_poke
		sub	#$6c,a1
		addq.l	#1,(abv_hooks,a3)
.lev6		lea	(amiblaster_lev6,pc),a0
		cmp.l	($78,a1),a0
		beq	.ok
		move.l	($78,a1),(abv_old6,a3)
		move.l	a0,d0
		add	#$78,a1
		bsr	abi_poke
		addq.l	#1,(abv_hooks,a3)
.ok		st	(abv_hooked,a3)
.end		movem.l	(a7)+,d0/a0-a1
		rts

;----------------------------------------
; restore the previous level 3/6 vectors in the VBR table of WHDLoad
; IN:	a3 = APTR vars
; OUT:	-
;	all registers preserved

abi_unhook	movem.l	d0/a0-a1,-(a7)
		sf	(abv_hooked,a3)
		dc.l	$4e7a9801		;movec vbr,a1
		move.l	a1,d0
		beq	.end
		lea	(amiblaster_lev3,pc),a0
		cmp.l	($6c,a1),a0
		bne	.lev6
		move.l	(abv_old3,a3),d0
		add	#$6c,a1
		bsr	abi_poke
		sub	#$6c,a1
.lev6		lea	(amiblaster_lev6,pc),a0
		cmp.l	($78,a1),a0
		bne	.end
		move.l	(abv_old6,a3),d0
		add	#$78,a1
		bsr	abi_poke
.end		movem.l	(a7)+,d0/a0-a1
		rts

;----------------------------------------
; write a long word into memory which may be write protected by the MMU
; all interrupts are blocked, if the address translation is enabled it is
; disabled, the long word is written to the physical address and the
; translation is enabled again; while the translation is off no memory other
; than the target is accessed (68030: the TC copy in the vars, WHDLoad maps
; the plugin 1:1)
;   68020	direct write (no MMU)
;   68030	PMOVE TC, physical address = logical address (WHDLoad maps 1:1)
;   68040	MOVEC TC, physical address via PTESTR/MMUSR
;   68060	MOVEC TC, physical address via PLPAR
; IN:	d0 = ULONG value
;	a1 = APTR  logical address
;	a3 = APTR  vars
; OUT:	-
;	all registers preserved

abi_poke	movem.l	d1-d2/a0,-(a7)
		move	sr,-(a7)
		ori	#$0700,sr
		move.b	(abv_cpu,a3),d1
		cmp.b	#ABCPU_060,d1
		beq	.p060
		cmp.b	#ABCPU_040,d1
		beq	.p040
		cmp.b	#ABCPU_030,d1
		beq	.p030
	;68020, no MMU
.direct		move.l	d0,(a1)
		bra	.end

	;68060
.p060		dc.l	$4e7a1003		;movec tc,d1
		tst	d1
		bpl	.direct			;translation disabled
		move.l	a1,a0
		dc.w	$f5c8			;plpar (a0)
		bra	.tcoff

	;68040
.p040		dc.l	$4e7a1003		;movec tc,d1
		tst	d1
		bpl	.direct
		dc.l	$4e7a2001		;movec dfc,d2
		move.l	d2,a0
		moveq	#5,d2			;supervisor data
		dc.l	$4e7b2001		;movec d2,dfc
		dc.w	$f569			;ptestr (a1)
		move.l	a0,d2
		dc.l	$4e7b2001		;movec d2,dfc
		dc.l	$4e7a2805		;movec mmusr,d2
		btst	#0,d2			;R, translation valid
		beq	.end			;not mapped, nothing written
		move.l	a1,a0
		btst	#1,d2			;T, transparent translation
		bne	.tcoff
		and	#$f000,d2
		btst	#14,d1			;TC page size 8K
		beq	.p4k
		and	#$e000,d2
.p4k		move.l	a1,a0
		move.l	d2,-(a7)		;translation is still on
		move.l	a0,d2
		and.l	#$fff,d2
		btst	#14,d1
		beq	.o4k
		and.l	#$1fff,d2
.o4k		or.l	(a7)+,d2
		move.l	d2,a0

	;040/060: translation off, write, translation on (D1 = TC)
.tcoff		moveq	#0,d2
		dc.l	$4e7b2003		;movec d2,tc
		move.l	d0,(a0)
		dc.l	$4e7b1003		;movec d1,tc
		bra	.end

	;68030
.p030		lea	(abv_tc,a3),a0
		dc.l	$f0104200		;pmove tc,(a0)
		move.l	(a0),d1
		bpl	.direct			;translation disabled
		bclr	#31,d1
		move.l	d1,(abv_tcoff,a3)
		lea	(abv_tcoff,a3),a0
		dc.l	$f0104000		;pmove (a0),tc
		move.l	d0,(a1)
		lea	(abv_tc,a3),a0
		dc.l	$f0104000		;pmove (a0),tc

.end		move	(a7)+,sr
		movem.l	(a7)+,d1-d2/a0
		rts

;----------------------------------------
; enable/disable the card interrupt
; enabled only while a stream is fed, the vectors are hooked and the
; operating system is inactive, otherwise the card would keep INT6 asserted
; IN:	a0 = APTR card base
;	a3 = APTR vars
; OUT:	-
;	d0 destroyed

abi_irqon	tst.b	(abv_hooked,a3)
		beq	abi_irqoff
		tst.b	(abv_susp,a3)
		bne	abi_irqoff
		move	(abv_state,a3),d0
		subq	#ABST_PLAY,d0
		cmp	#ABST_ENDFILL-ABST_PLAY,d0
		bhi	abi_irqoff
		move.b	#ABC_PLAY|ABC_IRQ,(ABR_CTRL,a0)
		st	(abv_irqon,a3)
		rts

abi_irqoff	tst.b	(abv_irqon,a3)
		beq	.rts
		move.b	#ABC_PLAY,(ABR_CTRL,a0)
		sf	(abv_irqon,a3)
.rts		rts

;----------------------------------------
; stop the actual stream and cancel the decoder (VS1063a datasheet 11.5.2),
; also in state ABST_FINISHED, because after the end fill bytes the decoder
; may still be in the mode of the last format
; the fifo fill level cannot be read on this card, therefore the fifo is
; flushed, ABL_CANCELFILL end fill bytes (FLAC ABL_ENDFILLBYTES) are fed,
; then SM_CANCEL is set and end fill bytes are fed in blocks of 32 until the
; codec clears SM_CANCEL, if that fails the codec is reset
; IN:	a0 = APTR codec base
;	a3 = APTR vars
; OUT:	-
;	d0-d1/a1 destroyed

abi_stop	move	(abv_state,a3),d0
		beq	.rts			;ABST_IDLE, nothing to cancel
		movem.l	d2-d3,-(a7)
		clr	(abv_state,a3)
		bsr	abi_irqoff
		move.b	#1,(ABR_FLUSH,a0)
		moveq	#ABS_HDAT1,d0
		bsr	abi_sciread
		move	d0,(abv_cfmt,a3)
		bsr	abi_getendfill
	;end fill bytes like at the end of a file
		move	#(ABL_CANCELFILL+1)/2-1,d2
		cmp	#ABL_HDAT1_FLAC,(abv_cfmt,a3)
		bne	.fill
		move	#ABL_ENDFILLBYTES/2-1,d2
.fill		bsr	abi_waitwant
		bne	.reset
		move	#ABL_CHUNK-1,d3
.fillw		bsr	abi_fillword
		subq	#1,d2
		dbmi	d3,.fillw
		tst	d2
		bpl	.fill
	;set SM_CANCEL
		moveq	#ABS_MODE,d0
		bsr	abi_sciread
		or	#ABM_CANCEL,d0
		move	d0,d1
		moveq	#ABS_MODE,d0
		bsr	abi_sciwrite
	;feed end fill bytes until SM_CANCEL is cleared
		moveq	#ABL_CANCELBLOCKS-1,d2
.block		bsr	abi_waitwant
		bne	.reset
		moveq	#32/2-1,d3
.blockw		bsr	abi_fillword
		dbf	d3,.blockw
		move	#ABL_CANCELPOLL-1,d3
.poll		moveq	#ABS_MODE,d0
		bsr	abi_sciread
		and	#ABM_CANCEL,d0
		beq	.canceled
		dbf	d3,.poll
		dbf	d2,.block
		bra	.reset
	;check that the decoder is idle
.canceled	moveq	#ABS_HDAT0,d0
		bsr	abi_sciread
		move	d0,d2
		moveq	#ABS_HDAT1,d0
		bsr	abi_sciread
		or	d0,d2
		bne	.reset
		addq.l	#1,(abv_cancels,a3)
		bra	.end
.reset		addq.l	#1,(abv_resets,a3)
		bsr	abi_reset
.end		move.b	#1,(ABR_FLUSH,a0)
		movem.l	(a7)+,_MOVEMREGS
.rts		rts

;----------------------------------------
; write one end fill word into the fifo
; IN:	a0 = APTR card base
;	a3 = APTR vars
; OUT:	-
;	d0-d1 destroyed

abi_fillword	move	(abv_endfill,a3),d1
		move	d1,d0
		lsr	#8,d0
		move.b	d0,(ABR_FIFOH,a0)
		move.b	d1,(ABR_FIFOL,a0)
		rts

;----------------------------------------
; wait until the fifo wants data
; IN:	a0 = APTR card base
; OUT:	Z-flag set on success, cleared on timeout (decoder hangs)
;	d0/d1 destroyed

abi_waitwant	move.l	#ABL_SCITIMEOUT*50,d1
.wait		btst	#ABCB_WANT,(ABR_CTRL,a0)
		bne	.ok
		subq.l	#1,d1
		bne	.wait
		moveq	#-1,d0
		rts
.ok		moveq	#0,d0
		rts

;----------------------------------------
; read end fill byte and build end fill word
; IN:	a0 = APTR card base
;	a3 = APTR vars
; OUT:	-
;	d0-d1 destroyed

abi_getendfill	move	#ABW_ENDFILL,d0
		bsr	abi_memread
		move.b	d0,d1
		lsl	#8,d1
		move.b	d0,d1
		move	d1,(abv_endfill,a3)
		rts

;----------------------------------------
; reset the codec after a failed cancel and init it again
; called with operating system inactive, no CIA timing, delays are made of
; SCI reads
; IN:	a0 = APTR card base
;	a3 = APTR vars
; OUT:	-
;	d0-d1/a1 destroyed

abi_reset	moveq	#ABS_VOL,d0
		move	#$fefe,d1
		bsr	abi_sciwrite
		moveq	#ABS_MODE,d0
		move	#ABM_RESET,d1
		bsr	abi_sciwrite
		move	#2000,d0
		bsr	abi_scidelay
		bsr	abi_vsinit
		bra	abi_setvol

;----------------------------------------
; first init of the codec, like mhiamiblaster.library 1.6 and
; amiblaster.audio: hardware reset, chip test, clock, patches, AD mixer
; called with operating system active (CIA busy wait allowed)
; IN:	a0 = APTR card base
;	a3 = APTR vars
; OUT:	d0 = LONG 0 = success (Z-flag set), otherwise AICTRL1/2 readback
;	d1/a1 destroyed

abi_coldinit	movem.l	d2-d3,-(a7)
		move.b	#$4d,(ABR_SIG,a0)	;enables the SCI path (as mhiamiblaster)
		clr.b	(ABR_CTRL,a0)
		move.b	#ABC_RESET,(ABR_CTRL,a0)
		moveq	#20,d0
		bsr	abi_ciadelay
		clr.b	(ABR_CTRL,a0)
		moveq	#20,d0
		bsr	abi_ciadelay
		moveq	#ABS_VOL,d0
		move	#$fefe,d1
		bsr	abi_sciwrite
		move.b	#2,(ABR_CFG,a0)
		moveq	#ABS_MODE,d0
		move	#ABM_RESET,d1
		bsr	abi_sciwrite
		moveq	#20,d0
		bsr	abi_ciadelay
		moveq	#ABS_MODE,d0
		move	#ABM_PLAY,d1
		bsr	abi_sciwrite
	;chip test via AICTRL1/2 (registers as used by mhiamiblaster)
		moveq	#ABS_AICTRL1,d0
		move	#$dead,d1
		bsr	abi_sciwrite
		moveq	#ABS_AICTRL2,d0
		move	#$beef,d1
		bsr	abi_sciwrite
		moveq	#ABS_AICTRL1,d0
		bsr	abi_sciread
		move	d0,d2
		swap	d2
		moveq	#ABS_AICTRL2,d0
		bsr	abi_sciread
		move	d0,d2			;D2 = readback
		moveq	#ABS_AICTRL1,d0
		moveq	#0,d1
		bsr	abi_sciwrite
		moveq	#ABS_AICTRL2,d0
		moveq	#0,d1
		bsr	abi_sciwrite
		cmp.l	#$deadbeef,d2
		bne	.fail
		bsr	abi_vsinit
		bsr	abi_setvol
		moveq	#0,d0
		bra	.end
.fail		move.l	d2,d0
.end		movem.l	(a7)+,_MOVEMREGS
		rts

;----------------------------------------
; init after a reset: clock, patches, clock again after the patch start,
; AD mixer, play mode of the card
; IN:	a0 = APTR card base
; OUT:	-
;	d0-d1/a1 destroyed

abi_vsinit	moveq	#ABS_CLOCKF,d0
		move	#$b000,d1
		bsr	abi_sciwrite
		move	#2000,d0
		bsr	abi_scidelay
		moveq	#ABS_VOL,d0
		move	#$fefe,d1
		bsr	abi_sciwrite
		move.b	#ABC_PLAY,(ABR_CTRL,a0)	;play, card interrupt stays disabled
		move	#ABW_CONFIG1,d0
		moveq	#$10,d1
		bsr	abi_memwrite
		bsr	abi_refsel
	;VS1063a patches, the last write restarts the codec
		bsr	abi_patch
		move	#1000,d0
		bsr	abi_scidelay
		moveq	#ABS_MODE,d0
		move	#ABM_PLAY,d1
		bsr	abi_sciwrite
		moveq	#ABS_CLOCKF,d0
		move	#$b000,d1
		bsr	abi_sciwrite
		move	#500,d0
		bsr	abi_scidelay
		bsr	abi_refsel
	;mixer config and AD mixer (Paula via line in), as mhiamiblaster
		move	#ABW_MIXER,d0
		moveq	#$20,d1
		bsr	abi_memwrite
		move	#ABW_PLAYMODE,d0
		bsr	abi_memread
		move	d0,d1
		or	#8,d1
		move	#ABW_PLAYMODE,d0
		bra	abi_memwrite

	;SCI_STATUS |= 1 (reference 1.65 V)
abi_refsel	moveq	#ABS_STATUS,d0
		bsr	abi_sciread
		move	d0,d1
		or	#1,d1
		moveq	#ABS_STATUS,d0
		bra	abi_sciwrite

;----------------------------------------
; load the VS1063a patches package of VLSI (shared with the AmiGUS driver),
; same compressed format as amigusi_patch
; IN:	a0 = APTR card base
; OUT:	-
;	d0-d1/a1 destroyed

abi_patch	movem.l	d2-d3/a2,-(a7)
		lea	(amigus_patches,pc),a2
		lea	(amigus_patches_end,pc),a1
.next		move	(a2)+,d2		;register
		move	(a2)+,d3		;count
		bclr	#15,d3
		beq	.copynext
	;run, write next word count times
		move	(a2)+,d1
		bra	.runnext
.run		move	d2,d0
		bsr	abi_sciwrite		;preserves d1
.runnext	dbf	d3,.run
		bra	.check
	;copy, write count words
.copy		move	d2,d0
		move	(a2)+,d1
		bsr	abi_sciwrite
.copynext	dbf	d3,.copy
.check		cmp.l	a1,a2
		blo	.next
		movem.l	(a7)+,_MOVEMREGS
		rts

;----------------------------------------
; set volume from abv_volume
; IN:	a0 = APTR card base
;	a3 = APTR vars
; OUT:	-
;	d0-d1 destroyed

abi_setvol	move	(abv_volume,a3),d1
		moveq	#ABS_VOL,d0
		bra	abi_sciwrite

;----------------------------------------
; write/read VS1063 memory
; IN:	d0 = UWORD address
;	d1 = UWORD value (write)
;	a0 = APTR  card base
; OUT:	d0 = UWORD value (read)
;	d1 destroyed

abi_memwrite	move	d1,-(a7)
		move	d0,d1
		moveq	#ABS_WRAMADDR,d0
		bsr	abi_sciwrite
		move	(a7)+,d1
		moveq	#ABS_WRAM,d0
		bra	abi_sciwrite

abi_memread	move	d0,d1
		moveq	#ABS_WRAMADDR,d0
		bsr	abi_sciwrite
		moveq	#ABS_WRAM,d0
		bra	abi_sciread

;----------------------------------------
; write SCI register
; IN:	d0 = UWORD register
;	d1 = UWORD value
;	a0 = APTR  card base
; OUT:	-
;	d0/d1 preserved

abi_sciwrite	move.b	d1,(ABR_LO,a0)
		ror	#8,d1
		move.b	d1,(ABR_HI,a0)
		ror	#8,d1
		move.b	d0,(ABR_SCIWR,a0)
		bra	abi_sciwait

;----------------------------------------
; read SCI register
; IN:	d0 = UWORD register
;	a0 = APTR  card base
; OUT:	d0 = ULONG value
;	d1 preserved

abi_sciread	move.b	d0,(ABR_SCIRD,a0)
		bsr	abi_sciwait
		moveq	#0,d0
		move.b	(ABR_HI,a0),d0
		lsl	#8,d0
		move.b	(ABR_LO,a0),d0
		rts

;----------------------------------------
; wait until the SCI transfer is finished (with timeout)
; IN:	a0 = APTR card base
; OUT:	-
;	all registers preserved

abi_sciwait	move.l	d0,-(a7)
		move	#ABL_SCITIMEOUT,d0
.wait		tst.b	(ABR_BUSY,a0)
		dbeq	d0,.wait
		move.l	(a7)+,d0
		rts

;----------------------------------------
; delays
; abi_scidelay:	d0 = number of SCI reads (some us each), no CIA access
; abi_ciadelay:	d0 = milliseconds, CIA-A busy wait, only with OS active
; IN:	a0 = APTR card base
; OUT:	-
;	d0 destroyed

abi_scidelay	move.l	d1,-(a7)
		move	d0,d1
.loop		moveq	#ABS_STATUS,d0
		bsr	abi_sciread
		dbf	d1,.loop
		move.l	(a7)+,d1
		rts

abi_ciadelay	move.l	d1,-(a7)
		subq	#1,d0
.ms		move	#714,d1			;~1.4 us per CIA access
.wait		tst.b	($bfe001)
		dbf	d1,.wait
		dbf	d0,.ms
		move.l	(a7)+,d1
		rts

;----------------------------------------

amiblaster_name		dc.b	"Amiblaster CP",0
abl_dosname		dc.b	"dos.library",0
abl_cdvolvar		dc.b	"Amiblaster/CDVolume",0
amiblaster_trc_cdvol	dc.b	"Amiblaster: base volume %ld %% (ENV:Amiblaster/CDVolume)",0
amiblaster_trc_nocard	dc.b	"Amiblaster: no card found at the clockports",0
amiblaster_trc_card	dc.b	"Amiblaster: card found at $%lx",0
amiblaster_trc_ok	dc.b	"Amiblaster: codec initialized, VS1063a patches 2.6 loaded",0
amiblaster_trc_vsfail	dc.b	"Amiblaster: VS1063 codec is not responding (aictrl=$%lx)",0
amiblaster_trc_stat	dc.b	"Amiblaster: plays=%ld irqs=%ld feeds=%ld capped=%ld words=%ld cancels=%ld resets=%ld lev3=%ld lev6=%ld hooks=%ld",0
amiblaster_err_vs	dc.b	"Amiblaster: VS1063 codec is not responding",0
	EVEN
