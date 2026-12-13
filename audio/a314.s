;*---------------------------------------------------------------------------
;  :Module.	a314.s
;  :Contents.	A314TD driver for the WHDLoad audio plugin WHDLoad.Audio
;		the Raspberry Pi of the A314 decodes (pimhi.py, mpg123/ffmpeg)
;		and plays on its own sound card (e.g. a USB card)
;  :Author.	Claude & GT76
;  :History.	11.12.26 created
;  :Copyright.	Public Domain
;  :Language.	68000 Assembler
;  :Translator.	Barfly, Vasm
;---------------------------------------------------------------------------*
; included by WHDLoad.Audio.asm, the variables are located at _vars
;
; how it works
; - a314.device has set up the com area (two 256 byte rings plus 4 index
;   bytes in A314 memory), its address is at a314.device base + 40
; - the plugin uses this com area directly with its own stream id 254
;   (a314.device uses odd ids only), the Pi side (a314d, pimhi.py) is the
;   same as for mhia314.library: 'O' output, 'V' volume, 'P' play, 'S' stop,
;   'D' addr.l len.w = chunk in A314 memory, answers 'K' (chunk taken) and
;   'I' (everything played out), 'Q' asks pimhi.py to report 'I' again
; - init (operating system active): the stream is connected with interrupts
;   disabled, so that a314.device does not see the answers
; - the Pi raises INT2 when it writes into the r2a ring (A_ENABLE =
;   A_EVENT_R2A_TAIL, as left by a314.device), WHDLoad calls a314_irq
; - the audio data is copied in chunks into two staging buffers in A314
;   memory (allocated in init: the Pi can only read A314 memory), at most
;   two chunks are in flight
; - while the operating system is active (suspend/resume) a314.device may
;   consume our answers, on resume the chunks in flight count as taken and
;   'Q' is sent
; note: unlike the plugin interface says, this driver allocates memory in
; waud_init (2x8 KB A314 memory) and frees it in waud_exit, there is no other
; way to get memory the Pi can read

	IFND EXEC_EXECBASE_I
	INCLUDE	exec/execbase.i
	ENDC
	IFND EXEC_MEMORY_I
	INCLUDE	exec/memory.i
	ENDC

A3_CP			= $dc0000	;clock port of the A314TD
A3_NIB_REVENTS		= 4*12+3	;CMEM R_EVENTS
A3_NIB_REGD		= 4*13+3	;register D, bit 3 = CMEM bank
A3_NIB_AEVENTS		= 4*14+3	;CMEM A_EVENTS (read clears)
A3_NIB_AENABLE		= 4*15+3	;CMEM A_ENABLE
A3_REV_A2R_TAIL		= 1
A3_REV_R2A_HEAD		= 2
A3_AEV_R2A_TAIL		= 1

A3_CA_A2R_TAIL		= 0
A3_CA_R2A_HEAD		= 1
A3_CA_R2A_TAIL		= 2
A3_CA_A2R_HEAD		= 3
A3_CA_A2R		= 4
A3_CA_R2A		= 260
A3_CA_SIZE		= 516

A3_PKT_CONNECT		= 4
A3_PKT_CONNRESP		= 5
A3_PKT_DATA		= 6
A3_PKT_EOS		= 7
A3_PKT_RESET		= 8
A3_SID			= 254

A3_DEV_CA		= 40		;struct A314Device: ComArea pointer
A3_LVO_TRANSLATE	= -42		;TranslateAddressA314
A3_MEMF_A314		= 1<<7		;a314device/a314.h MEMF_A314
A3_MEMF			= A3_MEMF_A314|MEMF_CHIP|MEMF_PUBLIC
A3_CHUNK		= 8192
A3_MAXFLIGHT		= 2
A3_SPIN			= 20000		;max ring polls waiting for room
A3_CONNFRAMES		= 750		;15 s, a314d may start pimhi.py first

	;state
A3ST_IDLE		= 0
A3ST_PLAY		= 1		;data is sent
A3ST_DRAIN		= 2		;all data sent, waiting for 'I'
A3ST_FINISHED		= 3

	STRUCTURE	A314Vars,0
		APTR	a3v_dev			;a314.device
		APTR	a3v_ca			;com area
		APTR	a3v_stage		;2 staging buffers (cpu address)
		ULONG	a3v_st0			;A314 address of buffer 0
		ULONG	a3v_st1			;A314 address of buffer 1
		APTR	a3v_start		;audio data
		APTR	a3v_end
		APTR	a3v_ptr
		ULONG	a3v_flags		;WHDLAUDF_*
		ULONG	a3v_frames		;init only: frame counter
		ULONG	a3v_lastv
		UWORD	a3v_state		;A3ST_*
		UWORD	a3v_infl		;chunks in flight
		UWORD	a3v_skipk		;'K' of a stopped stream still to come
		UBYTE	a3v_conn		;0 = waiting, 1 = ok, 2 = refused
		UBYTE	a3v_idle		;'I' received
		UBYTE	a3v_dead		;stream reset by the Pi
		UBYTE	a3v_slot		;next staging buffer
		UBYTE	a3v_revents		;events to send to the Pi
		UBYTE	a3v_pad
		STRUCT	a3v_msg,8		;outgoing message
		STRUCT	a3v_mem,(3*3+1)*4	;memory list for WHDLoad
	;statistics, traced on exit
		ULONG	a3v_plays
		ULONG	a3v_irqs		;level 2 interrupts with A314 events
		ULONG	a3v_chunks
		ULONG	a3v_acks
		ULONG	a3v_idles
		ULONG	a3v_full		;send failed, ring full
		ULONG	a3v_other		;dropped packets of other streams
		ULONG	a3v_resumes
		LABEL	a3v_SIZEOF

	IFLT VARS_SIZEOF-a3v_SIZEOF
	FAIL	VARS_SIZEOF is too small for A314Vars
	ENDC

	CNOP 0,4
a314_driver	dc.l	a314_name
		dc.l	a314_init
		dc.l	amigus_exts		;ffmpeg/mpg123 on the Pi
		dc.l	_vars+a3v_mem
		dc.l	a314_exit
		dc.l	a314_play
		dc.l	a314_stop
		dc.l	a314_suspend
		dc.l	a314_resume
		dc.l	a314_volume
		dc.l	a314_irq

;----------------------------------------
; detect a314.device, allocate the staging buffers, connect to pimhi
; IN:	-
; OUT:	d0 = LONG WAUDINIT_*
;	a0 = CPTR error message

a314_init	movem.l	d1-d7/a2-a3/a6,-(a7)	;d1 = stack space for trace args
		lea	(_vars,pc),a3
		move.l	(4),a6
		jsr	(_LVOForbid,a6)
		lea	(DeviceList,a6),a0
		lea	(a314_devname,pc),a1
		jsr	(_LVOFindName,a6)
		move.l	d0,(a3v_dev,a3)
		jsr	(_LVOPermit,a6)
		move.l	(a3v_dev,a3),d0
		beq	.nohw
		move.l	d0,a0
		move.l	(A3_DEV_CA,a0),d0
		move.l	d0,(a3v_ca,a3)
		beq	.nohw
	;only the trapdoor model (a314-td.device: A314-500, A314-600) has the
	;com area pointer at this offset, the clockport model (a314-cp.device)
	;has the clockport address there (odd, $d8xxxx..$dbxxxx)
		btst	#0,d0
		bne	.model
		move.l	d0,(a7)
		lea	(a314_trc_ca,pc),a0
		move.l	a7,a1
		bsr	_trace
	;staging buffers
		move.l	#2*A3_CHUNK,d0
		move.l	#A3_MEMF,d1
		jsr	(_LVOAllocMem,a6)
		move.l	d0,(a3v_stage,a3)
		beq	.nomem
		move.l	d0,a0
		move.l	(a3v_dev,a3),a6
		jsr	(A3_LVO_TRANSLATE,a6)
		move.l	(4),a6
		move.l	d0,(a3v_st0,a3)
		cmp.l	#-1,d0
		beq	.nomem
		add.l	#A3_CHUNK,d0
		move.l	d0,(a3v_st1,a3)
	;connect with interrupts off, a314.device must not see the answers
		jsr	(_LVODisable,a6)
		bsr	a3i_connect
		move.l	d0,d7
		jsr	(_LVOEnable,a6)
		tst.l	d7
		bne	.noconn
	;memory list: clock port, com area, staging buffers
		lea	(a3v_mem,a3),a1
		move.l	#A3_CP,(a1)+
		move.l	#A3_CP+$3f,(a1)+
		moveq	#WAUDMEM_NCS,d0
		move.l	d0,(a1)+
		move.l	(a3v_ca,a3),d0
		move.l	d0,(a1)+
		add.l	#A3_CA_SIZE-1,d0
		move.l	d0,(a1)+
		moveq	#WAUDMEM_NC,d0
		move.l	d0,(a1)+
		move.l	(a3v_stage,a3),d0
		move.l	d0,(a1)+
		add.l	#2*A3_CHUNK-1,d0
		move.l	d0,(a1)+
		moveq	#WAUDMEM_NC,d0
		move.l	d0,(a1)+
		clr.l	(a1)
		lea	(a314_trc_ok,pc),a0
		sub.l	a1,a1
		bsr	_trace
		moveq	#WAUDINIT_OK,d0
		bra	.end

.noconn		move.l	d7,(a7)
		lea	(a314_trc_noconn,pc),a0
		move.l	a7,a1
		bsr	_trace
		bsr	a3i_free
		lea	(a314_err_conn,pc),a0
		moveq	#WAUDINIT_ERROR,d0
		bra	.end
.nomem		bsr	a3i_free
		lea	(a314_err_mem,pc),a0
		moveq	#WAUDINIT_ERROR,d0
		bra	.end
.model		lea	(a314_trc_model,pc),a0
		bra	.nohwt
.nohw		lea	(a314_trc_nodev,pc),a0
.nohwt
		sub.l	a1,a1
		bsr	_trace
		moveq	#WAUDINIT_NOHW,d0
.end		movem.l	(a7)+,d1-d7/a2-a3/a6
		rts

; free the staging buffers (operating system active)
; IN:	a3 = APTR vars
a3i_free	movem.l	d0-d1/a0-a1/a6,-(a7)
		move.l	(a3v_stage,a3),d0
		beq	.end
		move.l	d0,a1
		move.l	#2*A3_CHUNK,d0
		move.l	(4),a6
		jsr	(_LVOFreeMem,a6)
		clr.l	(a3v_stage,a3)
.end		movem.l	(a7)+,d0-d1/a0-a1/a6
		rts

; connect stream A3_SID to pimhi, output = sound card of the Pi
; called from init with interrupts disabled (custom registers may be read)
; IN:	a3 = APTR vars
; OUT:	d0 = 0 ok, 1 no answer, 2 refused, 3 ring full
a3i_connect	movem.l	d1-d2/a0,-(a7)
		bsr	a3i_poll		;drop leftovers
		moveq	#A3_PKT_RESET,d0	;a stale stream 254 would make a314d quit
		moveq	#0,d1
		bsr	a3i_send
		bne	.full
		moveq	#A3_PKT_CONNECT,d0
		moveq	#5,d1
		lea	(a314_srvname,pc),a0
		bsr	a3i_send
		bne	.full
		bsr	a3i_flush
		clr.l	(a3v_frames,a3)
.wait		bsr	a3i_poll
		bsr	a3i_flush
		move.b	(a3v_conn,a3),d0
		bne	.answer
		bsr	a3i_tick
		cmp.l	#A3_CONNFRAMES,(a3v_frames,a3)
		blo	.wait
		moveq	#1,d0
		bra	.end
.answer		cmp.b	#1,d0
		beq	.ok
		moveq	#2,d0
		bra	.end
.ok		move	#$4f41,(a3v_msg,a3)	;'O' 'A'
		moveq	#2,d1
		bsr	a3i_sendmsg
		bne	.full
		move.b	#$56,(a3v_msg,a3)	;'V' 100
		move.b	#100,(a3v_msg+1,a3)
		moveq	#2,d1
		bsr	a3i_sendmsg
		bne	.full
		bsr	a3i_flush
		moveq	#0,d0
		bra	.end
.full		moveq	#3,d0
.end		movem.l	(a7)+,d1-d2/a0
		rts

; frame counter for the connect timeout (init only)
a3i_tick	move.l	d0,-(a7)
		move.l	($dff004),d0
		lsr.l	#8,d0
		and.l	#$1ff,d0
		cmp.l	(a3v_lastv,a3),d0
		bhs	.same
		addq.l	#1,(a3v_frames,a3)
.same		move.l	d0,(a3v_lastv,a3)
		move.l	(a7)+,d0
		rts

;----------------------------------------
; ring access
; all routines: IN a3 = APTR vars, registers preserved except d0

; send the events collected in a3v_revents to the Pi
a3i_flush	move.l	d0,-(a7)
		move.b	(a3v_revents,a3),d0
		beq	.end
		clr.b	(a3v_revents,a3)
		bsr	a3i_cmemw_rev
.end		move.l	(a7)+,d0
		rts

; write d0.b into CMEM R_EVENTS
a3i_cmemw_rev	movem.l	d1-d2/a0,-(a7)
		lea	(A3_CP),a0
		move.b	(A3_NIB_REGD,a0),d1
		and.b	#15,d1
		move.b	d1,d2
		or.b	#8,d2
		move.b	d2,(A3_NIB_REGD,a0)
		move.b	d0,(A3_NIB_REVENTS,a0)
		move.b	d1,(A3_NIB_REGD,a0)
		movem.l	(a7)+,d1-d2/a0
		rts

; read and clear CMEM A_EVENTS, keep A_ENABLE = A_EVENT_R2A_TAIL
; OUT: d0 = events & enable (0 = interrupt not from the A314)
a3i_ack		movem.l	d1-d2/a0,-(a7)
		lea	(A3_CP),a0
		move.b	(A3_NIB_REGD,a0),d1
		and.b	#15,d1
		move.b	d1,d2
		or.b	#8,d2
		move.b	d2,(A3_NIB_REGD,a0)
		move.b	(A3_NIB_AEVENTS,a0),d0
		and.b	(A3_NIB_AENABLE,a0),d0
		move.b	#A3_AEV_R2A_TAIL,(A3_NIB_AENABLE,a0)
		move.b	d1,(A3_NIB_REGD,a0)
		and.l	#15,d0
		movem.l	(a7)+,d1-d2/a0
		rts

; send v_msg as PKT_DATA, d1 = length
a3i_sendmsg	move.l	a0,-(a7)
		moveq	#A3_PKT_DATA,d0
		lea	(a3v_msg,a3),a0
		bsr	a3i_send
		move.l	(a7)+,a0
		tst.l	d0
		rts

; put a packet into the a2r ring, waits (polling) for room
; IN:	d0.b = type, d1 = payload length, a0 = payload
; OUT:	d0 = 0 ok, 1 ring full (Z flag set accordingly)
a3i_send	movem.l	d1-d5/a0-a2,-(a7)
		move.l	(a3v_ca,a3),a1
		move.l	#A3_SPIN,d5
.room		moveq	#0,d2
		move.b	(A3_CA_A2R_TAIL,a1),d2
		moveq	#0,d3
		move.b	(A3_CA_A2R_HEAD,a1),d3
		sub.b	d3,d2
		and.l	#255,d2			;used
		move.l	#255,d3
		sub.l	d2,d3			;room
		moveq	#3,d4
		add.l	d1,d4
		cmp.l	d4,d3
		bhs	.put
		bsr	a3i_poll
		bsr	a3i_flush
		subq.l	#1,d5
		bne	.room
		addq.l	#1,(a3v_full,a3)
		moveq	#1,d0
		bra	.end
.put		moveq	#0,d2
		move.b	(A3_CA_A2R_TAIL,a1),d2
		lea	(A3_CA_A2R,a1),a2
		move.b	d1,(a2,d2.w)
		addq.b	#1,d2
		move.b	d0,(a2,d2.w)
		addq.b	#1,d2
		move.b	#A3_SID,(a2,d2.w)
		addq.b	#1,d2
		bra	.next
.copy		move.b	(a0)+,(a2,d2.w)
		addq.b	#1,d2
.next		dbf	d1,.copy
		move.b	d2,(A3_CA_A2R_TAIL,a1)
		or.b	#A3_REV_A2R_TAIL,(a3v_revents,a3)
		moveq	#0,d0
.end		movem.l	(a7)+,d1-d5/a0-a2
		tst.l	d0
		rts

; handle everything in the r2a ring
a3i_poll	movem.l	d0-d4/a0-a1,-(a7)
		move.l	(a3v_ca,a3),a1
.pkt		moveq	#0,d0
		move.b	(A3_CA_R2A_HEAD,a1),d0
		cmp.b	(A3_CA_R2A_TAIL,a1),d0
		beq	.end
		lea	(A3_CA_R2A,a1),a0
		moveq	#0,d1
		move.b	(a0,d0.w),d1		;length
		addq.b	#1,d0
		move.b	(a0,d0.w),d2		;type
		addq.b	#1,d0
		move.b	(a0,d0.w),d4		;stream id
		addq.b	#1,d0
		cmp.b	#A3_SID,d4
		beq	.ours
		addq.l	#1,(a3v_other,a3)
		bra	.skip
.ours		cmp.b	#A3_PKT_CONNRESP,d2
		bne	.data
		tst.b	(a0,d0.w)
		seq	d4
		addq.b	#2,d4			;0 -> 1 (ok), else 2
		move.b	d4,(a3v_conn,a3)
		bra	.skip
.data		cmp.b	#A3_PKT_DATA,d2
		bne	.eos
		moveq	#0,d4
		move.b	d0,d4
		move	d1,d2
		bra	.bnext
.byte		move.b	(a0,d4.w),d3
		cmp.b	#$4b,d3			;'K'
		bne	.idle
		addq.l	#1,(a3v_acks,a3)
		tst	(a3v_skipk,a3)
		beq	.kcur
		subq	#1,(a3v_skipk,a3)
		bra	.bnext1
.kcur		tst	(a3v_infl,a3)
		beq	.bnext1
		subq	#1,(a3v_infl,a3)
		bra	.bnext1
.idle		cmp.b	#$49,d3			;'I'
		bne	.bnext1
		addq.l	#1,(a3v_idles,a3)
		st	(a3v_idle,a3)
.bnext1		addq.b	#1,d4
.bnext		dbf	d2,.byte
		bra	.skip
.eos		cmp.b	#A3_PKT_EOS,d2
		beq	.dead
		cmp.b	#A3_PKT_RESET,d2
		bne	.skip
.dead		st	(a3v_dead,a3)
.skip		add.b	d1,d0
		move.b	d0,(A3_CA_R2A_HEAD,a1)
		or.b	#A3_REV_R2A_HEAD,(a3v_revents,a3)
		bra	.pkt
.end		movem.l	(a7)+,d0-d4/a0-a1
		rts

;----------------------------------------
; send the next chunk if possible, detect the end of the stream
; IN:	a3 = APTR vars
; OUT:	d0 = ULONG WAUDIRQF_*

a3i_feed	movem.l	d1-d3/a0-a1,-(a7)
.loop		move	(a3v_state,a3),d0
		cmp	#A3ST_PLAY,d0
		beq	.play
		cmp	#A3ST_DRAIN,d0
		bne	.none
	;all data sent, finished when everything is taken and played out
		tst	(a3v_infl,a3)
		bne	.none
		tst.b	(a3v_idle,a3)
		beq	.none
		btst	#WHDLAUDB_LOOP,(a3v_flags+3,a3)
		bne	.restart
		move	#A3ST_FINISHED,(a3v_state,a3)
		moveq	#WAUDIRQF_FINISHED,d0
		bra	.end
	;loop: new decoder run from the start
.restart	bsr	a3i_restart
		bra	.loop

.play		cmp	#A3_MAXFLIGHT,(a3v_infl,a3)
		bhs	.none
		move.l	(a3v_ptr,a3),a0
		move.l	(a3v_end,a3),d2
		sub.l	a0,d2			;remaining
		bne	.chunk
		move	#A3ST_DRAIN,(a3v_state,a3)
		bra	.loop
.chunk		cmp.l	#A3_CHUNK,d2
		bls	.len
		move.l	#A3_CHUNK,d2
.len		move.l	(a3v_stage,a3),a1
		move.l	(a3v_st0,a3),d3
		tst.b	(a3v_slot,a3)
		beq	.slot
		add.l	#A3_CHUNK,a1
		move.l	(a3v_st1,a3),d3
.slot		move.b	#$44,(a3v_msg,a3)	;'D'
		move.b	d3,(a3v_msg+4,a3)
		lsr.l	#8,d3
		move.b	d3,(a3v_msg+3,a3)
		lsr.l	#8,d3
		move.b	d3,(a3v_msg+2,a3)
		lsr.l	#8,d3
		move.b	d3,(a3v_msg+1,a3)
		move.b	d2,(a3v_msg+6,a3)
		move	d2,d0
		lsr	#8,d0
		move.b	d0,(a3v_msg+5,a3)
	;copy (data and buffers are long aligned, length multiple of 4)
		move.l	d2,d0
		lsr.l	#2,d0
		subq.l	#1,d0
.copy		move.l	(a0)+,(a1)+
		dbf	d0,.copy
		moveq	#7,d1
		bsr	a3i_sendmsg
		bne	.none			;ring full: try again later
		move.l	a0,(a3v_ptr,a3)
		not.b	(a3v_slot,a3)
		addq	#1,(a3v_infl,a3)
		addq.l	#1,(a3v_chunks,a3)
		sf	(a3v_idle,a3)
		bra	.loop
.none		moveq	#0,d0
.end		bsr	a3i_flush
		movem.l	(a7)+,d1-d3/a0-a1
		rts

; stop the decoder on the Pi and start the stream again from the beginning
; IN:	a3 = APTR vars
a3i_restart	movem.l	d0-d1,-(a7)
		move	(a3v_infl,a3),d0
		add	d0,(a3v_skipk,a3)	;their 'K' still come after 'S'
		clr	(a3v_infl,a3)
		move.b	#$53,(a3v_msg,a3)	;'S'
		moveq	#1,d1
		bsr	a3i_sendmsg
		move.b	#$50,(a3v_msg,a3)	;'P'
		moveq	#1,d1
		bsr	a3i_sendmsg
		move.l	(a3v_start,a3),(a3v_ptr,a3)
		sf	(a3v_idle,a3)
		move	#A3ST_PLAY,(a3v_state,a3)
		movem.l	(a7)+,d0-d1
		rts

;----------------------------------------
; free resources, stop the stream (operating system active)

a314_exit	movem.l	d1/a3/a6,-(a7)		;d1 = stack space
		lea	(_vars,pc),a3
		move.l	(4),a6
		jsr	(_LVODisable,a6)
		bsr	a3i_poll
		move.b	#$53,(a3v_msg,a3)	;'S'
		moveq	#1,d1
		bsr	a3i_sendmsg
		moveq	#A3_PKT_RESET,d0
		moveq	#0,d1
		bsr	a3i_send
		bsr	a3i_flush
		jsr	(_LVOEnable,a6)
		bsr	a3i_free
		lea	(a3v_plays,a3),a1
		lea	(a314_trc_stat,pc),a0
		bsr	_trace
		movem.l	(a7)+,d1/a3/a6
		rts

;----------------------------------------
; start playing
; IN:	d0 = ULONG length
;	d1 = ULONG flags
;	a0 = APTR  audio data

a314_play	move.l	a3,-(a7)
		lea	(_vars,pc),a3
		addq.l	#1,(a3v_plays,a3)
		move.l	a0,(a3v_start,a3)
		addq.l	#3,d0			;whole longs, WHDLoad pads with 0
		and	#-4,d0
		add.l	d0,a0
		move.l	a0,(a3v_end,a3)
		move.l	d1,(a3v_flags,a3)
		bsr	a3i_poll
		bsr	a3i_restart		;'S' 'P', ptr = start
		bsr	a3i_feed
		move.l	(a7)+,a3
		rts

;----------------------------------------
; stop playing

a314_stop	movem.l	d1/a3,-(a7)
		lea	(_vars,pc),a3
		move	(a3v_infl,a3),d0
		add	d0,(a3v_skipk,a3)
		clr	(a3v_infl,a3)
		clr	(a3v_state,a3)
		move.b	#$53,(a3v_msg,a3)	;'S'
		moveq	#1,d1
		bsr	a3i_sendmsg
		bsr	a3i_flush
		movem.l	(a7)+,d1/a3
		rts

;----------------------------------------
; suspend/resume: while the operating system is active a314.device handles
; the interrupts and drops our answers, on resume the chunks in flight
; count as taken and pimhi.py is asked to report 'I' again

a314_suspend	rts

a314_resume	movem.l	d1/a3,-(a7)
		lea	(_vars,pc),a3
		addq.l	#1,(a3v_resumes,a3)
		clr	(a3v_infl,a3)
		clr	(a3v_skipk,a3)
		bsr	a3i_ack			;A_ENABLE for us again
		bsr	a3i_poll
		tst	(a3v_state,a3)
		beq	.idle
		move.b	#$51,(a3v_msg,a3)	;'Q'
		moveq	#1,d1
		bsr	a3i_sendmsg
		bsr	a3i_feed
.idle		bsr	a3i_flush
		movem.l	(a7)+,d1/a3
		rts

;----------------------------------------
; set volume
; IN:	d0 = ULONG volume 0..$7fff

a314_volume	movem.l	d1/a3,-(a7)
		lea	(_vars,pc),a3
		and.l	#$7fff,d0
		mulu	#100,d0
		add.l	#$4000,d0
		moveq	#15,d1
		lsr.l	d1,d0
		move.b	#$56,(a3v_msg,a3)	;'V'
		move.b	d0,(a3v_msg+1,a3)
		moveq	#2,d1
		bsr	a3i_sendmsg
		bsr	a3i_flush
		movem.l	(a7)+,d1/a3
		rts

;----------------------------------------
; level 2 interrupt
; OUT:	d0 = ULONG WAUDIRQF_*

a314_irq	move.l	a3,-(a7)
		lea	(_vars,pc),a3
		bsr	a3i_ack
		tst.l	d0
		beq	.notours
		addq.l	#1,(a3v_irqs,a3)
.notours	bsr	a3i_poll
		bsr	a3i_feed
		move.l	(a7)+,a3
		rts

;----------------------------------------

a314_name	dc.b	"A314TD (pimhi)",0
a314_devname	dc.b	"a314.device",0
a314_srvname	dc.b	"pimhi",0
a314_trc_nodev	dc.b	"A314: a314.device not running",0
a314_trc_model	dc.b	"A314: only the trapdoor model (A314-500/A314-600) is supported",0
a314_trc_ca	dc.b	"A314: com area at $%lx",0
a314_trc_ok	dc.b	"A314: connected to pimhi, output = sound card of the Pi",0
a314_trc_noconn	dc.b	"A314: connect to pimhi failed (%ld: 1 no answer, 2 refused, 3 ring full)",0
a314_trc_stat	dc.b	"A314: plays=%ld irqs=%ld chunks=%ld acks=%ld idles=%ld full=%ld other=%ld resumes=%ld",0
a314_err_conn	dc.b	"A314: pimhi.py on the Pi is not reachable or busy",0
a314_err_mem	dc.b	"A314: no free A314 memory",0
	EVEN
