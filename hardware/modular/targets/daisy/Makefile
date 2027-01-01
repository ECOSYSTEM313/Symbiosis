# libDaisy handles startup, the Seed codec revisions and the internal flash map.
ifndef LIBDAISY_DIR
$(error Set LIBDAISY_DIR to a built libDaisy checkout. See README.md)
endif

SYSTEM_FILES_DIR := $(LIBDAISY_DIR)/core
CPP_STANDARD := -std=gnu++17
CPP_SOURCES := seed.cpp
OPT := -Os
TARGET := sym-seed
HOST_CXX ?= c++
PYTHON ?= python3

# Keep the two images and their dependency files separate when switching.
ifneq ($(PEDAL_DIR),)
TARGET := sym-dragon
override BUILD_DIR := build-dragon
PEDAL_OBJ := $(PEDAL_DIR)/lib/symbiosis-pedal.o
C_INCLUDES += -I$(PEDAL_DIR)/include
C_DEFS += -DSYM_DRAGON
LDFLAGS += $(PEDAL_OBJ)
endif

include $(SYSTEM_FILES_DIR)/Makefile

$(BUILD_DIR)/$(TARGET).elf: $(LIBDAISY_DIR)/build/libdaisy.a $(PEDAL_OBJ)

.PHONY: verify
verify: all
	$(HOST_CXX) -std=c++17 -Wall -Wextra -Werror panel_test.cpp -o $(BUILD_DIR)/panel_test
	$(BUILD_DIR)/panel_test
	$(PYTHON) verify_seed.py $(BUILD_DIR)/$(TARGET).elf --prefix "$(if $(GCC_PATH),$(GCC_PATH)/)arm-none-eabi-"
