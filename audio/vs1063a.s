;*---------------------------------------------------------------------------
;  :Module.	vs1063a.s
;  :Contents.	common parts of the drivers for cards with a VLSI VS1063a codec
;		(AmiGUS, Amiblaster CP) for the WHDLoad audio plugin WHDLoad.Audio
;  :Author.	Wepl
;  :History.	20.12.26 created from amigus.s and amiblaster.s
;  :Copyright.	Public Domain
;  :Language.	68000 Assembler
;  :Translator.	Barfly, Vasm
;---------------------------------------------------------------------------*
; included by WHDLoad.Audio.asm before the drivers
; VS1063a datasheet: https://www.vlsi.fi/fileadmin/datasheets/vs1063ds.pdf

	;SCI registers
SCI_MODE		= 0
SCI_STATUS		= 1
SCI_CLOCKF		= 3
SCI_WRAM		= 6
SCI_WRAMADDR		= 7
SCI_HDAT0		= 8
SCI_HDAT1		= 9
SCI_VOL			= $b
SCI_AICTRL1		= $d
SCI_AICTRL2		= $e

	;SCI_MODE
SM_LAYER12		= $0002
SM_RESET		= $0004
SM_CANCEL		= $0008
SM_SDINEW		= $0800
SM_CLK_RANGE		= $4000

	;SCI_CLOCKF
SC_MULT_4_0X		= $a000
SC_MULT_5_0X		= $e000
SC_ADD_1_5X		= $1000

	;memory addresses for SCI_WRAMADDR
VS_GPIO_DDR		= $c017
VS_I2S_CONFIG		= $c040
VS_CONFIG1		= $1e03		;parametric structure (also via $c0c0..$c0ff)
VS_ENDFILL		= $1e06
VS_PLAYMODE		= $1e09
VS_ADMIXERCONFIG	= $1e0e
VS_PLAYMODEF_ADMIXER	= $0008		;AD mixer enable (line in -> output)

VS_HDAT1_FLAC		= "fL"
VS_ENDFILLBYTES		= 12288		;end fill bytes after stream (FLAC requires 12288)
VS_CANCELFILL		= 2052		;end fill bytes on stop, FLAC requires VS_ENDFILLBYTES
VS_CANCELBYTES		= 2048		;max end fill bytes until SM_CANCEL is cleared

;----------------------------------------
; file name extensions of the formats supported by the codec, also used by
; the A314 driver

vs_exts		dc.b	"mp3",0,"ogg",0,"flac",0,"wav",0,"aac",0,"m4a",0,"wma",0,0
	EVEN

;----------------------------------------
; convert volume into the value for SCI_VOL
; IN:	d0 = ULONG volume 0..$7fff
; OUT:	d0 = UWORD SCI_VOL value, same attenuation left and right
;	d1 destroyed

vs_volume	moveq	#-2,d1			;$fe = silent
		tst	d0
		beq	.set
		lsr	#8,d0			;0..127
		move.b	(.voltab,pc,d0.w),d1
.set		move.b	d1,d0
		lsl	#8,d0
		move.b	d1,d0			;left/right
		rts

	;attenuation in 0.5 dB steps for volume>>8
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
; load the VS1063a patches package of VLSI, the last write to SCI_AIADDR
; starts the patches and restarts the system
; the data are compressed, each entry is: register, count, if count bit 15
; is set the next word is written count&$7fff times, otherwise count words
; follow which are written one after another
; IN:	a0 = APTR card base
;	a1 = APTR routine of the driver to write a SCI register
;		IN:	d0 = UWORD register
;			d1 = UWORD value
;			a0 = APTR card base
;		OUT:	Z-flag set on success, cleared on timeout
;			d0 may be destroyed, all other registers preserved
; OUT:	d0 = LONG 0 = success, Z-flag set accordingly
;	d1/a1 destroyed

vs_patch	movem.l	d2-d3/a2-a3,-(a7)
		move.l	a1,a3			;A3 = write routine
		lea	(vs_patches,pc),a2
.next		move	(a2)+,d2		;register
		move	(a2)+,d3		;count
		bclr	#15,d3
		beq	.copynext
	;run, write next word count times
		move	(a2)+,d1
		bra	.runnext
.run		move	d2,d0
		jsr	(a3)
		bne	.fail
.runnext	dbf	d3,.run
		bra	.check
	;copy, write count words
.copy		move	d2,d0
		move	(a2)+,d1
		jsr	(a3)
		bne	.fail
.copynext	dbf	d3,.copy
.check		lea	(vs_patches_end,pc),a1
		cmp.l	a1,a2
		blo	.next
		moveq	#0,d0
		bra	.end
.fail		moveq	#-1,d0
.end		movem.l	(a7)+,_MOVEMREGS
		rts

;----------------------------------------
; VS1063a patches package 2.6 (2025-10-09) of VLSI Solution, from
; https://www.vlsi.fi/en/support/software/vs10xxpatches.html
; vs1063a-patches.plg converted into big endian words (UWORD plugin[])

vs_patches	INCBIN	"vs1063a-patches.bin"
vs_patches_end
	EVEN
