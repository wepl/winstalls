
        ; maupiti island imager

        ; A track contains $1800 bytes of data.

        ; track format description:

        ; sync ($4489)
        ; 1 unused byte
        ; $1800 bytes data
        ; 0 word checksum

        ; The checksum test is quite strange, a CRC16 calculation is done
        ; which always leads to 0 when everything went ok.
        ; Part of the CRC16 calculation are also 3 sync signal words and
        ; the unused byte following the sync, and ofcourse the checksum.

        ; The MFM decoding is done by skipping all odd bits in the bitstream.

        ; Similar formats: Vroom, et autre lankhor game

                incdir  Includes:
                include RawDIC.i

                SLAVE_HEADER
                dc.b    1       ; Slave version
                dc.b    0       ; Slave flags
                dc.l    DSK_1   ; Pointer to the first disk structure
                dc.l    Text    ; Pointer to the text displayed in the imager window

                dc.b    "$VER:"
Text:           dc.b    "Disposable Hero imager V1.1",10,"by Jardel Bertrand (CFou!) on 03.09.2001",0
                cnop    0,4

DSK_1:          dc.l    DSK_2               ; Pointer to next disk structure
                dc.w    1               ; Disk structure version
                dc.w    0                ; Disk flags
                dc.l    TL_1            ; List of tracks which contain data
                dc.l    0               ; UNUSED, ALWAYS SET TO 0!
                dc.l    FL_DISKIMAGE    ; List of files to be saved
                dc.l    0               ; Table of certain tracks with CRC values
                dc.l    0               ; Alternative disk structure, if CRC failed
                dc.l    0            ; Called before a disk is read
                dc.l    0               ; Called after a disk has been read


DSK_2:          dc.l    0               ; Pointer to next disk structure
                dc.w    1               ; Disk structure version
                dc.w    0                ; Disk flags
                dc.l    TL_2            ; List of tracks which contain data
                dc.l    0               ; UNUSED, ALWAYS SET TO 0!
                dc.l    FL_DISKIMAGE    ; List of files to be saved
                dc.l    0               ; Table of certain tracks with CRC values
                dc.l    0               ; Alternative disk structure, if CRC failed
                dc.l    0            ; Called before a disk is read
                dc.l    0               ; Called after a disk has been read



TL_1:
                TLENTRY 0,0,$1600,SYNC_STD,DMFM_STD
                TLENTRY 1,159,$1800,$4489,DMFM_disposable
                TLEND

TL_2:
                TLENTRY 0,0,$1600,SYNC_STD,DMFM_NULL
                TLENTRY 1,159,$1800,$4489,DMFM_disposable
                TLEND
DMFM_disposable:
t:
 ;       bra t
        exg.l a0,a1
        move.l a0,a3
        move.l d0,d7
_ADR000000
;        CMP.W   #$4489,(A1)+
;        BEQ.S   _ADR000000
        add.l #2,a1
        CMP.W   #$5555,-(A1)
        BNE     _ADR000058
        LEA     2(A1),A4
        MOVE.L  #$2FF,D6
        MOVEM.L D0-D3/A0-A4,-(SP)
_ADR00001C
       MOVEM.L D0-D3/A0-A2,-(SP)
        LEA     (A3),A0
        LEA     (A4),A1
        LEA     8(A1),A2
        MOVEQ   #4,D0
        MOVEQ   #0,D1
        MOVEQ   #0,D2
        MOVEQ   #0,D3
        bsr decode
        MOVEM.L (SP)+,D0-D3/A0-A2
        ADDQ.L  #8,A3
        LEA     $10(A4),A4
        DBRA    D6,_ADR00001C

        MOVEM.L (SP)+,D0-D3/A0-A4
        MOVE.L  #0,D0
        RTS

_ADR000058
checkerror:
_ADR00003E:
       MOVEQ   #-$1,D0
        RTS

decode:
        MOVEM.L D0-D7/A0-A6,-(SP)
        MOVE.W  #$5555,D7
        TST.L   D3
        BEQ.S   lbC00002C
lbC00000C       MOVE.L  (A1),D4
        LSR.L   D3,D4
        MOVE.L  (A2),D5
        LSR.L   D3,D5
        AND.W   D7,D4
        AND.W   D7,D5
        ADD.W   D4,D4
        OR.W    D5,D4
        MOVE.W  D4,(A0)+
        LEA     2(A1,D1.L),A1
        LEA     2(A2,D2.L),A2
        SUBQ.L  #1,D0
        BNE.S   lbC00000C
        BRA.S   lbC000046

lbC00002C       MOVE.W  (A1),D4
        MOVE.W  (A2),D5
        AND.W   D7,D4
        AND.W   D7,D5
        ADD.W   D4,D4
        OR.W    D5,D4
        MOVE.W  D4,(A0)+
        LEA     2(A1,D1.L),A1
        LEA     2(A2,D2.L),A2
        SUBQ.L  #1,D0
        BNE.S   lbC00002C
lbC000046
       MOVEM.L (SP)+,D0-D7/A0-A6
        RTS

 
