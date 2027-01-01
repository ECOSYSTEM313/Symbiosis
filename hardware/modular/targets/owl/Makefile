# Read only a simple slug from the generated header.
DEVICE := $(shell sed -n 's/^\#define SYM_DEVICE_ID "\([A-Za-z0-9_-]*\)"$$/\1/p' sym_device.h)
ifeq ($(DEVICE),)
DEVICE := symbiosis
endif
# Keep generated patch files local to this export.
OWL_SDK ?= ../OwlProgram
PLATFORM ?= owl2
PATCHNAME ?= $(DEVICE)
ifeq ($(filter $(PLATFORM),owl1 owl2 owl3 cli),)
$(error PLATFORM must be owl1, owl2, owl3 or cli)
endif

.PHONY: all
all:
	$(MAKE) -C "$(OWL_SDK)" BUILD="$(CURDIR)/Build" PATCHSOURCE="$(CURDIR)" \
		PATCHNAME="$(PATCHNAME)" PATCHCLASS=SymbiosisPatch PATCHFILE=SymbiosisPatch.hpp \
		PATCHIN=2 PATCHOUT=2 $(PLATFORM)
