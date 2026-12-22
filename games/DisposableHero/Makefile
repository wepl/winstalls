
# where to install via 'make dest'
DEST := wart:di/disposablehero

# two slaves are built from two separate sources
BASE = $(notdir $(CURDIR))
SLAVESRC = disposablehero.asm
CD32SLAVESRC = disposableherocd32.asm
SLAVE = $(BASE).Slave $(BASE)CD32.Slave

# replace default rule in Makemacros
slaves : $(SLAVE)

$(BASE).Slave : $(SLAVESRC)
	$(DATE)
	$(ASM) $(ASMOUT)$@ $<

$(BASE)CD32.Slave : $(CD32SLAVESRC)
	$(DATE)
	$(ASM) $(ASMOUT)$@ $<

# disable SLAVE rule in Makemacros
NOSLAVERULE = 1

include ../../Makemacros
