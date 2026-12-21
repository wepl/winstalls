;*---------------------------------------------------------------------------
;  :Module.	a314.s
;  :Contents.	A314TD driver for the WHDLoad audio plugin WHDLoad.Audio
;		the Raspberry Pi of the A314 decodes (pimhi.py, mpg123/ffmpeg)
;		and plays on its own sound card (e.g. a USB card)
;  :Author.	Claude & GT76
;  :History.	11.12.26 created
;		14.12.26 review: A_ENABLE armed on play, model check via the
;			 int_x interrupt, sync with pimhi ('Y'), short connect
;			 timeout, no long waits in the interrupt, movem copy
;		16.12.26 resume sends 'Y' before 'Q', RESET after a failed
;			 connect, track finished when the Pi closes the stream
;		17.12.26 closed stream: FINISHED reported by the irq only,
;			 a3v_dead cleared on connect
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
;   (a314.device uses odd ids only and ignores packets of unknown streams),
;   the Pi side is the service pimhi (pimhi.py, github.com/GT76a/a314-mhi):
;   'O' output, 'V' volume, 'P' play, 'S' stop, 'Q' report 'I' again,
;   'D' addr.l len.w = chunk in A314 memory, 'Y' tok = sync;
;   answers 'K' (chunk taken), 'I' (everything played out),
;   'Y' tok n = all commands before are done, n chunks are not acked yet
; - init (operating system active): the stream is connected with
;   multitasking disabled, so that the task of a314.device does not see
;   the answers
; - the Pi raises INT2 when it writes into the r2a ring (A_ENABLE =
;   A_EVENT_R2A_TAIL), WHDLoad calls a314_irq; a314.device clears A_ENABLE
;   in its interrupt server, so the driver sets it again on play, resume and
;   in each interrupt
; - the audio data is copied in chunks into two staging buffers in A314
;   memory (the Pi can only read A314 memory), at most two chunks are in
;   flight
; - a 'Y' after 'S' 'P' marks the start of the new stream on the Pi, an 'I'
;   that arrives before the answer belongs to the previous stream
; - while the operating system is active (suspend/resume) a314.device may
;   consume our answers, on resume 'Q' and 'Y' are sent and nothing is fed
;   until the answer of 'Y' tells the number of chunks still in flight
;   (an old pimhi.py without 'Y': the chunks in flight count as taken)
; - the memory for the staging buffers is allocated in waud_init, freed in
;   waud_exit and listed in waud_mem
; - the driver depends on internals of a314.device (a314-td.device of
;   github.com/niklasekstrom/a314, Software/a314device/device.h) which are
;   not public API: the offsets in struct A314Device (A3_DEV_*), the com
;   area layout and MEMF_A314 (a314.h); check them when a314.device changes

	IFND EXEC_EXECBASE_I
	INCLUDE	exec/execbase.i
	ENDC
	IFND EXEC_MEMORY_I
	INCLUDE	exec/memory.i
	ENDC
	IFND EXEC_INTERRUPTS_I
	INCLUDE	exec/interrupts.i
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

	;struct A314Device of a314-td.device (not public API, see above)
A3_DEV_CA		= 40		;struct ComArea *ca
A3_DEV_TASK		= 44		;struct Task task
A3_DEV_INTX		= 180		;struct Interrupt int_x_interrupt
A3_DEV_INTNUM		= 202		;UWORD interrupt_number (2 or 6)
A3_LVO_TRANSLATE	= -42		;TranslateAddressA314
A3_MEMF_A314		= 1<<7		;MEMF_A314 of a314.h
A3_CHUNK		= 8192
A3_MAXFLIGHT		= 2
A3_SPIN			= 20000		;init/exit: max ring polls for room
A3_SPINIRQ		= 50		;game: max ring polls for room
A3_CONNFRAMES		= 250		;5 s, a314d may have to start pimhi.py
A3_SYNCFRAMES		= 50		;1 s for the answer of 'Y' on init

	;state
A3ST_IDLE		= 0
A3ST_PLAY		= 1		;data is sent
A3ST_DRAIN		= 2		;all data sent, waiting for 'I'
A3ST_FINISHED		= 3

	;control messages not sent yet (ring was full), a3v_pend
A3PB_STOP		= 0		;'S'
A3PB_RESTART		= 1		;'S' 'P' 'Y'
A3PB_VOLUME		= 2		;'V'
A3PB_QUERY		= 3		;'Q' 'Y' after resume

	STRUCTURE	A314Vars,0
		APTR	a3v_dev			;a314.device
		APTR	a3v_ca			;com area
		APTR	a3v_stage		;2 staging buffers (cpu)
		ULONG	a3v_st0			;A314 address of buffer 0
		ULONG	a3v_st1			;A314 address of buffer 1
		APTR	a3v_start		;audio data
		APTR	a3v_end			;end of audio data
		APTR	a3v_ptr			;next data to send
		ULONG	a3v_flags		;WHDLAUDF_*
		UWORD	a3v_frames		;init only: frame counter
		UWORD	a3v_lastv		;init only: last raster line
		ULONG	a3v_spin		;max ring polls for room
		UWORD	a3v_state		;A3ST_*
		UWORD	a3v_infl		;chunks in flight
		UWORD	a3v_skipk		;'K' of stopped stream to come
		UBYTE	a3v_conn		;0 wait, 1 ok, 2 refused
		UBYTE	a3v_idle		;'I' received
		UBYTE	a3v_dead		;stream reset by the Pi
		UBYTE	a3v_slot		;next staging buffer
		UBYTE	a3v_revents		;events to send to the Pi
		UBYTE	a3v_pend		;A3PB_*
		UBYTE	a3v_vol			;volume 0..100 for 'V'
		UBYTE	a3v_newpi		;<>0 pimhi.py answers 'Y'
		UBYTE	a3v_ytok		;last 'Y' token sent
		UBYTE	a3v_ywait		;awaited 'Y' token, 0 = none
		UBYTE	a3v_yres		;<>0 'Y' answer sets infl
		ALIGNLONG
		STRUCT	a3v_msg,8		;outgoing message
		STRUCT	a3v_mem,(3*3+1)*4	;memory list for WHDLoad
	;statistics, traced on exit
		ULONG	a3v_plays		;calls of a314_play
		ULONG	a3v_irqs		;INT2 with A314 events
		ULONG	a3v_chunks		;chunks sent
		ULONG	a3v_acks		;'K' received
		ULONG	a3v_idles		;'I' received
		ULONG	a3v_full		;send failed, ring full
		ULONG	a3v_other		;dropped, other streams
		ULONG	a3v_resumes		;calls of a314_resume
		LABEL	a3v_SIZEOF

	IFLT VARS_SIZEOF-a3v_SIZEOF
	FAIL	VARS_SIZEOF is too small for A314Vars
	ENDC

	CNOP 0,4
a314_driver	dc.l	a314_name
		dc.l	a314_init
		dc.l	vs_exts			;ffmpeg/mpg123 on the Pi, same formats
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

a314_init	movem.l	d1-d7/a2-a3/a6,-(a7)	;d1 = trace args
		lea	(_vars,pc),a3
		move.l	#A3_SPIN,(a3v_spin,a3)
		move.b	#100,(a3v_vol,a3)
		move.l	(4),a6
		jsr	(_LVOForbid,a6)
		lea	(DeviceList,a6),a0
		lea	(a314_devname,pc),a1
		jsr	(_LVOFindName,a6)
		jsr	(_LVOPermit,a6)		;preserves all registers
		move.l	d0,(a3v_dev,a3)
		beq	.nohw
	;only the trapdoor model (a314-td.device: A314-500, A314-600) has this
	;layout, all models use the same name and id string: the int_x
	;interrupt must be at A3_DEV_INTX with is_Data = &task (front
	;expansion: is_Data = device, other offset; clockport: other offset)
		move.l	d0,a0
		lea	(A3_DEV_INTX,a0),a1
		cmp.b	#NT_INTERRUPT,(LN_TYPE,a1)
		bne	.model
		move.l	(LN_NAME,a0),d1
		cmp.l	(LN_NAME,a1),d1
		bne	.model
		lea	(A3_DEV_TASK,a0),a2
		cmp.l	(IS_DATA,a1),a2
		bne	.model
		cmp	#2,(A3_DEV_INTNUM,a0)
		bne	.int6
		move.l	(A3_DEV_CA,a0),d0
		move.l	d0,(a3v_ca,a3)
		beq	.nohw
		move.l	d0,(a7)
		lea	(a314_trc_ca,pc),a0
		move.l	a7,a1
		bsr	_trace
	;staging buffers
		move.l	#2*A3_CHUNK,d0
		move.l	#A3_MEMF_A314|MEMF_CHIP|MEMF_PUBLIC,d1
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
	;connect with multitasking off, the task of a314.device must not see
	;the answers (its interrupt server only signals the task)
		jsr	(_LVOForbid,a6)
		bsr	a314i_connect
		move.l	d0,d7
		jsr	(_LVOPermit,a6)
		tst.l	d7
		bne	.noconn
	;memory list: clock port, com area, staging buffers
		lea	(a3v_mem,a3),a1
		move.l	#A3_CP,(a1)+
		move.l	#A3_CP+$3f,(a1)+
		moveq	#WAUDMEM_NCS,d1
		move.l	d1,(a1)+
		move.l	(a3v_ca,a3),a0
		move.l	a0,(a1)+
		add	#A3_CA_SIZE-1,a0
		move.l	a0,(a1)+
		moveq	#WAUDMEM_NC,d1
		move.l	d1,(a1)+
		move.l	(a3v_stage,a3),a0
		move.l	a0,(a1)+
		add	#2*A3_CHUNK-1,a0
		move.l	a0,(a1)+
		move.l	d1,(a1)+
		clr.l	(a1)
		moveq	#0,d0
		move.b	(a3v_newpi,a3),d0
		move.l	d0,(a7)
		lea	(a314_trc_ok,pc),a0
		move.l	a7,a1
		bsr	_trace
		move.l	#A3_SPINIRQ,(a3v_spin,a3)
		moveq	#WAUDINIT_OK,d0
		bra	.end

	;no answer: probably the Pi or pimhi is not ready, continue without
	;music; refused (pimhi busy) or ring full: error
.noconn		move.l	d7,(a7)
		lea	(a314_trc_noconn,pc),a0
		move.l	a7,a1
		bsr	_trace
		bsr	a314i_free
		cmp.l	#1,d7
		beq	.nohwq
		lea	(a314_err_conn,pc),a0
.error		moveq	#WAUDINIT_ERROR,d0
		bra	.end
.nomem		bsr	a314i_free
		lea	(a314_err_mem,pc),a0
		bra	.error
.int6		lea	(a314_trc_int6,pc),a0
		bra	.nohwt
.model		lea	(a314_trc_model,pc),a0
		bra	.nohwt
.nohw		lea	(a314_trc_nodev,pc),a0
.nohwt		sub.l	a1,a1
		bsr	_trace
.nohwq		moveq	#WAUDINIT_NOHW,d0
.end		movem.l	(a7)+,d1-d7/a2-a3/a6
		rts

; connect stream A3_SID to pimhi, output = sound card of the Pi, then check
; whether pimhi.py answers 'Y'
; called from init with multitasking disabled (Forbid), must not Wait()
; IN:	a3 = APTR vars
; OUT:	d0 = 0 ok, 1 no answer, 2 refused, 3 ring full
a314i_connect	movem.l	d1-d2/a0,-(a7)
		bsr	a314i_poll		;drop leftovers
		moveq	#A3_PKT_RESET,d0	;a314d quits on stale 254
		moveq	#0,d1
		bsr	a314i_send
		bne	.full
		moveq	#A3_PKT_CONNECT,d0
		moveq	#5,d1
		lea	(a314_srvname,pc),a0
		bsr	a314i_send
		bne	.full
		bsr	a314i_flush
		clr	(a3v_frames,a3)
.wait		bsr	a314i_poll
		bsr	a314i_flush
		move.b	(a3v_conn,a3),d0
		bne	.answer
		bsr	a314i_tick
		cmp	#A3_CONNFRAMES,(a3v_frames,a3)
		blo	.wait
		moveq	#1,d0
		bra	.reset
.answer		cmp.b	#1,d0
		beq	.ok
		moveq	#2,d0
		bra	.reset
.ok		sf	(a3v_dead,a3)		;old EOS/RESET of stream 254
		move	#"OA",(a3v_msg,a3)
		moveq	#2,d1
		bsr	a314i_sendmsg
		bne	.full
		move.b	#"V",(a3v_msg,a3)
		move.b	#100,(a3v_msg+1,a3)
		moveq	#2,d1
		bsr	a314i_sendmsg
		bne	.full
	;does pimhi.py know 'Y'? (older versions only log a warning)
		bsr	a314i_sendy
		bne	.full
		bsr	a314i_flush
		clr	(a3v_frames,a3)
.ywait		bsr	a314i_poll
		bsr	a314i_flush
		tst.b	(a3v_newpi,a3)
		bne	.done
		bsr	a314i_tick
		cmp	#A3_SYNCFRAMES,(a3v_frames,a3)
		blo	.ywait
		clr.b	(a3v_ywait,a3)		;old pimhi.py
.done		moveq	#0,d0
		bra	.end
.full		moveq	#3,d0
	;no connection: close stream A3_SID, pimhi.py may still accept the
	;CONNECT later and would then be busy for other clients
.reset		move.l	d0,d2
		moveq	#A3_PKT_RESET,d0
		moveq	#0,d1
		bsr	a314i_send
		bsr	a314i_flush
		move.l	d2,d0
.end		movem.l	(a7)+,d1-d2/a0
		rts

; count frames via raster position, for the connect timeouts (init only,
; multitasking is disabled)
a314i_tick	move.l	d0,-(a7)
		move.l	($dff004),d0
		lsr.l	#8,d0
		and	#$1ff,d0
		cmp	(a3v_lastv,a3),d0
		bhs	.same
		addq	#1,(a3v_frames,a3)
.same		move	d0,(a3v_lastv,a3)
		move.l	(a7)+,d0
		rts

; free the staging buffers (operating system active)
; IN:	a3 = APTR vars
a314i_free	movem.l	d0-d1/a0-a1/a6,-(a7)
		move.l	(a3v_stage,a3),d0
		beq	.end
		move.l	d0,a1
		move.l	#2*A3_CHUNK,d0
		move.l	(4),a6
		jsr	(_LVOFreeMem,a6)
		clr.l	(a3v_stage,a3)
.end		movem.l	(a7)+,d0-d1/a0-a1/a6
		rts

;----------------------------------------
; ring access
; all routines: IN a3 = APTR vars, registers preserved except d0

; send the events collected in a3v_revents to the Pi
a314i_flush	move.l	d0,-(a7)
		move.b	(a3v_revents,a3),d0
		beq	.end
		clr.b	(a3v_revents,a3)
		bsr	a314i_cmemw_rev
.end		move.l	(a7)+,d0
		rts

; write d0.b into CMEM R_EVENTS
a314i_cmemw_rev	movem.l	d1-d2/a0,-(a7)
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
a314i_ack	movem.l	d1-d2/a0,-(a7)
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
a314i_sendmsg	move.l	a0,-(a7)
		moveq	#A3_PKT_DATA,d0
		lea	(a3v_msg,a3),a0
		bsr	a314i_send
		move.l	(a7)+,a0
		tst.l	d0
		rts

; send 'Y' with a new token, the answer is awaited in a3v_ywait
; OUT: d0 = 0 ok, 1 ring full (Z flag set accordingly)
a314i_sendy	move.l	d1,-(a7)
		addq.b	#1,(a3v_ytok,a3)
		bne	.tok
		addq.b	#1,(a3v_ytok,a3)	;0 means "nothing awaited"
.tok		move.b	#"Y",(a3v_msg,a3)
		move.b	(a3v_ytok,a3),(a3v_msg+1,a3)
		moveq	#2,d1
		bsr	a314i_sendmsg
		bne	.end
		move.b	(a3v_ytok,a3),(a3v_ywait,a3)
.end		move.l	(a7)+,d1
		tst.l	d0
		rts

; put a packet into the a2r ring, waits (polling) for room at most a3v_spin
; times (A3_SPIN in init/exit, A3_SPINIRQ in the game)
; IN:	d0.b = type, d1 = payload length, a0 = payload
; OUT:	d0 = 0 ok, 1 ring full (Z flag set accordingly)
a314i_send	movem.l	d1-d5/a0-a2,-(a7)
		move.l	(a3v_ca,a3),a1
		move.l	(a3v_spin,a3),d5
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
		bsr	a314i_poll
		bsr	a314i_flush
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
a314i_poll	movem.l	d0-d4/a0-a1,-(a7)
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
		cmp.b	#"Y",(a0,d4.w)		;tok n
		bne	.bytes
		cmp	#3,d1
		blo	.skip
		addq.b	#1,d4
		move.b	(a0,d4.w),d3		;token
		addq.b	#1,d4
		st	(a3v_newpi,a3)
		cmp.b	(a3v_ywait,a3),d3
		bne	.skip			;answer of an older 'Y'
		clr.b	(a3v_ywait,a3)
		tst.b	(a3v_yres,a3)
		beq	.skip
	;after resume: the Pi has read every chunk sent before, n chunks are
	;not acknowledged yet, their 'K' will still come
		sf	(a3v_yres,a3)
		moveq	#0,d3
		move.b	(a0,d4.w),d3
		move	d3,(a3v_infl,a3)
		clr	(a3v_skipk,a3)
		bra	.skip
.bytes		move	d1,d2
		bra	.bnext
.byte		move.b	(a0,d4.w),d3
		cmp.b	#"K",d3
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
.idle		cmp.b	#"I",d3
		bne	.bnext1
		addq.l	#1,(a3v_idles,a3)
	;an 'I' before the answer of the 'Y' sent with 'S' 'P' belongs to the
	;previous stream
		tst.b	(a3v_ywait,a3)
		bne	.bnext1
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
; send the control messages which could not be sent before (ring full)
; IN:	a3 = APTR vars
; OUT:	d0 = 0 all sent, 1 ring full (Z flag set accordingly)

a314i_pending	move.l	d1,-(a7)
	;stream closed by the Pi: nothing can be sent any more
		tst.b	(a3v_dead,a3)
		beq	.alive
		clr.b	(a3v_pend,a3)
		bra	.ok
.alive		btst	#A3PB_STOP,(a3v_pend,a3)
		beq	.restart
		move.b	#"S",(a3v_msg,a3)
		moveq	#1,d1
		bsr	a314i_sendmsg
		bne	.end
		bclr	#A3PB_STOP,(a3v_pend,a3)
.restart	btst	#A3PB_RESTART,(a3v_pend,a3)
		beq	.volume
	;'S' 'P' 'Y', if only a part is sent all is sent again later ('S' and
	;'P' may be repeated, no data is sent in between)
		move.b	#"S",(a3v_msg,a3)
		moveq	#1,d1
		bsr	a314i_sendmsg
		bne	.end
		move.b	#"P",(a3v_msg,a3)
		moveq	#1,d1
		bsr	a314i_sendmsg
		bne	.end
		tst.b	(a3v_newpi,a3)
		beq	.restarted
		bsr	a314i_sendy
		bne	.end
.restarted	bclr	#A3PB_RESTART,(a3v_pend,a3)
.volume		btst	#A3PB_VOLUME,(a3v_pend,a3)
		beq	.query
		move.b	#"V",(a3v_msg,a3)
		move.b	(a3v_vol,a3),(a3v_msg+1,a3)
		moveq	#2,d1
		bsr	a314i_sendmsg
		bne	.end
		bclr	#A3PB_VOLUME,(a3v_pend,a3)
.query		btst	#A3PB_QUERY,(a3v_pend,a3)
		beq	.ok
	;'Y' before 'Q': an 'I' sent by pimhi.py before the 'Y' answer is
	;ignored, the 'Q' makes it send 'I' again after the answer
		tst.b	(a3v_newpi,a3)
		beq	.q
		st	(a3v_yres,a3)
		bsr	a314i_sendy
		bne	.end
.q		move.b	#"Q",(a3v_msg,a3)
		moveq	#1,d1
		bsr	a314i_sendmsg
		bne	.end
		bclr	#A3PB_QUERY,(a3v_pend,a3)
.ok		moveq	#0,d0
.end		move.l	(a7)+,d1
		tst.l	d0
		rts

;----------------------------------------
; send the next chunk if possible, detect the end of the stream
; IN:	a3 = APTR vars
; OUT:	d0 = ULONG WAUDIRQF_*

a314i_feed	movem.l	d1-d3/a0-a1,-(a7)
	;stream closed by the Pi: the track can't be played to the end
		tst.b	(a3v_dead,a3)
		beq	.alive
		clr.b	(a3v_pend,a3)
		move	(a3v_state,a3),d0
		beq	.none
		cmp	#A3ST_FINISHED,d0
		beq	.none
		move	#A3ST_FINISHED,(a3v_state,a3)
		moveq	#WAUDIRQF_FINISHED,d0
		bra	.end
.alive		bsr	a314i_pending
		bne	.none			;control messages first
	;after resume nothing is sent until the chunks in flight are known
		tst.b	(a3v_yres,a3)
		bne	.none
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
.restart	bsr	a314i_restart
		bne	.none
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
.slot		move.b	#"D",(a3v_msg,a3)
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
		bsr	a314i_copy
		moveq	#7,d1
		bsr	a314i_sendmsg
		bne	.none			;ring full: try again later
		add.l	d2,(a3v_ptr,a3)
		not.b	(a3v_slot,a3)
		addq	#1,(a3v_infl,a3)
		addq.l	#1,(a3v_chunks,a3)
		sf	(a3v_idle,a3)
		bra	.loop
.none		moveq	#0,d0
.end		bsr	a314i_flush
		movem.l	(a7)+,d1-d3/a0-a1
		rts

; copy a chunk into a staging buffer, 32 bytes per movem
; (data and buffers are long aligned, length multiple of 4)
; IN:	d2 = ULONG length, a0 = APTR source, a1 = APTR destination
a314i_copy	movem.l	d0/d3-d7/a0-a2/a4-a5,-(a7)
		move.l	d2,d0
		lsr.l	#5,d0
		bra	.bnext
.block		movem.l	(a0)+,d3-d7/a2/a4-a5
		movem.l	d3-d7/a2/a4-a5,(a1)
		lea	(32,a1),a1
.bnext		dbf	d0,.block
		moveq	#31,d0
		and.l	d2,d0
		lsr	#2,d0
		bra	.lnext
.long		move.l	(a0)+,(a1)+
.lnext		dbf	d0,.long
		movem.l	(a7)+,d0/d3-d7/a0-a2/a4-a5
		rts

; stop the decoder on the Pi and start the stream again from the beginning
; IN:	a3 = APTR vars
; OUT:	d0 = 0 sent, 1 ring full (sent later by a314i_feed)
a314i_restart	move.l	d1,-(a7)
		move	(a3v_infl,a3),d0
		add	d0,(a3v_skipk,a3)	;their 'K' come after 'S'
		clr	(a3v_infl,a3)
		move.l	(a3v_start,a3),(a3v_ptr,a3)
		sf	(a3v_idle,a3)
		move	#A3ST_PLAY,(a3v_state,a3)
		bclr	#A3PB_STOP,(a3v_pend,a3)
		bset	#A3PB_RESTART,(a3v_pend,a3)
		bsr	a314i_pending
		move.l	(a7)+,d1
		tst.l	d0
		rts

;----------------------------------------
; free resources, stop the stream (operating system active)

a314_exit	movem.l	d1/a3/a6,-(a7)		;d1 = stack space
		lea	(_vars,pc),a3
		move.l	#A3_SPIN,(a3v_spin,a3)
		move.l	(4),a6
		jsr	(_LVOForbid,a6)
		bsr	a314i_poll
		move.b	#"S",(a3v_msg,a3)
		moveq	#1,d1
		bsr	a314i_sendmsg
		moveq	#A3_PKT_RESET,d0
		moveq	#0,d1
		bsr	a314i_send
		bsr	a314i_flush
		jsr	(_LVOPermit,a6)
		bsr	a314i_free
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
		addq.l	#3,d0			;whole longs, padded with 0
		and	#-4,d0
		add.l	d0,a0
		move.l	a0,(a3v_end,a3)
		move.l	d1,(a3v_flags,a3)
	;a314.device may have left A_ENABLE cleared when the OS was killed
		bsr	a314i_ack
		bsr	a314i_poll
		bsr	a314i_restart		;'S' 'P' 'Y', ptr = start
	;stream closed: FINISHED is reported by the next a314_irq
		tst.b	(a3v_dead,a3)
		bne	.end
		bsr	a314i_feed
.end		move.l	(a7)+,a3
		rts

;----------------------------------------
; stop playing

a314_stop	move.l	a3,-(a7)
		lea	(_vars,pc),a3
		move	(a3v_infl,a3),d0
		add	d0,(a3v_skipk,a3)
		clr	(a3v_infl,a3)
		clr	(a3v_state,a3)
		bclr	#A3PB_RESTART,(a3v_pend,a3)
		bset	#A3PB_STOP,(a3v_pend,a3)
		bsr	a314i_pending
		bsr	a314i_flush
		move.l	(a7)+,a3
		rts

;----------------------------------------
; suspend/resume: while the operating system is active a314.device handles
; the interrupts and drops our answers, on resume pimhi.py is asked to
; report 'I' again ('Q') and the number of chunks in flight ('Y'), with an
; old pimhi.py the chunks in flight count as taken

a314_suspend	rts

a314_resume	move.l	a3,-(a7)
		lea	(_vars,pc),a3
		addq.l	#1,(a3v_resumes,a3)
		bsr	a314i_ack		;A_ENABLE for us again
		bsr	a314i_poll
		tst.b	(a3v_newpi,a3)
		bne	.query
		clr	(a3v_infl,a3)
		clr	(a3v_skipk,a3)
.query		bset	#A3PB_QUERY,(a3v_pend,a3)
		tst.b	(a3v_dead,a3)
		bne	.end
		bsr	a314i_feed
.end		move.l	(a7)+,a3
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
		move.b	d0,(a3v_vol,a3)
		bset	#A3PB_VOLUME,(a3v_pend,a3)
		bsr	a314i_pending
		bsr	a314i_flush
		movem.l	(a7)+,d1/a3
		rts

;----------------------------------------
; level 2 interrupt
; OUT:	d0 = ULONG WAUDIRQF_*

a314_irq	move.l	a3,-(a7)
		lea	(_vars,pc),a3
		bsr	a314i_ack
		tst.l	d0
		beq	.notours
		addq.l	#1,(a3v_irqs,a3)
.notours	bsr	a314i_poll
		bsr	a314i_feed
		move.l	(a7)+,a3
		rts

;----------------------------------------

a314_name	dc.b	"A314TD (pimhi)",0
a314_devname	dc.b	"a314.device",0
a314_srvname	dc.b	"pimhi",0
a314_trc_nodev	dc.b	"A314: a314.device not loaded",0
a314_trc_model	dc.b	"A314: a314.device is not started or not for A314-500/600",0
a314_trc_int6	dc.b	"A314: a314.device uses INT6, INT2 is needed",0
a314_trc_ca	dc.b	"A314: com area at $%lx",0
a314_trc_ok	dc.b	"A314: connected to pimhi, sync=%ld",0
a314_trc_noconn	dc.b	"A314: pimhi connect failed (%ld: 1 no answer, 2 refused, 3 ring full)",0
a314_trc_stat	dc.b	"A314: plays=%ld irqs=%ld chunks=%ld acks=%ld idles=%ld full=%ld other=%ld resumes=%ld",0
a314_err_conn	dc.b	"A314: connection to pimhi failed (in use or not configured on the Pi)",0
a314_err_mem	dc.b	"A314: not enough free A314 memory (16 KB needed)",0
	EVEN
