;*---------------------------------------------------------------------------
;  :Module.	prelude.s
;  :Contents.	Prelude/MPEGit driver for the WHDLoad audio plugin WHDLoad.Audio
;  :Author.	Claude & GT76
;  :History.	21.12.26 created
;		22.12.26 interrupts of the card which do not request data are
;			 not passed to the installed program anymore
;  :Copyright.	Public Domain
;  :Language.	68000 Assembler
;  :Translator.	Barfly, Vasm
;---------------------------------------------------------------------------*
; included by WHDLoad.Audio.asm, the variables are located at _vars which has
; a size of VARS_SIZEOF

;############################################################################
; Prelude (A.C.T., Zorro II) with the MPEG decoder module MPEGit
; the module contains a stream fifo and a Micronas MAS3507D decoder, which is
; controlled via I2C, its analog output is connected to the AUX1 input of the
; CS4231 codec of the Prelude; registers and init sequence as used by
; prelude.library 4.1, no library is required
; - $80 codec index, $82 codec data, $8e status, bit 4 = codec access allowed
;   (index and data are written twice, as prelude.library does)
; - $a0 write: stream byte into the fifo, read: bit 7 = fifo wants data
; - $a4 I2C bus of the decoder, bit 7 = SCL, bit 6 = SDA, open drain, reads
;   return the state of the lines
; the module raises INT6 if the fifo needs data, there is no known way to
; disable or to acknowledge that, therefore it is assumed that the interrupt
; is caused by the edge of the fifo flag: each call fills the fifo until bit 7
; is cleared, so that the next edge can occur
; like prelude.library the driver detects the number of bytes accepted until
; bit 7 is cleared, rounds it up to a power of 2 and writes chunks of half of
; that size, but max PRL_CHUNKMAX, without further checks whenever bit 7 is set
; the module also raises INT6 without requesting data, the installed program may
; have no level 6 handler and must not get these interrupts, see prelude_irq
; the fifo cannot be flushed, so before each track silent frames are fed while
; AUX1 is muted until all old data has left the fifo
;############################################################################

	IFND EXEC_EXECBASE_I
	INCLUDE	exec/execbase.i
	ENDC
	IFND LIBRARIES_CONFIGVARS_I
	INCLUDE	libraries/configvars.i
	ENDC
	IFND LIBRARIES_EXPANSION_LVO_I
	INCLUDE	lvo/expansion.i
	ENDC
	IFND LVO_DOS_I
	INCLUDE	lvo/dos.i
	ENDC

PRL_MANUFACTURER	= $4231
PRL_PRODUCT		= 1

PRR_INDEX		= $80		;codec index
PRR_DATA		= $82		;codec data
PRR_STATUS		= $8e
PRR_MPEG		= $a0		;MPEGit fifo/status
PRR_I2C			= $a4		;MPEGit I2C bus

PRSB_READY		= 4		;PRR_STATUS, codec access allowed
PRIF_SCL		= $80
PRIF_SDA		= $40
PRIB_SCL		= 7
PRIB_SDA		= 6

	;CS4231 registers
PRC_AUX1L		= 2		;AUX1 = MPEGit, 1.5 dB steps
PRC_AUX1R		= 3		;8 = 0 dB, 31 = -34.5 dB, bit 7 = mute
PRC_MUTE		= $80
PRC_0DB			= 8

	;MAS3507D
PRM_CLOCK		= 14318180	;default quartz, Hz
PRM_CLOCKMIN		= 14310000
PRM_CLOCKMAX		= 14730000
PRM_PLL48		= 196608000	;for 48/32/24/16/12/8 kHz
PRM_PLL44		= 180633600	;for 44.1/22.05/11.025 kHz

PRL_FIFOMAX		= 16384		;limit for fifo size detection
PRL_CHUNKMAX		= 512		;limit for bytes written at once, a write needs
					;about 4 us, longer blocking of the interrupts
					;would lose fast CIA-B timer interrupts
PRL_CHUNKS		= 64		;max chunks written per call
PRL_REPEAT		= 8		;max raster lines until INT6 repeats
PRL_PERSIST		= 2		;raster lines INT6 must persist and
PRL_REPEATS		= 4		;repeats required after that to be CIA-B
PRL_SILENCEMIN		= 4096		;min fifo size assumed for silent frames, the
					;detected size is too small if the fifo was
					;not empty
PRL_EXITWAIT		= 1500		;max ms to play out the fifo on exit
PRL_HDRSIZE		= 32		;stored bytes of a silent frame

	;state
PRST_IDLE		= 0		;nothing fed, before the first track
PRST_PREFIX		= 1		;silent frames are fed, AUX1 is muted
PRST_PLAY		= 2		;audio data are fed
PRST_TAIL		= 3		;silent frames after the end are fed
PRST_FINISHED		= 4		;only silence in the fifo, silent frames are fed
PRST_STOPPED		= 5		;fifo may contain old data, AUX1 is muted,
					;silent frames are fed

	STRUCTURE	PreludeVars,0
		APTR	prv_base		;card base
		APTR	prv_start		;audio data start (behind id3 tag)
		APTR	prv_end			;audio data end
		APTR	prv_ptr			;actual position
		APTR	prv_frame		;actual silent frame
		ULONG	prv_flags		;WHDLAUDF_*
		ULONG	prv_silence		;remaining bytes of silent frames
		ULONG	prv_fifo		;fifo size detected, power of 2
		ULONG	prv_chunk		;bytes written while fifo wants data
		ULONG	prv_clock		;decoder clock, Hz
		UWORD	prv_state		;PRST_*
		UWORD	prv_framelen		;length of silent frame
		UWORD	prv_framepos		;position in silent frame
		STRUCT	prv_mem,(3+1)*4		;memory list for WHDLoad
		STRUCT	prv_buf,20		;I2C and ENV buffer
	;statistics, traced on exit
		ULONG	prv_plays		;calls of prelude_play
		ULONG	prv_irqs		;interrupts caused by the card
		ULONG	prv_cias		;interrupts passed to the program,
		ULONG	prv_ciai		;while playing and not playing
		ULONG	prv_noreqs		;card interrupts without data request,
		ULONG	prv_noreqi		;while playing and not playing
		ULONG	prv_capped		;calls which stopped at PRL_CHUNKS
		ULONG	prv_bytes		;bytes written into the fifo
		UBYTE	prv_vol			;AUX1 register value without mute
		UBYTE	prv_mute		;PRC_MUTE or 0
		UBYTE	prv_first		;raster line of the first unknown interrupt
		UBYTE	prv_line		;raster line of the last unknown interrupt
		UBYTE	prv_claimed		;<>0 the last unknown one has been claimed
		UBYTE	prv_repeats		;repeats left until it is passed
		UBYTE	prv_finpend		;<>0 finished has still to be reported
		UBYTE	prv_savel		;saved AUX1 registers
		UBYTE	prv_saver
		LABEL	prv_SIZEOF

	IFLT VARS_SIZEOF-prv_SIZEOF
	FAIL	VARS_SIZEOF is too small for PreludeVars
	ENDC

	CNOP 0,4
prelude_driver	dc.l	prelude_name
		dc.l	prelude_init
		dc.l	prelude_exts
		dc.l	_vars+prv_mem
		dc.l	prelude_exit
		dc.l	prelude_play
		dc.l	prelude_stop
		dc.l	prelude_suspend
		dc.l	prelude_resume
		dc.l	prelude_volume
		dc.l	prelude_irq

;----------------------------------------
; detect and init Prelude/MPEGit
; IN:	-
; OUT:	d0 = LONG WAUDINIT_*
;	a0 = CPTR error message

prelude_init	movem.l	d1-d7/a2-a3/a6,-(a7)	;d1 = stack space for trace args
		lea	(_vars,pc),a3		;A3 = vars
		bsr	preli_findcard
		lea	(prelude_trc_nocard,pc),a0
		tst.l	d0
		beq	.nohw
		move.l	d0,(prv_base,a3)
		move.l	d0,(a7)
		lea	(prelude_trc_card,pc),a0
		move.l	a7,a1
		bsr	_trace
	;the decoder must not be used by mhimpegit.library, must be checked
	;before the I2C lines are changed
		bsr	preli_inuse
		beq	.free
		lea	(prelude_err_inuse,pc),a0
		bra	.error
.free		move.l	(prv_base,a3),a0
		bsr	preli_detect
		lea	(prelude_trc_nompeg,pc),a0
		beq	.nohw
	;stream fifo
		move.l	(prv_base,a3),a0
		bsr	preli_fifosize
		move.l	d0,(a7)
		lea	(prelude_trc_fifo,pc),a0
		move.l	a7,a1
		bsr	_trace
	;decoder
		bsr	preli_getclock
		move.l	(prv_clock,a3),(a7)
		lea	(prelude_trc_clock,pc),a0
		move.l	a7,a1
		bsr	_trace
		move.l	(prv_base,a3),a0
		bsr	preli_masinit
		beq	.masok
		lea	(prelude_err_mas,pc),a0
		bra	.error
.masok
	;mixer, muted until a track starts
		moveq	#PRC_AUX1L,d0
		bsr	preli_codecread
		move.b	d0,(prv_savel,a3)
		moveq	#PRC_AUX1R,d0
		bsr	preli_codecread
		move.b	d0,(prv_saver,a3)
		move.b	#PRC_0DB,(prv_vol,a3)
		move.b	#PRC_MUTE,(prv_mute,a3)
		bsr	preli_setvol
		lea	(prelude_trc_ok,pc),a0
		sub.l	a1,a1
		bsr	_trace
	;the card interrupt is INT6, waud_irq must be called on level 6
		lea	(_base+waud_flags,pc),a0
		or	#WAUDF_INT6,(a0)
		moveq	#WAUDINIT_OK,d0
		bra	.end

.nohw		sub.l	a1,a1
		bsr	_trace
		moveq	#WAUDINIT_NOHW,d0
		bra	.end

.error		move.l	a0,d2
		sub.l	a1,a1
		bsr	_trace
		move.l	d2,a0
		moveq	#WAUDINIT_ERROR,d0
.end		movem.l	(a7)+,_MOVEMREGS
		rts

;----------------------------------------
; search the board and set the memory list
; IN:	a3 = APTR vars
; OUT:	d0 = APTR board address or 0
;	d1/a0-a1 destroyed

preli_findcard	movem.l	d2/a6,-(a7)
		moveq	#0,d2
		move.l	(4),a6
		lea	(prelude_expname,pc),a1
		moveq	#0,d0
		jsr	(_LVOOpenLibrary,a6)
		tst.l	d0
		beq	.end
		move.l	d0,a6
		sub.l	a0,a0
		move.l	#PRL_MANUFACTURER,d0
		moveq	#PRL_PRODUCT,d1
		jsr	(_LVOFindConfigDev,a6)
		tst.l	d0
		beq	.close
		move.l	d0,a0
		move.l	(cd_BoardAddr,a0),d2
		lea	(prv_mem,a3),a1
		move.l	d2,(a1)+		;start
		move.l	(cd_BoardSize,a0),d0
		add.l	d2,d0
		subq.l	#1,d0
		move.l	d0,(a1)+		;end
		moveq	#WAUDMEM_NCS,d0
		move.l	d0,(a1)+		;flags
		clr.l	(a1)
.close		move.l	a6,a1
		move.l	(4),a6
		jsr	(_LVOCloseLibrary,a6)
.end		move.l	d2,d0
		movem.l	(a7)+,_MOVEMREGS
		rts

;----------------------------------------
; check if mhimpegit.library is opened
; OUT:	d0 = LONG <>0 if in use, flags set
;	d1/a0-a1 destroyed

preli_inuse	move.l	a6,-(a7)
		move.l	(4),a6
		jsr	(_LVOForbid,a6)
		lea	(LibList,a6),a0
		lea	(prelude_mhiname,pc),a1
		jsr	(_LVOFindName,a6)
		tst.l	d0
		beq	.end
		move.l	d0,a0
		moveq	#0,d0
		move	(LIB_OPENCNT,a0),d0
.end		jsr	(_LVOPermit,a6)		;preserves all registers
		move.l	(a7)+,a6
		tst.l	d0
		rts

;----------------------------------------
; check if the MPEGit module is present, both I2C lines must follow
; IN:	a0 = APTR card base
; OUT:	d0 = LONG <>0 if present, flags set
;	d1 destroyed

preli_detect	move	#PRIF_SCL|PRIF_SDA,d0
		bsr	.check
		bne	.no
		moveq	#0,d0			;via low level, no floating bus
		bsr	.check
		bne	.no
		move	#PRIF_SCL|PRIF_SDA,d0
		bsr	.check
		bne	.no
		move	#PRIF_SCL,d0
		bsr	.check
		bne	.no
		move	#PRIF_SDA,d0
		bsr	.check
		bne	.no
		bsr	preli_i2cstop
		moveq	#1,d0
		rts
.no		bsr	preli_i2cstop
		moveq	#0,d0
		rts

.check		bsr	preli_lines
		move.b	(PRR_I2C,a0),d1
		eor.b	d0,d1
		and.b	#PRIF_SCL|PRIF_SDA,d1
		rts

;----------------------------------------
; detect fifo size by filling it until it does not want data anymore
; IN:	a0 = APTR card base
;	a3 = APTR vars
; OUT:	d0 = ULONG bytes accepted
;	d1/a1 destroyed

preli_fifosize	movem.l	a0/a6,-(a7)
		move.l	(4),a6
		jsr	(_LVODisable,a6)	;preserves all registers
		lea	(PRR_MPEG,a0),a1
		move.l	#PRL_FIFOMAX,d1
		moveq	#0,d0
.fill		tst.b	(a1)
		bpl	.full
		st	(a1)
		addq.l	#1,d0
		cmp.l	d1,d0
		bne	.fill
.full		move.l	#256,d1
.size		cmp.l	d1,d0
		bls	.set
		add.l	d1,d1
		cmp.l	#8192,d1
		bne	.size
.set		move.l	d1,(prv_fifo,a3)
		lsr.l	#1,d1
		cmp.l	#PRL_CHUNKMAX,d1
		bls	.setchunk
		move.l	#PRL_CHUNKMAX,d1
.setchunk	move.l	d1,(prv_chunk,a3)
		jsr	(_LVOEnable,a6)		;preserves all registers
		movem.l	(a7)+,_MOVEMREGS
		rts

;----------------------------------------
; get clock of the decoder from ENV:Prelude/MPEGitClock, in MHz with
; decimals (e.g. 14.725), same variable as used by prelude.library
; IN:	a3 = APTR vars
; OUT:	-
;	d0-d1/a0-a1 destroyed

preli_getclock	movem.l	d2-d5/a6,-(a7)
		move.l	#PRM_CLOCK,(prv_clock,a3)
		move.l	(4),a6
		lea	(prelude_dosname,pc),a1
		moveq	#36,d0			;GetVar is V36
		jsr	(_LVOOpenLibrary,a6)
		tst.l	d0
		beq	.end
		move.l	d0,a6
		lea	(prelude_envclock,pc),a0
		move.l	a0,d1
		lea	(prv_buf,a3),a0
		move.l	a0,d2
		moveq	#16,d3
		moveq	#0,d4
		jsr	(_LVOGetVar,a6)
		move.l	d0,d5
		move.l	a6,a1
		move.l	(4),a6
		jsr	(_LVOCloseLibrary,a6)
		tst.l	d5
		ble	.end
	;convert to Hz
		lea	(prv_buf,a3),a0
		moveq	#0,d0			;D0 = value
		moveq	#6,d3			;D3 = decimals left
		moveq	#0,d4			;D4 = point found
.char		moveq	#0,d1
		move.b	(a0)+,d1
		cmp.b	#".",d1
		bne	.digit
		tst	d4
		bne	.scale
		moveq	#1,d4
		bra	.char
.digit		sub.b	#"0",d1
		cmp.b	#9,d1
		bhi	.scale
		tst	d4
		beq	.add
		subq	#1,d3
		bmi	.check			;more than 6 decimals, ignore them
.add		bsr	.mul10
		add.l	d1,d0
		cmp.l	#PRM_CLOCKMAX,d0
		bls	.char
		bra	.end			;invalid
.scale		subq	#1,d3
		bmi	.check
		bsr	.mul10
		cmp.l	#PRM_CLOCKMAX,d0
		bls	.scale
		bra	.end			;invalid
.check		cmp.l	#PRM_CLOCKMIN,d0
		blo	.end
		move.l	d0,(prv_clock,a3)
.end		movem.l	(a7)+,_MOVEMREGS
		rts

.mul10		add.l	d0,d0
		move.l	d0,d2
		lsl.l	#2,d0
		add.l	d2,d0
		rts

;----------------------------------------
; reset the decoder, set PLL and volume, same sequence as prelude.library
; called with operating system active (CIA busy wait allowed)
; IN:	a0 = APTR card base
;	a3 = APTR vars
; OUT:	d0 = LONG 0 = success (Z-flag set)
;	d1/a1 destroyed

preli_masinit	movem.l	d2-d5,-(a7)
		moveq	#20,d0
		bsr	preli_delay
		lea	(preli_m_reset,pc),a1
		moveq	#4,d0
		bsr	preli_i2cwrite
		bne	.end
		moveq	#20,d0
		bsr	preli_delay
		move.l	#PRM_PLL48,d0
		bsr	preli_pll
		move.l	d0,d3			;D3 = PLL offset 48 kHz
		move.l	#PRM_PLL44,d0
		bsr	preli_pll
		move.l	d0,d4			;D4 = PLL offset 44.1 kHz
		moveq	#0,d5			;D5 = errors
		move	#$a0,d2			;D2 = memory D0
		move	#$32d,d1
		move.l	d3,d0
		bsr	.write
		move	#$32e,d1
		move.l	d4,d0
		bsr	.write
		lea	(preli_m_run1,pc),a1
		moveq	#4,d0
		bsr	preli_i2cwrite
		or.l	d0,d5
		moveq	#20,d0
		bsr	preli_delay
		move	#$32d,d1
		move.l	d3,d0
		bsr	.write
		move	#$36d,d1
		move.l	d3,d0
		bsr	.write
		move	#$32e,d1
		move.l	d4,d0
		bsr	.write
		move	#$36e,d1
		move.l	d4,d0
		bsr	.write
		lea	(preli_m_run2,pc),a1
		moveq	#4,d0
		bsr	preli_i2cwrite
		or.l	d0,d5
	;decoder volume 0 dB, left -> left, right -> right
		move	#$b0,d2			;D2 = memory D1
		move	#$7f8,d1
		move.l	#$80000,d0
		bsr	.write
		move	#$7fb,d1
		move.l	#$80000,d0
		bsr	.write
		move.l	d5,d0
.end		movem.l	(a7)+,_MOVEMREGS
		rts

	;write a 20 bit word: d0 = value, d1 = address, d2 = memory
.write		lea	(prv_buf,a3),a1
		move.b	#$3a,(a1)+		;device
		move.b	#$68,(a1)+		;data write
		move.b	d2,(a1)+
		clr.b	(a1)+
		clr.b	(a1)+
		move.b	#1,(a1)+		;count
		ror	#8,d1
		move.b	d1,(a1)+
		ror	#8,d1
		move.b	d1,(a1)+
		ror	#8,d0
		move.b	d0,(a1)+		;bits 15-8
		ror	#8,d0
		move.b	d0,(a1)+		;bits 7-0
		clr.b	(a1)+
		swap	d0
		and.b	#$f,d0
		move.b	d0,(a1)+		;bits 19-16
		lea	(prv_buf,a3),a1
		moveq	#12,d0
		bsr	preli_i2cwrite
		or.l	d0,d5
		rts

preli_m_reset	dc.b	$3a,$6a,$00,$01
preli_m_run1	dc.b	$3a,$68,$0f,$cb
preli_m_run2	dc.b	$3a,$68,$04,$75

;----------------------------------------
; calculate PLL offset: (frequency / clock - 13) * 2^19, rounded
; IN:	d0 = ULONG frequency
;	a3 = APTR vars
; OUT:	d0 = LONG offset
;	d1 destroyed

preli_pll	movem.l	d2-d4,-(a7)
		move.l	(prv_clock,a3),d2
		moveq	#0,d1			;D1 = quotient
.int		sub.l	d2,d0
		blo	.intend
		addq.l	#1,d1
		bra	.int
.intend		add.l	d2,d0			;D0 = remainder
		moveq	#20-1,d3
.frac		add.l	d1,d1
		add.l	d0,d0
		cmp.l	d2,d0
		blo	.next
		sub.l	d2,d0
		addq.l	#1,d1
.next		dbf	d3,.frac
		addq.l	#1,d1			;round
		lsr.l	#1,d1
		move.l	d1,d0
		sub.l	#13<<19,d0
		movem.l	(a7)+,_MOVEMREGS
		rts

;----------------------------------------
; I2C write transfer
; IN:	d0 = UWORD number of bytes including the device address
;	a0 = APTR  card base
;	a1 = APTR  bytes
; OUT:	d0 = LONG  0 = success, -1 = no acknowledge or bus hangs, flags set
;	d1/a1 destroyed

preli_i2cwrite	movem.l	d2-d5,-(a7)
		move	d0,d4
		subq	#1,d4			;D4 = byte counter
		moveq	#-1,d5			;D5 = result
	;start condition
		move	#PRIF_SCL|PRIF_SDA,d0
		bsr	preli_lines
		move	#PRIF_SCL,d0
		bsr	preli_lines
		moveq	#0,d0
		bsr	preli_lines
.byte		move.b	(a1)+,d2
		moveq	#8-1,d3
.bit		moveq	#0,d0
		add.b	d2,d2
		bcc	.zero
		moveq	#PRIF_SDA,d0
.zero		bsr	preli_lines		;data valid while clock is low
		bsr	preli_clockhigh
		bne	.stop
		bclr	#PRIB_SCL,d0
		bsr	preli_lines
		dbf	d3,.bit
	;acknowledge
		moveq	#PRIF_SDA,d0
		bsr	preli_lines
		bsr	preli_clockhigh
		bne	.stop
		btst	#PRIB_SDA,(PRR_I2C,a0)
		bne	.stop
		moveq	#PRIF_SDA,d0
		bsr	preli_lines
		dbf	d4,.byte
		moveq	#0,d5
.stop		moveq	#0,d0
		bsr	preli_lines
		bsr	preli_i2cstop
		move.l	d5,d0
		movem.l	(a7)+,_MOVEMREGS
		rts

	;stop condition: SDA rises while SCL is high, d0 destroyed
preli_i2cstop	moveq	#0,d0
		bsr	preli_lines
		move	#PRIF_SCL,d0
		bsr	preli_lines
		move	#PRIF_SCL|PRIF_SDA,d0
		bra	preli_lines

	;set clock high and wait until the decoder releases it
	;IN/OUT: d0 = lines, Z-flag set on success
preli_clockhigh	bset	#PRIB_SCL,d0
		bsr	preli_lines
		movem.l	d0-d1,-(a7)
		moveq	#110-1,d1		;ms
.wait		btst	#PRIB_SCL,(PRR_I2C,a0)
		bne	.ok
		moveq	#1,d0
		bsr	preli_delay
		dbf	d1,.wait
		moveq	#-1,d0
		bra	.end
.ok		moveq	#0,d0
.end		movem.l	(a7)+,_MOVEMREGS	;movem keeps the flags
		rts

;----------------------------------------
; set I2C lines
; IN:	d0 = UBYTE PRIF_*
;	a0 = APTR  card base
; OUT:	-
;	all registers preserved

preli_lines	move.l	d1,-(a7)
		move.b	(PRR_I2C,a0),d1
		and.b	#$3f,d1
		or.b	d0,d1
		move.b	d1,(PRR_I2C,a0)
		moveq	#8-1,d1			;~10 us
.wait		tst.b	($bfe001)
		dbf	d1,.wait
		move.l	(a7)+,d1
		rts

;----------------------------------------
; delay, CIA-A busy wait, only with operating system active
; IN:	d0 = UWORD milliseconds
; OUT:	-
;	d0 destroyed

preli_delay	move.l	d1,-(a7)
		subq	#1,d0
.ms		move	#714,d1			;~1.4 us per CIA access
.wait		tst.b	($bfe001)
		dbf	d1,.wait
		dbf	d0,.ms
		move.l	(a7)+,d1
		rts

;----------------------------------------
; free Prelude
; if AUX1 will be audible after restoring it, the rest of the track in the fifo
; is replaced by silence before
; the fifo is filled with interrupts disabled, because INT6 may be raised
; permanently while it is empty and the interrupt servers of the operating system
; would slow down the filling so much that it stays empty
; IN:	-
; OUT:	-

prelude_exit	movem.l	d1-d2/a3/a6,-(a7)
		lea	(_vars,pc),a3
		move.l	(prv_base,a3),a0
		move.b	(prv_savel,a3),d0
		and.b	(prv_saver,a3),d0
		bmi	.restore		;both channels were muted
		move	(prv_state,a3),d0
		beq	.restore		;PRST_IDLE
		cmp	#PRST_FINISHED,d0
		beq	.restore
		move.b	#PRC_MUTE,(prv_mute,a3)
		bsr	preli_setvol
		bsr	preli_silence
		move	#PRST_TAIL,(prv_state,a3)
		move	#PRL_EXITWAIT-1,d2
		move.l	(4),a6
.wait		jsr	(_LVODisable,a6)	;preserves all registers
		bsr	preli_fill
		jsr	(_LVOEnable,a6)		;preserves all registers
		tst.l	d0			;WAUDIRQF_FINISHED
		bne	.restore
		moveq	#1,d0
		bsr	preli_delay
		dbf	d2,.wait
.restore	moveq	#PRC_AUX1L,d0
		move.b	(prv_savel,a3),d1
		bsr	preli_codecwrite
		moveq	#PRC_AUX1R,d0
		move.b	(prv_saver,a3),d1
		bsr	preli_codecwrite
	;trace statistics
		move.l	(prv_bytes,a3),-(a7)
		move.l	(prv_capped,a3),-(a7)
		move.l	(prv_noreqi,a3),-(a7)
		move.l	(prv_noreqs,a3),-(a7)
		move.l	(prv_ciai,a3),-(a7)
		move.l	(prv_cias,a3),-(a7)
		move.l	(prv_irqs,a3),-(a7)
		move.l	(prv_plays,a3),-(a7)
		lea	(prelude_trc_stat,pc),a0
		move.l	a7,a1
		bsr	_trace
		add	#8*4,a7
		movem.l	(a7)+,_MOVEMREGS
		rts

;----------------------------------------
; start playing
; if the previous track has reached its end there is only silence in the fifo
; and the new track is appended, otherwise the fifo may contain old data and
; silent frames are fed while muted
; IN:	d0 = ULONG length
;	d1 = ULONG flags
;	a0 = APTR  audio data
; OUT:	-

prelude_play	move.l	a3,-(a7)
		lea	(_vars,pc),a3
		addq.l	#1,(prv_plays,a3)
		sf	(prv_finpend,a3)
		move.l	d1,(prv_flags,a3)
		bsr	preli_scan
		move.l	(prv_base,a3),a0
		cmp	#PRST_FINISHED,(prv_state,a3)
		beq	.append
		move.b	#PRC_MUTE,(prv_mute,a3)
		bsr	preli_setvol
		bsr	preli_silence
		move	#PRST_PREFIX,(prv_state,a3)
		bra	.fill
.append		move	#PRST_PLAY,(prv_state,a3)
.fill		bsr	preli_fillpend
		move.l	(a7)+,a3
		rts

;----------------------------------------
; stop playing, the rest in the fifo is played muted
; silent frames are fed until the next track starts, because the module raises
; INT6 permanently for some time if the fifo runs empty
; IN:	-
; OUT:	-

prelude_stop	move.l	a3,-(a7)
		lea	(_vars,pc),a3
		sf	(prv_finpend,a3)
		tst	(prv_state,a3)		;PRST_IDLE
		beq	.end
		cmp	#PRST_FINISHED,(prv_state,a3)
		beq	.end			;only silence in the fifo
		move	#PRST_STOPPED,(prv_state,a3)
		move.l	(prv_base,a3),a0
		move.b	#PRC_MUTE,(prv_mute,a3)
		bsr	preli_setvol
.end		move.l	(a7)+,a3
		rts

;----------------------------------------
; suspend/resume
; the interrupt of the card cannot be disabled, while the operating system is
; active the fifo plays out, on resume it must be filled again to get the next
; interrupt
; IN:	-
; OUT:	-

prelude_suspend	rts

prelude_resume	move.l	a3,-(a7)
		lea	(_vars,pc),a3
		move.l	(prv_base,a3),a0
	;at the end feed all silent frames again, otherwise the fifo may not be
	;filled enough to cause the interrupt which reports the end
		cmp	#PRST_TAIL,(prv_state,a3)
		bne	.fill
		bsr	preli_silence
.fill		bsr	preli_fillpend
		move.l	(a7)+,a3
		rts

	;fill, the end of the track is reported by the next interrupt
preli_fillpend	bsr	preli_fill
		tst.l	d0
		beq	.rts
		st	(prv_finpend,a3)
.rts		rts

;----------------------------------------
; set volume
; IN:	d0 = ULONG volume 0..$7fff
; OUT:	-

prelude_volume	movem.l	d2/a3,-(a7)
		lea	(_vars,pc),a3
		move	#PRC_MUTE,d1
		and	#$7fff,d0
		beq	.set
		moveq	#PRC_0DB,d1
		lea	(preli_voltab,pc),a0
		moveq	#23-1,d2
.search		cmp	(a0)+,d0
		bhs	.set
		addq	#1,d1
		dbf	d2,.search
.set		move.b	d1,(prv_vol,a3)
		move.l	(prv_base,a3),a0
		bsr	preli_setvol
		movem.l	(a7)+,_MOVEMREGS
		rts

	;lowest volume for each attenuation step of 1.5 dB
preli_voltab	dc.w	30057,25290,21279,17904,15065,12675,10665,8974
		dc.w	7550,6353,5345,4498,3784,3184,2679,2254
		dc.w	1897,1596,1343,1130,951,800,673

;----------------------------------------
; interrupt routine, called on each level 6 interrupt (WAUDF_INT6)
; if the fifo does not want data it is unknown if the card or CIA-B has caused
; the interrupt; CIA-B keeps INT6 asserted until its icr is read, so interrupts
; of unknown origin are claimed (WAUDIRQF_HANDLED) and occur again immediately
; while INT6 is asserted, they are passed to the installed program only if INT6
; persists for PRL_PERSIST raster lines and has repeated PRL_REPEATS times after
; that (only the bits 0-7 of the raster line are compared, so a single interrupt
; some frames later may look like a repeat, therefore several ones are required)
; IN:	-
; OUT:	d0 = ULONG WAUDIRQF_*

prelude_irq	move.l	a3,-(a7)
		lea	(_vars,pc),a3
		move.l	(prv_base,a3),a0
		tst.b	(prv_finpend,a3)
		bne	.pending
		move	(prv_state,a3),d0
		beq	.other			;PRST_IDLE
		tst.b	(PRR_MPEG,a0)
		bpl	.other
		addq.l	#1,(prv_irqs,a3)
		bsr	preli_fill
		sf	(prv_claimed,a3)
		or	#WAUDIRQF_HANDLED,d0
		bra	.end
.other		lea	(prv_noreqi,a3),a1	;A1 = counter
		subq	#PRST_PREFIX,d0
		cmp	#PRST_TAIL-PRST_PREFIX,d0
		bhi	.line
		subq.l	#prv_noreqi-prv_noreqs,a1
.line		move.b	($dff006),d1		;vhposr, raster line bits 0-7
	;repeated immediately
		move.b	d1,d0
		sub.b	(prv_line,a3),d0
		move.b	d1,(prv_line,a3)
		tst.b	(prv_claimed,a3)
		beq	.first
		cmp.b	#PRL_REPEAT,d0
		bhi	.first
		sub.b	(prv_first,a3),d1
		cmp.b	#PRL_PERSIST,d1
		blo	.handled
		subq.b	#1,(prv_repeats,a3)
		bne	.handled
		sf	(prv_claimed,a3)
		subq.l	#1,(a1)
		addq.l	#1,(prv_cias-prv_noreqs,a1)
		moveq	#0,d0
		bra	.end
.first		move.b	d1,(prv_first,a3)
		st	(prv_claimed,a3)
		move.b	#PRL_REPEATS,(prv_repeats,a3)
		addq.l	#1,(a1)
.handled	moveq	#WAUDIRQF_HANDLED,d0
		bra	.end
	;report the end, a data request of the card must be served, an interrupt
	;of CIA-B is not lost because it keeps INT6 asserted
.pending	sf	(prv_finpend,a3)
		tst.b	(PRR_MPEG,a0)
		bpl	.finished
		addq.l	#1,(prv_irqs,a3)
		bsr	preli_fill
.finished	moveq	#WAUDIRQF_FINISHED|WAUDIRQF_HANDLED,d0
.end		move.l	(a7)+,a3
		rts

;----------------------------------------
; fill the fifo in chunks until it does not want data anymore
; depending on prv_state with:
;   PRST_PREFIX	silent frames, then unmute and switch to PRST_PLAY
;   PRST_PLAY	audio data, at the end continue at the start (WHDLAUDF_LOOP)
;		or switch to PRST_TAIL
;   PRST_TAIL	silent frames, at the end WAUDIRQF_FINISHED is returned
;   PRST_FINISHED, PRST_STOPPED	whole silent frames
;   PRST_IDLE	nothing
; IN:	a0 = APTR  card base
;	a3 = APTR  vars
; OUT:	d0 = ULONG WAUDIRQF_*
;	d1/a1 destroyed

preli_fill	movem.l	d2-d5/a2,-(a7)
		moveq	#0,d4			;D4 = rc
		moveq	#PRL_CHUNKS,d5		;D5 = chunks left
		lea	(PRR_MPEG,a0),a2	;A2 = fifo
.chunk		tst.b	(a2)
		bpl	.end			;enough data
		subq	#1,d5
		bmi	.capped
		move.l	(prv_chunk,a3),d2	;D2 = bytes left in chunk
.loop		tst.l	d2
		beq	.chunk
		move	(prv_state,a3),d0
		cmp	#PRST_PLAY,d0
		beq	.play
		cmp	#PRST_PREFIX,d0
		beq	.silence
		cmp	#PRST_TAIL,d0
		beq	.silence
		tst	d0
		beq	.end

	;not playing, only whole frames so that a track can be appended anytime
		move.l	(prv_chunk,a3),d2
		divu	(prv_framelen,a3),d2
		tst	d2
		bne	.frames
		moveq	#1,d2
.frames		mulu	(prv_framelen,a3),d2
		move.l	d2,(prv_silence,a3)
		clr	(prv_framepos,a3)
	;fall through

	;silent frames, the first bytes are stored, all others are $ff
.silence	move.l	(prv_silence,a3),d3
		cmp.l	d2,d3
		bls	.sil_cnt
		move.l	d2,d3			;D3 = bytes to write, never 0
.sil_cnt	sub.l	d3,d2
		sub.l	d3,(prv_silence,a3)
		add.l	d3,(prv_bytes,a3)
		move	(prv_framepos,a3),d1
		subq	#1,d3
.sil_loop	moveq	#-1,d0
		cmp	#PRL_HDRSIZE,d1
		bhs	.sil_write
		move.l	(prv_frame,a3),a1
		move.b	(a1,d1.w),d0
.sil_write	move.b	d0,(a2)
		addq	#1,d1
		cmp	(prv_framelen,a3),d1
		blo	.sil_next
		moveq	#0,d1
.sil_next	dbf	d3,.sil_loop
		move	d1,(prv_framepos,a3)
		tst.l	(prv_silence,a3)
		bne	.loop
		cmp	#PRST_TAIL,(prv_state,a3)
		beq	.finished
		cmp	#PRST_PREFIX,(prv_state,a3)
		bne	.chunk
	;all old data has left the fifo
		clr.b	(prv_mute,a3)
		bsr	preli_setvol
		move	#PRST_PLAY,(prv_state,a3)
		bra	.loop
.finished	move	#PRST_FINISHED,(prv_state,a3)
		moveq	#WAUDIRQF_FINISHED,d4
		bra	.chunk

	;audio data
.play		move.l	(prv_ptr,a3),a1
		move.l	(prv_end,a3),d3
		sub.l	a1,d3			;D3 = remaining bytes
		beq	.stream_end
		cmp.l	d2,d3
		bls	.cnt
		move.l	d2,d3
.cnt		sub.l	d3,d2
		add.l	d3,(prv_bytes,a3)
		subq	#1,d3			;prv_chunk is less than 64k
.copy		move.b	(a1)+,(a2)
		dbf	d3,.copy
		move.l	a1,(prv_ptr,a3)
		bra	.loop

	;end of audio data, on loop continue directly at the start
.stream_end	btst	#WHDLAUDB_LOOP,(prv_flags+3,a3)
		beq	.noloop
		move.l	(prv_start,a3),a1
		cmp.l	(prv_end,a3),a1
		beq	.noloop			;empty stream, avoid endless loop
		move.l	a1,(prv_ptr,a3)
		bra	.loop
.noloop		bsr	preli_silence
		move	#PRST_TAIL,(prv_state,a3)
		bra	.loop

.capped		addq.l	#1,(prv_capped,a3)
.end		move.l	d4,d0
		movem.l	(a7)+,_MOVEMREGS
		rts

;----------------------------------------
; prepare silent frames: a chunk is written only if the fifo wants data, so
; the fifo never contains more than prv_fifo+prv_chunk bytes (for prv_fifo at
; least PRL_SILENCEMIN is assumed) and all older data has been read by the
; decoder after writing as many silent bytes, one additional frame for the
; decoder itself
; IN:	a3 = APTR vars
; OUT:	-
;	d0-d1 destroyed

preli_silence	move.l	d2,-(a7)
		move.l	(prv_fifo,a3),d2
		cmp.l	#PRL_SILENCEMIN,d2
		bhs	.size
		move.l	#PRL_SILENCEMIN,d2
.size		add.l	(prv_chunk,a3),d2
		moveq	#0,d1
		move	(prv_framelen,a3),d1
		move.l	d1,d0			;one additional frame
.add		add.l	d1,d0
		sub.l	d1,d2
		bhi	.add
		move.l	d0,(prv_silence,a3)
		clr	(prv_framepos,a3)
		move.l	(a7)+,d2
		rts

;----------------------------------------
; set start and end of the audio data, skip ID3v2 and ID3v1 tags and select
; the silent frame matching the sample rate
; IN:	d0 = ULONG length
;	a0 = APTR  audio data
;	a3 = APTR  vars
; OUT:	-
;	d0-d1/a0-a1 destroyed

preli_scan	movem.l	d2-d3,-(a7)
		move.l	d0,d2			;D2 = length
		cmp.l	#128+10,d2
		blo	.set
	;ID3v1 at the end
		lea	(a0,d2.l),a1
		lea	(-128,a1),a1
		cmp.b	#"T",(a1)+
		bne	.nov1
		cmp.b	#"A",(a1)+
		bne	.nov1
		cmp.b	#"G",(a1)
		bne	.nov1
		sub.l	#128,d2
.nov1
	;ID3v2 at the start, size are 4 bytes with 7 bits each
		cmp.b	#"I",(a0)
		bne	.set
		cmp.b	#"D",(1,a0)
		bne	.set
		cmp.b	#"3",(2,a0)
		bne	.set
		moveq	#0,d0
		lea	(6,a0),a1
		moveq	#4-1,d3
.id3		lsl.l	#7,d0
		moveq	#$7f,d1
		and.b	(a1)+,d1
		or.l	d1,d0
		dbf	d3,.id3
		moveq	#10,d1
		add.l	d1,d0
		btst	#4,(5,a0)		;footer present
		beq	.nofoot
		add.l	d1,d0
.nofoot		cmp.l	d2,d0
		bhs	.set			;invalid
		add.l	d0,a0
		sub.l	d0,d2
.set		move.l	a0,(prv_start,a3)
		move.l	a0,(prv_ptr,a3)
		lea	(a0,d2.l),a1
		move.l	a1,(prv_end,a3)
	;sample rate, search the first frame header
		moveq	#6,d1			;D1 = frame index, default 44.1 kHz
		subq.l	#4,d2
		bmi	.found
		cmp.l	#4096,d2
		bls	.sync
		move	#4096,d2
.sync		cmp.b	#$ff,(a0)+
		bne	.next
		move.b	(a0),d0
		move.b	d0,d3
		and	#$e6,d3
		cmp	#$e2,d3			;sync and layer 3
		bne	.next
		move.b	(1,a0),d3
		lsr.b	#2,d3
		and	#3,d3			;D3 = rate
		cmp	#3,d3
		beq	.next
		lsr.b	#3,d0
		and	#3,d0			;version 0=2.5 2=2 3=1
		beq	.v25
		subq	#1,d0
		beq	.next			;reserved
.v25		move	d0,d1			;0=2.5 1=2 2=1
		add	d0,d0
		add	d0,d1
		add	d3,d1
		bra	.found
.next		dbf	d2,.sync
.found		mulu	#PRL_HDRSIZE+2,d1
		lea	(preli_frames,pc),a0
		add.l	d1,a0
		move	(a0)+,(prv_framelen,a3)
		move.l	a0,(prv_frame,a3)
		movem.l	(a7)+,_MOVEMREGS
		rts

;----------------------------------------
; set mixer volume from prv_vol and prv_mute
; IN:	a0 = APTR card base
;	a3 = APTR vars
; OUT:	-
;	d0-d1 destroyed

preli_setvol	move.b	(prv_vol,a3),d1
		or.b	(prv_mute,a3),d1
		moveq	#PRC_AUX1L,d0
		bsr	preli_codecwrite
		moveq	#PRC_AUX1R,d0
	;fall through

;----------------------------------------
; write/read codec register
; IN:	d0 = UBYTE register
;	d1 = UBYTE value (write)
;	a0 = APTR  card base
; OUT:	d0 = UBYTE value (read)
;	other registers preserved

preli_codecwrite
		bsr	preli_codecwait
		move.b	d0,(PRR_INDEX,a0)
		move.b	d0,(PRR_INDEX,a0)
		bsr	preli_codecwait
		move.b	d1,(PRR_DATA,a0)
		move.b	d1,(PRR_DATA,a0)
		rts

preli_codecread	bsr	preli_codecwait
		move.b	d0,(PRR_INDEX,a0)
		move.b	d0,(PRR_INDEX,a0)
		bsr	preli_codecwait
		move.b	(PRR_DATA,a0),d0
		rts

preli_codecwait	move.l	d0,-(a7)
		move	#$400-1,d0
.wait		btst	#PRSB_READY,(PRR_STATUS,a0)
		dbne	d0,.wait
		move.l	(a7)+,d0
		rts

;----------------------------------------
; silent frames (layer 3, mono) from prelude.library, one for each sample
; rate: length and first PRL_HDRSIZE bytes, all following bytes are $ff

	EVEN
preli_frames
		dc.w	52			;11.025 kHz
		dc.b	$ff,$e3,$10,$c4,$00,$00,$00,$02,$5b,$20,$00,$00,$00,$ff,$ff,$ff
		dc.b	$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff
		dc.w	48			;12 kHz
		dc.b	$ff,$e3,$14,$c4,$00,$00,$00,$02,$5b,$20,$00,$00,$00,$ff,$ff,$ff
		dc.b	$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff
		dc.w	72			;8 kHz
		dc.b	$ff,$e3,$18,$c4,$00,$00,$00,$02,$5b,$20,$00,$00,$00,$ff,$ff,$ff
		dc.b	$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff
		dc.w	78			;22.05 kHz
		dc.b	$ff,$f3,$30,$c4,$00,$00,$00,$02,$5b,$20,$00,$00,$00,$ff,$ff,$ff
		dc.b	$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff
		dc.w	72			;24 kHz
		dc.b	$ff,$f3,$34,$c4,$00,$00,$00,$02,$5b,$20,$00,$00,$00,$ff,$ff,$ff
		dc.b	$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff
		dc.w	72			;16 kHz
		dc.b	$ff,$f3,$28,$c4,$00,$00,$00,$02,$5b,$20,$00,$00,$00,$ff,$ff,$ff
		dc.b	$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff
		dc.w	156			;44.1 kHz
		dc.b	$ff,$fb,$30,$c4,$00,$00,$00,$00,$01,$2c,$00,$00,$00,$00,$00,$00
		dc.b	$25,$80,$00,$00,$00,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff
		dc.w	144			;48 kHz
		dc.b	$ff,$fb,$34,$c4,$00,$00,$00,$00,$01,$2c,$00,$00,$00,$00,$00,$00
		dc.b	$25,$80,$00,$00,$00,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff
		dc.w	216			;32 kHz
		dc.b	$ff,$fb,$38,$c4,$00,$00,$00,$00,$01,$2c,$00,$00,$00,$00,$00,$00
		dc.b	$25,$80,$00,$00,$00,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff

;----------------------------------------

prelude_name		dc.b	"Prelude/MPEGit",0
prelude_exts		dc.b	"mp3",0
			dc.b	0
prelude_expname		dc.b	"expansion.library",0
prelude_dosname		dc.b	"dos.library",0
prelude_mhiname		dc.b	"mhimpegit.library",0
prelude_envclock	dc.b	"Prelude/MPEGitClock",0
prelude_trc_nocard	dc.b	"Prelude: no card found",0
prelude_trc_card	dc.b	"Prelude: card found at $%lx",0
prelude_trc_nompeg	dc.b	"Prelude: no MPEGit module found",0
prelude_trc_fifo	dc.b	"Prelude: MPEGit found, fifo accepts %ld bytes",0
prelude_trc_clock	dc.b	"Prelude: decoder clock %ld Hz",0
prelude_trc_ok		dc.b	"Prelude: decoder initialized",0
prelude_trc_stat	dc.b	"Prelude: plays=%ld irqs=%ld cia=%ld/%ld noreq=%ld/%ld capped=%ld bytes=%ld",0
prelude_err_inuse	dc.b	"Prelude: MPEGit is in use (MHI)",0
prelude_err_mas		dc.b	"Prelude: MPEG decoder is not responding",0
	EVEN
