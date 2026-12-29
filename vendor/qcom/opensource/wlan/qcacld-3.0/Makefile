KERNEL_SRC ?= /lib/modules/$(shell uname -r)/build

# The Make variable $(M) must point to the directory that contains the module
# source code (which includes this Makefile). It can either be an absolute or a
# relative path. If it is a relative path, then it must be relative to the
# kernel source directory (KERNEL_SRC). An absolute path can be obtained very
# easily through $(shell pwd). Generating a path relative to KERNEL_SRC is
# difficult and we accept some outside help by letting the caller override the
# variable $(M). Allowing a relative path for $(M) enables us to have the build
# system put output/object files (.o, .ko.) into a directory different from the
# module source directory.
M ?= $(shell pwd)

ifeq ($(WLAN_ROOT),)
ifneq ($(ANDROID_BUILD_TOP),)
# Kbuild prepends relative path from output dir to ANDROID_BUILD_TOP.
WLAN_ROOT_REL := $(shell python3 -c "import os.path; print(os.path.relpath('$(CURDIR)', '$(ANDROID_BUILD_TOP)'))")
KBUILD_OPTIONS := WLAN_ROOT=$(WLAN_ROOT_REL)
KBUILD_OPTIONS += WLAN_COMMON_ROOT=cmn
KBUILD_OPTIONS += WLAN_COMMON_INC=$(WLAN_ROOT_REL)/cmn
KBUILD_OPTIONS += WLAN_FW_API=$(WLAN_ROOT_REL)/../fw-api
else
# WLAN_ROOT must contain an absolute path (i.e. not a relative path)
KBUILD_OPTIONS := WLAN_ROOT=$(shell cd $(KERNEL_SRC); readlink -e $(M))
endif

# MODNAME should be qca_cld3_wlan for helium based platform
ifeq (qca_cld3, $(WLAN_CHIPSET))
KBUILD_OPTIONS += MODNAME?=$(WLAN_CHIPSET)_wlan
else
KBUILD_OPTIONS += MODNAME?=wlan
endif
KBUILD_OPTIONS += WLAN_CTRL_NAME?=wlan

#By default build for CLD
WLAN_SELECT := CONFIG_QCA_CLD_WLAN=m
KBUILD_OPTIONS += CONFIG_QCA_WIFI_ISOC=0
KBUILD_OPTIONS += CONFIG_QCA_WIFI_2_0=1
KBUILD_OPTIONS += CONFIG_CNSS_OUT_OF_TREE=y
KBUILD_OPTIONS += CONFIG_ICNSS2=m
KBUILD_OPTIONS += CONFIG_CNSS_GENL=m
KBUILD_OPTIONS += CONFIG_CNSS_UTILS=m
KBUILD_OPTIONS += CONFIG_WCNSS_MEM_PRE_ALLOC=m
KBUILD_OPTIONS += $(WLAN_SELECT)
MOD_SYMVER_BASE := $(abspath $(patsubst %/.wlan,%,$(if $(O),$(O)/$(M),$(M)))/..)
KBUILD_OPTIONS += KBUILD_EXTRA_SYMBOLS=$(MOD_SYMVER_BASE)/platform/Module.symvers
KBUILD_OPTIONS += $(KBUILD_EXTRA) # Extra config if any
endif

all:
	$(MAKE) -C $(KERNEL_SRC) M=$(M) modules $(KBUILD_OPTIONS)

modules_install:
	$(MAKE) INSTALL_MOD_STRIP=1 M=$(M) -C $(KERNEL_SRC) modules_install
	@if [ -n "$(INSTALL_MOD_PATH)" ]; then \
		find "$(INSTALL_MOD_PATH)/lib/modules" -type f \
			-path "*/$(or $(INSTALL_MOD_DIR),extra)/wlan.ko" \
			-exec sh -c 'mv -f "$$1" "$${1%/*}/qca_cld3_wlan.ko"' _ {} \; ; \
	fi

clean:
	$(MAKE) -C $(KERNEL_SRC) M=$(M) clean $(KBUILD_OPTIONS)
