KERNEL_SRC ?= /lib/modules/$(shell uname -r)/build

DATARMNET_CORE_PATH ?= datarmnet/core
RMNET_CORE_INC_DIR ?= $(abspath $(CURDIR)/../../$(DATARMNET_CORE_PATH))
KBUILD_OPTIONS := RMNET_SHS_ROOT=$(CURDIR)
KBUILD_OPTIONS += RMNET_CORE_INC_DIR=$(RMNET_CORE_INC_DIR)
KBUILD_OPTIONS += MODNAME?=rmnet_shs
M ?= $(shell pwd)
MOD_SYMVER_BASE := $(abspath $(if $(O),$(O)/$(M),$(M))/../..)
KBUILD_EXTRA_SYMBOLS := $(MOD_SYMVER_BASE)/$(DATARMNET_CORE_PATH)/Module.symvers

all:
	$(MAKE) -C $(KERNEL_SRC) M=$(M) modules $(KBUILD_OPTIONS) KBUILD_EXTRA_SYMBOLS="$(KBUILD_EXTRA_SYMBOLS)"

modules_install:
	$(MAKE) INSTALL_MOD_STRIP=1 -C $(KERNEL_SRC) M=$(M) modules_install

clean:
	$(MAKE) -C $(KERNEL_SRC) M=$(M) clean
