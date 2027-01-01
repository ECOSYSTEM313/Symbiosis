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
ZIG ?= zig
DSP ?= zig

# Keep the two images and their dependency files separate when switching.
ifneq ($(PEDAL_DIR),)
TARGET := sym-dragon
override BUILD_DIR := build-dragon
PEDAL_OBJ := $(PEDAL_DIR)/lib/symbiosis-pedal.o
C_INCLUDES += -I$(PEDAL_DIR)/include
C_DEFS += -DSYM_DRAGON
LDFLAGS += $(PEDAL_OBJ)
else ifeq ($(DSP),zig)
C_DEFS += -DSYM_ZIG
BRIDGE := build/bridge.o
NATIVE := build/native.o
LDFLAGS += $(BRIDGE)
else ifeq ($(DSP),c)
override BUILD_DIR := build-c
else
$(error DSP must be zig or c)
endif

include $(SYSTEM_FILES_DIR)/Makefile

$(BUILD_DIR)/$(TARGET).elf: $(LIBDAISY_DIR)/build/libdaisy.a $(PEDAL_OBJ) $(BRIDGE)

ifneq ($(BRIDGE),)
ZIG_SOURCES := bridge.zig device.zig router.zig dsp.zig Makefile
$(BRIDGE): $(ZIG_SOURCES) | $(BUILD_DIR)
	"$(ZIG)" build-obj bridge.zig -Osmall -target thumb-freestanding-eabihf -mcpu cortex_m7+fp_armv8d16 -femit-bin=$@
$(NATIVE): $(ZIG_SOURCES) | $(BUILD_DIR)
	"$(ZIG)" build-obj bridge.zig -Osmall -fPIC -femit-bin=$@
endif

.PHONY: verify
verify: all $(NATIVE)
ifneq ($(BRIDGE),)
	"$(ZIG)" test bridge.zig -Osmall
endif
	$(HOST_CXX) -std=c++17 -Wall -Wextra -Werror $(if $(BRIDGE),-DSYM_ZIG) panel_test.cpp $(NATIVE) -o $(BUILD_DIR)/panel_test
	$(BUILD_DIR)/panel_test
	$(PYTHON) verify_seed.py $(BUILD_DIR)/$(TARGET).elf $(if $(BRIDGE),--zig) --prefix "$(if $(GCC_PATH),$(GCC_PATH)/)arm-none-eabi-"
