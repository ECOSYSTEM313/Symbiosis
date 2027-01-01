# Read only a simple slug from the generated header.
DEVICE := $(shell sed -n 's/^\#define SYM_DEVICE_ID "\([A-Za-z0-9_-]*\)"$$/\1/p' sym_device.h)
ifeq ($(DEVICE),)
DEVICE := symbiosis
endif
NT_API_PATH ?= ../distingNT_API
ARM_CXX ?= arm-none-eabi-g++
OUTPUT ?= plugins/$(DEVICE).o

.PHONY: all
all: $(OUTPUT)

$(OUTPUT): plugin.cpp sym_device.h $(NT_API_PATH)/include/distingnt/api.h
	mkdir -p "$(@D)"
	$(ARM_CXX) -std=gnu++17 -mcpu=cortex-m7 -mfpu=fpv5-d16 -mfloat-abi=hard -mthumb \
		-fno-rtti -fno-exceptions -fno-math-errno -fno-tree-loop-distribute-patterns \
		-Os -fPIC -Wall -I"$(NT_API_PATH)/include" -c plugin.cpp -o "$@"
