#By default build for CLD
DATARMNET_CORE_PATH ?= datarmnet/core
RMNET_CORE_INC_DIR ?= $(abspath $(CURDIR)/../../$(DATARMNET_CORE_PATH))
RMNET_OFFLOAD_SELECT := CONFIG_RMNET_OFFLOAD=m
KBUILD_OPTIONS += $(RMNET_OFFLOAD_SELECT)
KBUILD_OPTIONS += RMNET_CORE_INC_DIR=$(RMNET_CORE_INC_DIR)
KBUILD_OPTIONS += $(KBUILD_EXTRA) # Extra config if any

M ?= $(shell pwd)
MOD_SYMVER_BASE := $(abspath $(if $(O),$(O)/$(M),$(M))/../..)
KBUILD_EXTRA_SYMBOLS := $(MOD_SYMVER_BASE)/$(DATARMNET_CORE_PATH)/Module.symvers

all:
	$(MAKE) -C $(KERNEL_SRC) M=$(M) modules $(KBUILD_OPTIONS) KBUILD_EXTRA_SYMBOLS="$(KBUILD_EXTRA_SYMBOLS)"

modules_install:
	$(MAKE) INSTALL_MOD_STRIP=1 -C $(KERNEL_SRC) M=$(M) modules_install

clean:
	$(MAKE) -C $(KERNEL_SRC) M=$(M) clean
