; ****************************************************************************
; PC Engine CD-ROM drive (CD1): the variables of pce_cd.asm
; CD_INIT zeroes CDV_ACTIVE .. CDV_TOC (exclusive); CD_DRVRESET zeroes
; CDV_LAT .. CDV_INTP (the fields of pcecdd_t::Reset), so keep the order.
;
; done by Paolo Pisati in 2026 and licensed under GPL v3
; ****************************************************************************

CDV_ACTIVE      .BLOCK  1       ; 1: CD mode (the System Card runs, with or without a disc)
CDV_LOADED      .BLOCK  1       ; 1: a disc is in the drive
CDV_NTRK        .BLOCK  1       ; the tracks of the disc (toc.last)
CDV_ENDLO       .BLOCK  1       ; the end of the disc (toc.end)
CDV_ENDHI       .BLOCK  1
CDV_NFILES      .BLOCK  1       ; the files of the .cue
CDV_NEXT        .BLOCK  1       ; the extents in use
CDV_FATLO       .BLOCK  1       ; FAT32 parameters of the SD card
CDV_FATHI       .BLOCK  1
CDV_CLULO       .BLOCK  1
CDV_CLUHI       .BLOCK  1
CDV_SHIFT       .BLOCK  1       ; log2 of the sectors per cluster
CDV_CBV         .BLOCK  1       ; 1: the SD buffer holds the block of the SD address registers
CDV_ERRS        .BLOCK  1       ; SD read errors and reads beyond a file (counted only)
CDV_KFILE       .BLOCK  1       ; the lookup cache: file, extent, blocks of the file before it
CDV_KEXT        .BLOCK  1
CDV_KBLO        .BLOCK  1
CDV_KBHI        .BLOCK  1
CDV_BLO         .BLOCK  1       ; the lookup: the SD block, the byte in it, the blocks left
CDV_BHI         .BLOCK  1
CDV_WITHIN      .BLOCK  1
CDV_REMLO       .BLOCK  1
CDV_REMHI       .BLOCK  1
CDV_EOF         .BLOCK  1       ; the parser: no more lines
CDV_PGLO        .BLOCK  1       ; the parser: PREGAP
CDV_PGHI        .BLOCK  1
CDV_CURF        .BLOCK  1       ; the parser: the file of the last FILE line (0xFFFF: none)
CDV_FSZLO       .BLOCK  1       ; the parser: its size
CDV_FSZHI       .BLOCK  1
CDV_XSLO        .BLOCK  1       ; CD_MAPF: the first cluster of the extent
CDV_XSHI        .BLOCK  1
CDV_FH          .BLOCK  12      ; FAT32$FDH_STRUCT_SIZE: the .bin files while they are mapped
CDV_STATE       .BLOCK  1       ; the drive (pcecdd_t); from CDV_LAT to CDV_INTP: Reset
CDV_LAT         .BLOCK  1       ; latency (ticks)
CDV_ADLY        .BLOCK  1       ; audiodelay
CDV_INDEX       .BLOCK  1       ; the track (0 = track 1)
CDV_LBALO       .BLOCK  1
CDV_LBAHI       .BLOCK  1
CDV_HASST       .BLOCK  1       ; has_status
CDV_STAT        .BLOCK  1       ; stat
CDV_DREQ        .BLOCK  1       ; data_req
CDV_CRN         .BLOCK  1       ; can_read_next
CDV_CSTLO       .BLOCK  1       ; CDDAStart
CDV_CSTHI       .BLOCK  1
CDV_CENDLO      .BLOCK  1       ; CDDAEnd
CDV_CENDHI      .BLOCK  1
CDV_CMODE       .BLOCK  1       ; CDDAMode
CDV_SUBQ        .BLOCK  1       ; subq_pend
CDV_INTP        .BLOCK  1       ; int_pend
CDV_CNT         .BLOCK  1       ; cnt (sectors left)
CDV_CFIRST      .BLOCK  1       ; CDDAFirst
CDV_SENSE       .BLOCK  4       ; key, asc, ascq, fru
CDV_COMM        .BLOCK  14      ; the command bytes (13: bit 7 = fast seek)
CDV_ARMED       .BLOCK  1       ; the poll timer (pcecd_poll): armed, next tick, adj
CDV_PT          .BLOCK  1
CDV_ADJ         .BLOCK  1
CDV_Q           .BLOCK  10      ; the subcode Q bytes of this tick
CDV_SAVDEV      .BLOCK  1       ; the device and window of the Shell
CDV_SAVWIN      .BLOCK  1
CDV_TOC         .BLOCK  800     ; 100 tracks (the last one: the end) x CD_TRKW words
CDV_FX          .BLOCK  100     ; the first extent of each file (and of the next one)
CDV_EXT         .BLOCK  1536    ; CD_MAXEXT x 4 words: first SD block, blocks
CDV_LINE        .BLOCK  128     ; a line of the .cue
CDV_ZTRK        .BLOCK  8       ; a track that is not there (all zero)
