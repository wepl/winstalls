#
# Makefile for WHDLoad.Audio, the audio plugin for WHDLoad
# the plugin must be copied to the directory where WHDLoad is located
#

INCLUDE=../include

include ../Maketools

PLUGIN=WHDLoad.Audio

DIAG=$(PLUGIN).diag
INPUTS=$(PLUGIN).asm vs1063a.s amigus.s zz9000.s a314.s amiblaster.s prelude.s vs1063a-patches.bin $(INCLUDE)/whdaudio.i $(INCLUDE)/whdload.i

.PHONY: all diag clean
all : $(PLUGIN)

diag : $(DIAG)
$(DIAG) : DIAGDEF=$(ASMDEF)ZZ9000_DIAG=1

$(PLUGIN) $(DIAG) : $(INPUTS) .date
	$(ASM) $(DIAGDEF) $(ASMOUT)$@ $<

.date : $(INPUTS)
	$(DATE)

clean :
	$(RM) $(PLUGIN) $(DIAG) .date .depend.*

