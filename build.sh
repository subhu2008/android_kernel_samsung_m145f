#!/bin/bash

# Initialize git submodules
git submodule update --init --recursive || true

export WDIR="$(dirname $(readlink -f $0))" && cd "$WDIR"
export MERGE_CONFIG="${WDIR}/kernel_platform/common/scripts/kconfig/merge_config.sh"

# ccache - keep the cache outside of out/ so it survives clean builds and can
# be persisted by CI between runs.
export USE_CCACHE="${USE_CCACHE:-1}"
if [ "$USE_CCACHE" = "1" ]; then
    if ! command -v ccache >/dev/null 2>&1; then
        echo -e "[-] Error: ccache is not installed. Install it or set USE_CCACHE=0\n" >&2
        exit 1
    fi

    export CCACHE_DIR="${CCACHE_DIR:-${WDIR}/.ccache}"
    export CCACHE_BASEDIR="${CCACHE_BASEDIR:-${WDIR}}"
    export CCACHE_DEPEND="${CCACHE_DEPEND:-true}"
    export CCACHE_COMPILERCHECK="${CCACHE_COMPILERCHECK:-content}"
    export CCACHE_SLOPPINESS="${CCACHE_SLOPPINESS:-time_macros}"
    export CCACHE_COMPRESS="${CCACHE_COMPRESS:-true}"
    export CCACHE_COMPRESSLEVEL="${CCACHE_COMPRESSLEVEL:-6}"
    export CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-4G}"
    # Keep ccache available inside the restricted hermetic toolchain PATH.
    export ADDITIONAL_HOST_TOOLS="${ADDITIONAL_HOST_TOOLS:-} ccache"

    mkdir -p "$CCACHE_DIR"
    ccache --max-size="$CCACHE_MAXSIZE" >/dev/null 2>&1 || true
    ccache -z >/dev/null 2>&1 || true
    trap 'ccache --show-stats || true' EXIT

    echo -e "[+] ccache enabled (dir: ${CCACHE_DIR}, max: ${CCACHE_MAXSIZE})\n"
fi

export KEEP_OUT_DIR="${KEEP_OUT_DIR:-0}"
export USE_DYNAMIC_MTIME="${USE_DYNAMIC_MTIME:-0}"
export DYNAMIC_MTIME_SCRIPT="${DYNAMIC_MTIME_SCRIPT:-${WDIR}/.github/scripts/dynamic_mtime.sh}"
export DYNAMIC_CACHE_DIR="${DYNAMIC_CACHE_DIR:-${WDIR}/out/dynamic_cache}"

rm -rf "${WDIR}/dist" && mkdir -p "${WDIR}/dist"
if [ "$KEEP_OUT_DIR" != "1" ]; then
    rm -rf "${WDIR}/out"
fi
mkdir -p "${WDIR}/out"

# Download and install Toolchain
if [ ! -d "${WDIR}/kernel_platform/prebuilts" ]; then
    echo -e "[+] Downloading and installing Toolchain...\n"
    sudo apt install rsync p7zip-full -y
    curl -LO https://github.com/ravindu644/android_kernel_sm_x810/releases/download/toolchain/qcom-5.15-toolchain.tar.gz.zip
    curl -LO https://github.com/ravindu644/android_kernel_sm_x810/releases/download/toolchain/qcom-5.15-toolchain.tar.gz.z01
    7z x qcom-5.15-toolchain.tar.gz.zip && rm qcom-5.15-toolchain.tar.gz.zip qcom-5.15-toolchain.tar.gz.z01
    tar -xf qcom-5.15-toolchain.tar.gz && rm qcom-5.15-toolchain.tar.gz
    mv prebuilts "${WDIR}/kernel_platform" && chmod -R +x "${WDIR}/kernel_platform/prebuilts"    
fi

echo -e "[+] Toolchain installed...\n"

if [ "$USE_DYNAMIC_MTIME" = "1" ] && [ -x "$DYNAMIC_MTIME_SCRIPT" ]; then
    echo -e "[+] Tracking source mtimes before external setup scripts...\n"
    mkdir -p "$DYNAMIC_CACHE_DIR"
    "$DYNAMIC_MTIME_SCRIPT" -t -d "${WDIR}/kernel_platform/common" -k gki-kernel || exit 1
    "$DYNAMIC_MTIME_SCRIPT" -t -d "${WDIR}/kernel_platform/msm-kernel" -k msm-kernel || exit 1
    "$DYNAMIC_MTIME_SCRIPT" -t -d "${WDIR}/vendor" -k vendor || exit 1
fi

# Integrate BakaSU (Formerly Resukisu)
cd kernel_platform/common

curl -LSs "https://raw.githubusercontent.com/Baka-SU/BakaSU/main/kernel/setup.sh" | bash

cd ${WDIR}

# Integrate BBG

cd kernel_platform/common

wget -O- https://github.com/vc-teahouse/Baseband-guard/raw/main/setup.sh | bash

sed -i '/^config LSM$/,/^help$/{ /^[[:space:]]*default/ { /baseband_guard/! s/selinux/selinux,baseband_guard/ } }' ${WDIR}/kernel_platform/common/security/Kconfig

cd ${WDIR}

# Integrate Nomount
cd kernel_platform/common

curl https://raw.githubusercontent.com/maxsteeel/nomount/refs/heads/dev/kernel/setup.sh | bash -

cd ${WDIR}

#1. target config
export MODEL="a05s"
export PROJECT_NAME=${MODEL}
export REGION="eur"
export CARRIER="open"
export TARGET_BUILD_VARIANT="user"


#2. sm8550 common config
CHIPSET_NAME="sm6225"

export ANDROID_BUILD_TOP="${WDIR}"
export TARGET_PRODUCT=gki
export TARGET_BOARD_PLATFORM=gki

export ANDROID_PRODUCT_OUT=${ANDROID_BUILD_TOP}/out/target/product/${MODEL}
export OUT_DIR=${ANDROID_BUILD_TOP}/out/msm-${CHIPSET_NAME}-${CHIPSET_NAME}-${TARGET_PRODUCT}

# for Lcd(techpack) driver build
export KBUILD_EXTRA_SYMBOLS="${ANDROID_BUILD_TOP}/out/vendor/qcom/opensource/mmrm-driver/Module.symvers"

# Run menuconfig only if you want to.
# It's better to use MAKE_MENUCONFIG=0 when everything is already properly enabled, disabled, or configured.
export MAKE_MENUCONFIG=0

HERMETIC_VALUE=1
if [ "$MAKE_MENUCONFIG" = "1" ]; then
    HERMETIC_VALUE=0
fi

# Set commit hash
export COMMIT_HASH=$(git rev-parse --short HEAD)

# Localversion
export LOCALVERSION="-subhu2008-a05s-kernel-ds-${COMMIT_HASH}"

# custom build options
export GKI_BUILDSCRIPT="./kernel_platform/build/android/prepare_vendor.sh"
export BUILD_OPTIONS=(
    RECOMPILE_KERNEL=1
    SKIP_MRPROPER=1
    TRIM_NONLISTED_KMI=0
    KMI_ENFORCED=0
    HERMETIC_TOOLCHAIN=$HERMETIC_VALUE
    KMI_SYMBOL_LIST_STRICT_MODE=0
    BUILD_CHECK_FREEZED_ABI=0
    ABI_DEFINITION=""
    LTO="thin"
)

# Wrap up external modules under EXT_MODULES
export EXT_MODULES="../vendor/qcom/opensource/mmrm-driver
     ../vendor/qcom/opensource/mm-drivers/msm_ext_display
     ../vendor/qcom/opensource/mm-drivers/sync_fence
     ../vendor/qcom/opensource/mm-drivers/hw_fence
     ../vendor/qcom/opensource/securemsm-kernel
     ../vendor/qcom/opensource/display-drivers/msm
     ../vendor/qcom/opensource/audio-kernel
     ../vendor/qcom/opensource/touch-drivers
     ../vendor/qcom/opensource/camera-kernel
     ../vendor/qcom/opensource/video-driver
     ../vendor/qcom/opensource/graphics-kernel
     ../vendor/qcom/opensource/dataipa/drivers/platform/msm
     ../vendor/qcom/opensource/datarmnet/core
     ../vendor/qcom/opensource/datarmnet-ext/aps
     ../vendor/qcom/opensource/datarmnet-ext/offload
     ../vendor/qcom/opensource/datarmnet-ext/shs
     ../vendor/qcom/opensource/datarmnet-ext/sch
     ../vendor/qcom/opensource/datarmnet-ext/perf
     ../vendor/qcom/opensource/datarmnet-ext/perf_tether
     ../vendor/qcom/opensource/datarmnet-ext/wlan
     ../vendor/qcom/opensource/wlan/platform
     ../vendor/qcom/opensource/wlan/qcacld-3.0/.wlan
     ../vendor/qcom/opensource/bt-kernel"

#3. build kernel
if [ "$USE_DYNAMIC_MTIME" = "1" ] && [ -x "$DYNAMIC_MTIME_SCRIPT" ]; then
    echo -e "[+] Updating source mtimes via dynamic_mtime.sh...\n"
    "$DYNAMIC_MTIME_SCRIPT" -u -d "${WDIR}/kernel_platform/common" -k gki-kernel || exit 1
    "$DYNAMIC_MTIME_SCRIPT" -u -d "${WDIR}/kernel_platform/msm-kernel" -k msm-kernel || exit 1
    "$DYNAMIC_MTIME_SCRIPT" -u -d "${WDIR}/vendor" -k vendor || exit 1
fi

env ${BUILD_OPTIONS[@]} "${GKI_BUILDSCRIPT}" sec ${TARGET_PRODUCT} || exit 1

#4. copy kernel image and boot.img to dist directory
if [ -f "${OUT_DIR}/dist/boot.img" ]; then
    cp "${OUT_DIR}/dist/boot.img" "${WDIR}/boot.img"
else
    echo -e "[-] Error: boot.img not found\n"
    exit 1
fi

if [ -f "${OUT_DIR}/dist/Image" ]; then
    cp "${OUT_DIR}/dist/Image" "${WDIR}/dist/Image"
else
    echo -e "[-] Error: Image not found\n"
    exit 1
fi

echo -e "[+] Kernel build completed successfully\n"
exit 0
