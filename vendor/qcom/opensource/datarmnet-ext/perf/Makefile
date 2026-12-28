#By default build for CLD
DATARMNET_CORE_PATH ?= datarmnet/core
DATARMNET_SHS_PATH ?= datarmnet-ext/shs
RMNET_CORE_INC_DIR ?= $(abspath $(CURDIR)/../../$(DATARMNET_CORE_PATH))
RMNET_PERF_SELECT := CONFIG_RMNET_PERF=m
KBUILD_OPTIONS += $(RMNET_PERF_SELECT)
KBUILD_OPTIONS += RMNET_CORE_INC_DIR=$(RMNET_CORE_INC_DIR)
KBUILD_OPTIONS += $(KBUILD_EXTRA) # Extra config if any

M ?= $(shell pwd)
MOD_SYMVER_BASE := $(abspath $(if $(O),$(O)/$(M),$(M))/../..)
KBUILD_EXTRA_SYMBOLS := $(MOD_SYMVER_BASE)/$(DATARMNET_CORE_PATH)/Module.symvers
KBUILD_EXTRA_SYMBOLS += $(MOD_SYMVER_BASE)/$(DATARMNET_SHS_PATH)/Module.symvers

all:
	$(MAKE) -C $(KERNEL_SRC) M=$(M) modules $(KBUILD_OPTIONS) KBUILD_EXTRA_SYMBOLS="$(KBUILD_EXTRA_SYMBOLS)"

modules_install:
	$(MAKE) INSTALL_MOD_STRIP=1 -C $(KERNEL_SRC) M=$(M) modules_install

clean:
	$(MAKE) -C $(KERNEL_SRC) M=$(M) clean
