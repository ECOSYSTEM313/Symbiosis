ifndef LIBDAISY_DIR
$(error Set LIBDAISY_DIR to a built libDaisy checkout. See README.md)
endif

SYSTEM_FILES_DIR := $(LIBDAISY_DIR)/core
CPP_STANDARD := -std=gnu++17
CPP_SOURCES := patch.cpp
OPT := -Os
TARGET := sym-patch
HOST_CXX ?= c++
PYTHON ?= python3

include $(SYSTEM_FILES_DIR)/Makefile

$(BUILD_DIR)/$(TARGET).elf: $(LIBDAISY_DIR)/build/libdaisy.a

.PHONY: verify
verify: all
	$(HOST_CXX) -std=c++17 -Wall -Wextra panel_test.cpp -o $(BUILD_DIR)/panel_test
	$(BUILD_DIR)/panel_test
	$(PYTHON) verify_seed.py $(BUILD_DIR)/$(TARGET).elf --prefix "$(if $(GCC_PATH),$(GCC_PATH)/)arm-none-eabi-"
