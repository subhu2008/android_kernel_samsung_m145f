# Parallel external module build Makefile for SM-M145F (invoked via
# EXT_MODULES_MAKEFILE from kernel_platform/build/kernel/build.sh).
#
# All modules compile in parallel (respecting Module.symvers dependencies via
# Make's jobserver), then install sequentially with DEPMOD=true followed by a
# single depmod pass at the end to avoid redundant depmod invocations and
# staging races.

EXT_MOD_LIST := \
	vendor/qcom/opensource/mmrm-driver \
	vendor/qcom/opensource/mm-drivers/msm_ext_display \
	vendor/qcom/opensource/mm-drivers/sync_fence \
	vendor/qcom/opensource/mm-drivers/hw_fence \
	vendor/qcom/opensource/securemsm-kernel \
	vendor/qcom/opensource/display-drivers/msm \
	vendor/qcom/opensource/audio-kernel \
	vendor/qcom/opensource/touch-drivers \
	vendor/qcom/opensource/camera-kernel \
	vendor/qcom/opensource/video-driver \
	vendor/qcom/opensource/graphics-kernel \
	vendor/qcom/opensource/dataipa/drivers/platform/msm \
	vendor/qcom/opensource/datarmnet/core \
	vendor/qcom/opensource/datarmnet-ext/aps \
	vendor/qcom/opensource/datarmnet-ext/offload \
	vendor/qcom/opensource/datarmnet-ext/shs \
	vendor/qcom/opensource/datarmnet-ext/sch \
	vendor/qcom/opensource/datarmnet-ext/perf \
	vendor/qcom/opensource/datarmnet-ext/perf_tether \
	vendor/qcom/opensource/datarmnet-ext/wlan \
	vendor/qcom/opensource/wlan/platform \
	vendor/qcom/opensource/wlan/qcacld-3.0/.wlan \
	vendor/qcom/opensource/bt-kernel

BUILD_TARGETS := $(addprefix build-,$(EXT_MOD_LIST))

.PHONY: all install $(BUILD_TARGETS)

all: install

# Module.symvers ordering dependencies (matches KBUILD_EXTRA_SYMBOLS in module
# Makefiles and global mmrm-driver/Module.symvers from build.sh).
build-vendor/qcom/opensource/display-drivers/msm: \
	build-vendor/qcom/opensource/mmrm-driver \
	build-vendor/qcom/opensource/mm-drivers/msm_ext_display \
	build-vendor/qcom/opensource/mm-drivers/sync_fence \
	build-vendor/qcom/opensource/mm-drivers/hw_fence

build-vendor/qcom/opensource/camera-kernel: \
	build-vendor/qcom/opensource/mmrm-driver

build-vendor/qcom/opensource/video-driver: \
	build-vendor/qcom/opensource/mmrm-driver

build-vendor/qcom/opensource/touch-drivers: \
	build-vendor/qcom/opensource/display-drivers/msm \
	build-vendor/qcom/opensource/audio-kernel

build-vendor/qcom/opensource/wlan/qcacld-3.0/.wlan: \
	build-vendor/qcom/opensource/wlan/platform

build-vendor/qcom/opensource/bt-kernel: \
	build-vendor/qcom/opensource/wlan/platform

build-vendor/qcom/opensource/datarmnet-ext/aps: \
	build-vendor/qcom/opensource/datarmnet/core

build-vendor/qcom/opensource/datarmnet-ext/offload: \
	build-vendor/qcom/opensource/datarmnet/core

build-vendor/qcom/opensource/datarmnet-ext/shs: \
	build-vendor/qcom/opensource/datarmnet/core

build-vendor/qcom/opensource/datarmnet-ext/sch: \
	build-vendor/qcom/opensource/datarmnet/core

build-vendor/qcom/opensource/datarmnet-ext/perf_tether: \
	build-vendor/qcom/opensource/datarmnet/core

build-vendor/qcom/opensource/datarmnet-ext/wlan: \
	build-vendor/qcom/opensource/datarmnet/core

build-vendor/qcom/opensource/datarmnet-ext/perf: \
	build-vendor/qcom/opensource/datarmnet/core \
	build-vendor/qcom/opensource/datarmnet-ext/shs

# Build each module using the same M= path convention as build.sh.
# mmrm-driver clears KBUILD_EXTRA_SYMBOLS so it doesn't warn about its own
# missing Module.symvers before it is generated.
build-vendor/qcom/opensource/mmrm-driver:
	@mkdir -p "$(O)/../../vendor/qcom/opensource/mmrm-driver"
	$(MAKE) -C "../vendor/qcom/opensource/mmrm-driver" \
		M="../../vendor/qcom/opensource/mmrm-driver" \
		KERNEL_SRC="$(KERNEL_SRC)" O="$(O)" \
		KBUILD_EXTRA_SYMBOLS=""

build-vendor/qcom/opensource/audio-kernel:
	@rm -rf "$(O)/../../vendor/qcom/opensource/audio-kernel"
	@mkdir -p "$(O)/../../vendor/qcom/opensource/audio-kernel"
	$(MAKE) -C "../vendor/qcom/opensource/audio-kernel" \
		M="../../vendor/qcom/opensource/audio-kernel" \
		KERNEL_SRC="$(KERNEL_SRC)" O="$(O)"

$(filter-out build-vendor/qcom/opensource/mmrm-driver build-vendor/qcom/opensource/audio-kernel,$(BUILD_TARGETS)): build-%:
	@mkdir -p "$(O)/../../$*"
	$(MAKE) -C "../$*" \
		M="../../$*" \
		KERNEL_SRC="$(KERNEL_SRC)" O="$(O)"

# Install sequentially with DEPMOD=true, then run depmod once.
install: $(BUILD_TARGETS)
	@for mod in $(EXT_MOD_LIST); do \
		echo "  INSTALL $$mod"; \
		$(MAKE) -C "../$$mod" \
			M="../../$$mod" \
			KERNEL_SRC="$(KERNEL_SRC)" O="$(O)" \
			DEPMOD=true \
			INSTALL_MOD_PATH="$(INSTALL_MOD_PATH)" \
			INSTALL_MOD_DIR="extra/$$mod" \
			INSTALL_HDR_PATH="$(INSTALL_HDR_PATH)" \
			modules_install || exit 1; \
	done
	@kdir="$$(find "$(INSTALL_MOD_PATH)/lib/modules" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | head -n1)"; \
	if [ -n "$$kdir" ]; then \
		kver="$$(basename "$$kdir")"; \
		echo "  DEPMOD  $(INSTALL_MOD_PATH)/lib/modules/$$kver"; \
		depmod -b "$(INSTALL_MOD_PATH)" "$$kver"; \
	fi
