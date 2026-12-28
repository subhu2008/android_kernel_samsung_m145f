KERNEL_SRC ?= /lib/modules/$(shell uname -r)/build
M ?= $(shell pwd)

BT_ROOT ?= $(CURDIR)

KBUILD_OPTIONS += BT_ROOT=$(BT_ROOT)
MOD_SYMVER_BASE := $(abspath $(if $(O),$(O)/$(M),$(M))/..)
KBUILD_EXTRA_SYMBOLS := $(MOD_SYMVER_BASE)/wlan/platform/Module.symvers
ccflags-y += -I$(BT_ROOT)/../wlan/platform/inc

all:
	$(MAKE) -C $(KERNEL_SRC) M=$(M) modules $(KBUILD_OPTIONS) KBUILD_EXTRA_SYMBOLS="$(KBUILD_EXTRA_SYMBOLS)"

modules_install:
	$(MAKE) INSTALL_MOD_STRIP=1 -C $(KERNEL_SRC) M=$(M) modules_install

clean:
	$(MAKE) -C $(KERNEL_SRC) M=$(M) clean
