
; Disk 1 track 0: standard dos format ($1600 bytes)
; Disk 2 track 0: not used
; Both disks tracks 1-159:

; sync ($4489)
; 1 byte $ff (mfm $5555), checked by the imager
; $17f8 bytes data
; gap (mfm $aaaa)

; The imager decodes $1800 bytes per track, the last 8 bytes are from the gap
; and always 0, the Slave skips them on loading.
; There is no checksum, read errors in the data are not detected.

; The data is stored in blocks of 8 bytes, for each block there are 4 mfm
; words containing the odd bits followed by 4 mfm words with the even bits.

; Similar formats: Vroom, et autre lankhor game

	incdir	Includes:
	include	RawDIC.i

		SLAVE_HEADER
		dc.b	1			; Slave version
		dc.b	0			; Slave flags
		dc.l	DSK_1			; Pointer to the first disk structure
		dc.l	Text			; Pointer to the text displayed in the imager window

		dc.b	"$VER:"
Text:		dc.b	"Disposable Hero imager V1.2",10,"by Jardel Bertrand (CFou!), Wepl on 22.12.2026",0
		cnop	0,4

DSK_1:		dc.l	DSK_2			; Pointer to next disk structure
		dc.w	1			; Disk structure version
		dc.w	0			; Disk flags
		dc.l	TL_1			; List of tracks which contain data
		dc.l	0			; UNUSED, ALWAYS SET TO 0!
		dc.l	FL_DISKIMAGE		; List of files to be saved
		dc.l	0			; Table of certain tracks with CRC values
		dc.l	0			; Alternative disk structure, if CRC failed
		dc.l	0			; Called before a disk is read
		dc.l	0			; Called after a disk has been read

DSK_2:		dc.l	0			; Pointer to next disk structure
		dc.w	1			; Disk structure version
		dc.w	0			; Disk flags
		dc.l	TL_2			; List of tracks which contain data
		dc.l	0			; UNUSED, ALWAYS SET TO 0!
		dc.l	FL_DISKIMAGE		; List of files to be saved
		dc.l	0			; Table of certain tracks with CRC values
		dc.l	0			; Alternative disk structure, if CRC failed
		dc.l	0			; Called before a disk is read
		dc.l	0			; Called after a disk has been read

TL_1:		TLENTRY	0,0,$1600,SYNC_STD,DMFM_STD
		TLENTRY	1,159,$1800,$4489,DMFM_disposable
		TLEND

TL_2:		TLENTRY	0,0,$1600,SYNC_STD,DMFM_NULL
		TLENTRY	1,159,$1800,$4489,DMFM_disposable
		TLEND

; decode one track
; IN:	a0 = APTR mfm data after sync
;	a1 = APTR destination
; OUT:	d0 = LONG error code

DMFM_disposable:
		cmp.w	#$5555,(a0)+		; byte $ff after sync
		bne	.error
		move.w	#$5555,d3
		move.w	#$1800/8-1,d2
.block		moveq	#4-1,d1
.word		move.w	(8,a0),d4		; even bits
		move.w	(a0)+,d0		; odd bits
		and.w	d3,d0
		and.w	d3,d4
		add.w	d0,d0
		or.w	d4,d0
		move.w	d0,(a1)+
		dbf	d1,.word
		addq.l	#8,a0			; skip even bits
		dbf	d2,.block
		moveq	#IERR_OK,d0
		rts

.error		moveq	#IERR_CHECKSUM,d0
		rts
