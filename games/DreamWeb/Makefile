
# where to install via 'make dest'
DEST := wart:dr/dreamweb

# two slaves are built from two separate sources
BASE = $(notdir $(CURDIR))
OCSSLAVESRC = dreamwebocs.asm
AGASLAVESRC = dreamwebaga.asm
SLAVESRC = $(OCSSLAVESRC) $(AGASLAVESRC)
SLAVE = $(BASE)OCS.Slave $(BASE)AGA.Slave

# replace default rule in Makemacros
slaves : $(SLAVE)

$(BASE)OCS.Slave : $(OCSSLAVESRC)
	$(DATE)
	$(ASM) $(ASMOUT)$@ $<

$(BASE)AGA.Slave : $(AGASLAVESRC)
	$(DATE)
	$(ASM) $(ASMOUT)$@ $<

# disable SLAVE rule in Makemacros
NOSLAVERULE = 1

include ../../Makemacros

