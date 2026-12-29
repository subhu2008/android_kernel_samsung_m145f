
SEC_SAMSUNG_EXPERIENCE_PLATFORM_CATEGORY ?= sep_lite_new
KBUILD_OPTIONS += TOUCH_ROOT=$(KERNEL_SRC)/$(M)
KBUILD_OPTIONS += MODNAME?=touch_dlkm
KBUILD_OPTIONS += SEC_SAMSUNG_EXPERIENCE_PLATFORM_CATEGORY=$(SEC_SAMSUNG_EXPERIENCE_PLATFORM_CATEGORY)

M ?= $(shell pwd)
MOD_SYMVER_BASE := $(abspath $(if $(O),$(O)/$(M),$(M))/..)
KBUILD_EXTRA_SYMBOLS := $(MOD_SYMVER_BASE)/display-drivers/msm/Module.symvers
KBUILD_EXTRA_SYMBOLS += $(MOD_SYMVER_BASE)/audio-kernel/Module.symvers
export KBUILD_EXTRA_SYMBOLS

all:
	$(MAKE) -C $(KERNEL_SRC) M=$(M) modules $(KBUILD_OPTIONS) KBUILD_EXTRA_SYMBOLS="$(KBUILD_EXTRA_SYMBOLS)"

modules_install:
	$(MAKE) INSTALL_MOD_STRIP=1 -C $(KERNEL_SRC) M=$(M) modules_install

%:
	$(MAKE) -C $(KERNEL_SRC) M=$(M) $@ $(KBUILD_OPTIONS)

clean:
	rm -f *.o *.ko *.mod.c *.mod.o *~ .*.cmd Module.symvers
	rm -rf .tmp_versions
