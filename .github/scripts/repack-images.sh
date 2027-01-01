#!/usr/bin/env bash
#
# Repack the stock Samsung SM-M145F / SM-A057F partition images with the
# modules produced by build.sh:
#   - vendor_boot.img  (290 stock ramdisk modules + updated metadata/fstab)
#   - vendor_dlkm.img  (253 modules from vendor_dlkm.modules.load)
#   - system_dlkm.img  (staged system_dlkm modules/metadata)
#
# Outputs are written to ${REPACK_DIR:-dist}/vendor_boot.img,
# vendor_dlkm.img and system_dlkm.img, signed with the AOSP testkey.
#
# By default the stock Samsung images are read from the repository prebuilt/
# directory (compressed as *.img.xz, or split as *.img.xz.part-*, or raw *.img).
# They are extracted into WORK_DIR and SHA-256 verified; prebuilt files are never
# modified.
#
# Environment overrides:
#   STOCK_VENDOR_BOOT[/_URL]  local raw image path or explicit URL override
#   STOCK_VENDOR_DLKM[/_URL]  local raw image path or explicit URL override
#   STOCK_SYSTEM_DLKM[/_URL]  local raw image path or explicit URL override
#   PREBUILT_DIR              stock image directory (default: <repo>/prebuilt)
#   DIST_DIR                  build module dist dir
#   REPACK_DIR                output directory (default: <repo>/dist)
#   WORK_DIR                  keep/use an explicit work directory
#   LKM_TOOLS_DIR             path to ravindu644/LKM_Tools (cloned if unset)
#   LKM_TOOLS_REF             commit/branch for LKM_Tools clone
#   AVB_KEY                   AVB signing key
#   KEEP_WORK_DIR=1           do not delete WORK_DIR on exit

set -euo pipefail

WDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "${WDIR}"

if [ "$(id -u)" -eq 0 ]; then
    SUDO=()
else
    SUDO=(sudo)
fi

ANDROID_OUT="${ANDROID_OUT:-${WDIR}/out/msm-sm6225-sm6225-gki}"
DIST_DIR="${DIST_DIR:-${ANDROID_OUT}/dist}"
REPACK_DIR="${REPACK_DIR:-${WDIR}/dist}"
AVBTOOL="${AVBTOOL:-${WDIR}/kernel_platform/prebuilts/kernel-build-tools/linux-x86/bin/avbtool}"
if [ ! -x "${AVBTOOL}" ]; then
    AVBTOOL="${WDIR}/kernel_platform/build/kernel/build-tools/path/linux-x86/avbtool"
fi
AVB_KEY="${AVB_KEY:-${WDIR}/kernel_platform/tools/mkbootimg/gki/testdata/testkey_rsa4096.pem}"
PREBUILT_DIR="${PREBUILT_DIR:-${WDIR}/prebuilt}"
LKM_TOOLS_URL="${LKM_TOOLS_URL:-https://github.com/ravindu644/LKM_Tools.git}"
LKM_TOOLS_REF="${LKM_TOOLS_REF:-a27baca7ba68348608b397ea0a4a307f84ff5e0c}"
LKM_TOOLS_DIR="${LKM_TOOLS_DIR:-}"
LLVM_STRIP="${LLVM_STRIP:-}"
if [ -z "${LLVM_STRIP}" ]; then
    LLVM_STRIP="$(find "${WDIR}/kernel_platform/prebuilts/clang/host/linux-x86" -maxdepth 3 -type f -name llvm-strip 2>/dev/null | sort | tail -n1 || true)"
fi
if [ -z "${LLVM_STRIP}" ]; then
    LLVM_STRIP="$(command -v llvm-strip || true)"
fi

# Resolve tools before touching PATH, so the host erofs-utils/kmod are used
# instead of older copies bundled in the kernel prebuilt toolchain.
PATH="${PATH}:/usr/sbin:/sbin"
export PATH
AMG_BIN="$(command -v amg || true)"
MKFS_EROFS="$(command -v mkfs.erofs || true)"
FSCK_EROFS="$(command -v fsck.erofs || true)"
DEPMOD_BIN="$(command -v depmod || true)"
XZ_BIN="$(command -v xz || true)"
AVBTOOL_DIR="$(dirname "${AVBTOOL}")"

if [ ! -d "${DIST_DIR}" ]; then
    echo "ERROR: build dist directory not found: ${DIST_DIR}" >&2
    exit 1
fi
if [ ! -x "${AVBTOOL}" ]; then
    echo "ERROR: avbtool not found: ${AVBTOOL}" >&2
    exit 1
fi
if [ ! -f "${AVB_KEY}" ]; then
    echo "ERROR: AVB key not found: ${AVB_KEY}" >&2
    exit 1
fi
for tool in "${AMG_BIN}" "${MKFS_EROFS}" "${FSCK_EROFS}" "${DEPMOD_BIN}" "${XZ_BIN}"; do
    if [ -z "${tool}" ] || [ ! -x "${tool}" ]; then
        echo "ERROR: required repack tool not found in PATH" >&2
        exit 1
    fi
done
if ! command -v python3 >/dev/null 2>&1; then
    echo "ERROR: required tool not found in PATH: python3" >&2
    exit 1
fi
if [ -z "${LKM_TOOLS_DIR}" ] && ! command -v git >/dev/null 2>&1; then
    echo "ERROR: required tool not found in PATH: git (needed to fetch LKM_Tools)" >&2
    exit 1
fi
if [ -n "${STOCK_VENDOR_BOOT_URL:-}${STOCK_VENDOR_DLKM_URL:-}${STOCK_SYSTEM_DLKM_URL:-}" ] \
        && ! command -v curl >/dev/null 2>&1; then
    echo "ERROR: required tool not found in PATH: curl" >&2
    exit 1
fi

mkdir -p "${REPACK_DIR}"

if [ -n "${WORK_DIR:-}" ]; then
    mkdir -p "${WORK_DIR}"
    CLEAN_WORK=0
else
    WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/repack-images.XXXXXX")"
    CLEAN_WORK=1
fi

cleanup() {
    if [ "${CLEAN_WORK}" -eq 1 ] && [ "${KEEP_WORK_DIR:-0}" != "1" ]; then
        "${SUDO[@]}" rm -rf "${WORK_DIR}"
    fi
}
trap cleanup EXIT

if [ -z "${LKM_TOOLS_DIR}" ]; then
    LKM_TOOLS_DIR="${WORK_DIR}/LKM_Tools"
    echo "[+] Cloning ravindu644/LKM_Tools (${LKM_TOOLS_REF})"
    git clone --quiet "${LKM_TOOLS_URL}" "${LKM_TOOLS_DIR}"
    git -C "${LKM_TOOLS_DIR}" checkout --quiet "${LKM_TOOLS_REF}"
fi
for script in 01.module_dep.sh 02.prepare_vendor_boot_modules.sh 03.prepare_vendor_dlkm.sh; do
    if [ ! -f "${LKM_TOOLS_DIR}/${script}" ]; then
        echo "ERROR: LKM_Tools script not found: ${LKM_TOOLS_DIR}/${script}" >&2
        exit 1
    fi
done

LKM_WORK="${WORK_DIR}/lkm"
mkdir -p "${LKM_WORK}/vendor_boot" "${LKM_WORK}/vendor_dlkm"
STAGING_DIR="${ANDROID_OUT}/staging"
if [ ! -d "${STAGING_DIR}/lib/modules" ]; then
    echo "ERROR: kernel module staging directory not found: ${STAGING_DIR}/lib/modules" >&2
    exit 1
fi

# ---------------------------------------------------------------------------
# Stock images
# ---------------------------------------------------------------------------
STOCK_DIR="${WORK_DIR}/stock"
mkdir -p "${STOCK_DIR}"
PREPARED_STOCK=""

prepare_stock() {
    local name="$1"
    local expected_sha="$2"
    local env_path="$3"
    local env_url="$4"
    local out="${STOCK_DIR}/${name}.img"
    local src=""

    if [ -n "${env_path}" ]; then
        if [ ! -s "${env_path}" ]; then
            echo "ERROR: stock image not found: ${env_path}" >&2
            exit 1
        fi
        echo "[+] Using stock image override: ${env_path}"
        src="${env_path}"
    elif [ -n "${env_url}" ]; then
        echo "[+] Downloading stock image: ${env_url}"
        curl -fsSL --retry 3 --retry-delay 2 -o "${out}.part" "${env_url}"
        mv "${out}.part" "${out}"
        src="${out}"
    elif [ -s "${PREBUILT_DIR}/${name}.img" ]; then
        echo "[+] Using prebuilt stock image: ${PREBUILT_DIR}/${name}.img"
        src="${PREBUILT_DIR}/${name}.img"
    elif [ -s "${PREBUILT_DIR}/${name}.img.xz" ]; then
        echo "[+] Decompressing prebuilt stock image: ${PREBUILT_DIR}/${name}.img.xz"
        "${XZ_BIN}" -dc "${PREBUILT_DIR}/${name}.img.xz" > "${out}"
        src="${out}"
    else
        local parts=()
        while IFS= read -r part; do
            parts+=("${part}")
        done < <(find "${PREBUILT_DIR}" -maxdepth 1 -type f \
            -name "${name}.img.xz.part-*" 2>/dev/null | LC_ALL=C sort)
        if [ "${#parts[@]}" -eq 0 ]; then
            echo "ERROR: stock image ${name} not found in ${PREBUILT_DIR} (expected ${name}.img, ${name}.img.xz, or ${name}.img.xz.part-*)" >&2
            exit 1
        fi
        echo "[+] Joining/decompressing prebuilt stock image parts: ${PREBUILT_DIR}/${name}.img.xz.part-*"
        cat "${parts[@]}" | "${XZ_BIN}" -dc > "${out}"
        src="${out}"
    fi

    local got_sha
    got_sha="$(sha256sum "${src}" | awk '{print $1}')"
    if [ "${got_sha}" != "${expected_sha}" ]; then
        if [ "${SKIP_STOCK_SHA256_CHECK:-0}" = "1" ]; then
            echo "[!] Warning: unexpected SHA-256 for ${src}: ${got_sha}" >&2
        else
            echo "ERROR: unexpected SHA-256 for ${src}: ${got_sha} (expected ${expected_sha})" >&2
            exit 1
        fi
    fi
    PREPARED_STOCK="${src}"
}

prepare_stock "vendor_boot" \
    "acd6f3b12f0849c62b8ad44a826a2b5a9be69dec7ab92df31cba4da82ad6a71d" \
    "${STOCK_VENDOR_BOOT:-}" "${STOCK_VENDOR_BOOT_URL:-}"
STOCK_VENDOR_BOOT="${PREPARED_STOCK}"
prepare_stock "vendor_dlkm" \
    "0acf885b7e9b3516177531c4903afad78fd3c289d39dedecc0319921ef4a255d" \
    "${STOCK_VENDOR_DLKM:-}" "${STOCK_VENDOR_DLKM_URL:-}"
STOCK_VENDOR_DLKM="${PREPARED_STOCK}"
prepare_stock "system_dlkm" \
    "35c791fd457c1488c10181df48a78bfe10331f090ed2ef17e5dfff8355741d76" \
    "${STOCK_SYSTEM_DLKM:-}" "${STOCK_SYSTEM_DLKM_URL:-}"
STOCK_SYSTEM_DLKM="${PREPARED_STOCK}"

VENDOR_STAGE="$(find "${ANDROID_OUT}/staging/vendor_dlkm_staging/lib/modules" -mindepth 1 -maxdepth 1 -type d | sort | head -n1)"
SYSTEM_STAGE="$(find "${ANDROID_OUT}/gki_kernel/staging/system_dlkm_staging/lib/modules" -mindepth 1 -maxdepth 1 -type d | sort | head -n1)"
if [ -z "${VENDOR_STAGE}" ] || [ ! -d "${VENDOR_STAGE}" ]; then
    echo "ERROR: vendor_dlkm staging metadata directory not found" >&2
    exit 1
fi
if [ -z "${SYSTEM_STAGE}" ] || [ ! -d "${SYSTEM_STAGE}" ]; then
    echo "ERROR: system_dlkm staging metadata directory not found" >&2
    exit 1
fi
KERNEL_VERSION="$(basename "${SYSTEM_STAGE}")"
if [ "$(basename "${VENDOR_STAGE}")" != "${KERNEL_VERSION}" ]; then
    echo "[!] Warning: staging kernel versions differ (ok with CONFIG_MODVERSIONS=y): vendor=$(basename "${VENDOR_STAGE}") vs system=${KERNEL_VERSION}" >&2
fi

STOCK_TIMESTAMP=1640995200

# ---------------------------------------------------------------------------
# AVB signing helper
# ---------------------------------------------------------------------------
sign_dlkm_image() {
    local erofs_img="$1"
    local partition_name="$2"
    local partition_size="$3"
    local salt_hex="$4"
    local output_img="$5"

    "${SUDO[@]}" rm -f "${output_img}"
    "${SUDO[@]}" cp "${erofs_img}" "${output_img}"
    "${SUDO[@]}" chown "$(id -u):$(id -g)" "${output_img}"

    PATH="${AVBTOOL_DIR}:${PATH}" "${AVBTOOL}" add_hashtree_footer \
        --image "${output_img}" \
        --partition_size "${partition_size}" \
        --partition_name "${partition_name}" \
        --hash_algorithm sha256 \
        --salt "${salt_hex}" \
        --block_size 4096 \
        --fec_num_roots 2 \
        --algorithm SHA256_RSA4096 \
        --key "${AVB_KEY}" \
        --rollback_index 0 \
        --flags 0 \
        --rollback_index_location 0

    PATH="${AVBTOOL_DIR}:${PATH}" "${AVBTOOL}" verify_image \
        --image "${output_img}" --key "${AVB_KEY}"
}

# ---------------------------------------------------------------------------
# vendor_boot: stock layout + new ramdisk modules/metadata, amg handles AVB
# ---------------------------------------------------------------------------
echo "[+] Repacking vendor_boot.img"
VENDOR_BOOT_WORK="${WORK_DIR}/vendor_boot"
rm -rf "${VENDOR_BOOT_WORK}"
mkdir -p "${VENDOR_BOOT_WORK}"
"${AMG_BIN}" unpack "${STOCK_VENDOR_BOOT}" -o "${VENDOR_BOOT_WORK}/out"
VENDOR_BOOT_RD="${VENDOR_BOOT_WORK}/out/ramdisk"
if [ ! -d "${VENDOR_BOOT_RD}/lib/modules" ]; then
    echo "ERROR: vendor_boot ramdisk modules directory not found" >&2
    exit 1
fi

echo "[+] Resolving vendor_boot modules with LKM_Tools"
bash "${LKM_TOOLS_DIR}/01.module_dep.sh" \
    "${VENDOR_BOOT_RD}/lib/modules/modules.dep" \
    "${LKM_WORK}/vendor_boot"
bash "${LKM_TOOLS_DIR}/02.prepare_vendor_boot_modules.sh" \
    "${LKM_WORK}/vendor_boot/modules_list.txt" \
    "${STAGING_DIR}" \
    "${VENDOR_BOOT_RD}/lib/modules/modules.load" \
    "${DIST_DIR}/System.map" \
    "${LLVM_STRIP}" \
    "${LKM_WORK}/vendor_boot_out"

if [ -s "${LKM_WORK}/vendor_boot_out/missing_modules.txt" ]; then
    echo "[!] Warning: missing vendor_boot modules:" >&2
    sed 's/^/    - /' "${LKM_WORK}/vendor_boot_out/missing_modules.txt" >&2
fi

python3 - "${VENDOR_BOOT_RD}" "${LKM_WORK}/vendor_boot_out" <<'PY'
import os
import re
import shutil
import sys

rd, resolved = sys.argv[1:3]
moddir = os.path.join(rd, "lib", "modules")

for name in os.listdir(moddir):
    if name.endswith(".ko"):
        os.remove(os.path.join(moddir, name))

modules = sorted(f for f in os.listdir(resolved) if f.endswith(".ko"))
if not modules:
    raise SystemExit("ERROR: LKM_Tools produced no vendor_boot .ko modules")
for name in modules:
    shutil.copyfile(os.path.join(resolved, name), os.path.join(moddir, name))

src_dep = os.path.join(resolved, "modules.dep")
with open(src_dep, "r", encoding="utf-8") as f:
    lines = [line.strip() for line in f if line.strip()]
prefixed = [re.sub(r"[^\s:]+\.ko", lambda m: "/lib/modules/" + os.path.basename(m.group(0)), line) for line in lines]
with open(os.path.join(moddir, "modules.dep"), "w", encoding="utf-8") as f:
    f.write("\n".join(prefixed) + "\n")

for name in ("modules.load", "modules.alias", "modules.softdep"):
    src = os.path.join(resolved, name)
    if os.path.isfile(src):
        shutil.copyfile(src, os.path.join(moddir, name))

fstab = os.path.join(rd, "fstab.default")
if not os.path.isfile(fstab):
    raise SystemExit("ERROR: stock fstab.default missing")
with open(fstab, "r", encoding="utf-8") as f:
    lines = f.readlines()
out_lines = []
seen = set()
for line in lines:
    stripped = line.lstrip()
    if stripped and not stripped.startswith("#"):
        parts = re.split(r"(\s+)", line.rstrip("\r\n"))
        # Non-whitespace tokens sit at even indices: [src, mnt, type, mnt_flags, fs_mgr_flags, ...]
        if len(parts) >= 9 and parts[2] in ("/vendor_dlkm", "/system_dlkm"):
            seen.add(parts[2])
            opts = [
                o for o in parts[8].split(",")
                if o != "avb" and not o.startswith("avb=") and not o.startswith("avb_keys=")
            ]
            parts[8] = ",".join(opts)
            line = "".join(parts) + "\n"
    out_lines.append(line)
missing = {"/vendor_dlkm", "/system_dlkm"} - seen
if missing:
    raise SystemExit(f"ERROR: missing fstab.default entries: {', '.join(sorted(missing))}")
with open(fstab, "w", encoding="utf-8") as f:
    f.writelines(out_lines)

print(f"    vendor_boot ramdisk modules: {len(modules)}")
PY

"${AMG_BIN}" pack "${VENDOR_BOOT_WORK}/out" -o "${REPACK_DIR}/vendor_boot.img" --key "${AVB_KEY}"
"${AMG_BIN}" avb verify "${REPACK_DIR}/vendor_boot.img" --key "${AVB_KEY}"

# ---------------------------------------------------------------------------
# vendor_dlkm: flat /lib/modules EROFS image
# ---------------------------------------------------------------------------
echo "[+] Repacking vendor_dlkm.img"
VENDOR_DLKM_ROOT="${WORK_DIR}/vendor_dlkm-root"
"${SUDO[@]}" rm -rf "${VENDOR_DLKM_ROOT}"
mkdir -p "${VENDOR_DLKM_ROOT}"
"${SUDO[@]}" "${FSCK_EROFS}" --extract="${VENDOR_DLKM_ROOT}" --preserve --xattrs "${STOCK_VENDOR_DLKM}" >/dev/null

echo "[+] Resolving vendor_dlkm modules with LKM_Tools"
bash "${LKM_TOOLS_DIR}/01.module_dep.sh" \
    "${VENDOR_DLKM_ROOT}/lib/modules/modules.dep" \
    "${LKM_WORK}/vendor_dlkm"
bash "${LKM_TOOLS_DIR}/03.prepare_vendor_dlkm.sh" \
    "${LKM_WORK}/vendor_dlkm/modules_list.txt" \
    "${STAGING_DIR}" \
    "${VENDOR_DLKM_ROOT}/lib/modules/modules.load" \
    "${DIST_DIR}/System.map" \
    "${LLVM_STRIP}" \
    "${LKM_WORK}/vendor_dlkm_out" \
    "${LKM_WORK}/vendor_boot/modules_list.txt" \
    ""

if [ -s "${LKM_WORK}/vendor_dlkm_out/missing_modules.txt" ]; then
    echo "[!] Warning: missing vendor_dlkm modules:" >&2
    sed 's/^/    - /' "${LKM_WORK}/vendor_dlkm_out/missing_modules.txt" >&2
fi

"${SUDO[@]}" python3 - "${VENDOR_DLKM_ROOT}" "${DIST_DIR}" "${LKM_WORK}/vendor_dlkm_out" <<'PY'
import os
import re
import shutil
import sys

root, dist, resolved = sys.argv[1:4]
ts = 1640995200
moddir = os.path.join(root, "lib", "modules")


def get_label(path, default):
    try:
        return os.getxattr(path, "security.selinux")
    except OSError:
        return default


existing_kos = sorted(f for f in os.listdir(moddir) if f.endswith(".ko"))
default_mod_label = b"u:object_r:vendor_file:s0"
label_ko = get_label(os.path.join(moddir, existing_kos[0]), default_mod_label) if existing_kos else default_mod_label
label_meta = get_label(os.path.join(moddir, "modules.load"), default_mod_label) if os.path.exists(os.path.join(moddir, "modules.load")) else default_mod_label


def apply_meta(path, label):
    os.chown(path, 0, 0)
    os.chmod(path, 0o644)
    os.setxattr(path, "security.selinux", label)
    os.utime(path, (ts, ts))


def write_meta(name, data, label=label_meta):
    path = os.path.join(moddir, name)
    with open(path, "wb") as f:
        f.write(data)
    apply_meta(path, label)


selected = sorted(f for f in os.listdir(resolved) if f.endswith(".ko"))
if not selected:
    raise SystemExit("ERROR: LKM_Tools produced no vendor_dlkm .ko modules")

for name in existing_kos:
    os.remove(os.path.join(moddir, name))

for name in selected:
    dst = os.path.join(moddir, name)
    shutil.copyfile(os.path.join(resolved, name), dst)
    apply_meta(dst, label_ko)

with open(os.path.join(resolved, "modules.load"), "r", encoding="utf-8") as f:
    load_lines = [os.path.basename(line.strip()) for line in f if line.strip()]
write_meta("modules.load", ("\n".join(load_lines) + "\n").encode())

prefix = "/vendor/lib/modules/"
dep_lines = []
with open(os.path.join(resolved, "modules.dep"), "r", encoding="utf-8") as f:
    for raw in f:
        line = raw.strip()
        if not line:
            continue
        dep_lines.append(re.sub(r"[^\s:]+\.ko", lambda m: prefix + os.path.basename(m.group(0)), line))
write_meta("modules.dep", ("\n".join(dep_lines) + "\n").encode())

for name in ("modules.alias", "modules.softdep"):
    src = os.path.join(resolved, name)
    if os.path.isfile(src):
        with open(src, "rb") as f:
            write_meta(name, f.read())

system_blocklist = os.path.join(dist, "system_dlkm.modules.blocklist")
if not os.path.isfile(system_blocklist):
    raise SystemExit("ERROR: dist/system_dlkm.modules.blocklist missing")
with open(system_blocklist, "rb") as f:
    write_meta("system_dlkm.modules.blocklist", f.read())

# Keep all directory timestamps consistent with the stock EROFS image.
for dirpath, dirnames, filenames in os.walk(root):
    for name in dirnames + filenames:
        p = os.path.join(dirpath, name)
        os.chown(p, 0, 0, follow_symlinks=False)
        os.utime(p, (ts, ts), follow_symlinks=False)
os.utime(root, (ts, ts))
print(f"    vendor_dlkm modules: {len(selected)}")
PY

VENDOR_DLKM_EROFS="${WORK_DIR}/vendor_dlkm.erofs.img"
"${SUDO[@]}" rm -f "${VENDOR_DLKM_EROFS}"
"${SUDO[@]}" "${MKFS_EROFS}" \
    -zlz4hc,level=9 \
    -T "${STOCK_TIMESTAMP}" \
    -U 4eb01bdd-3b24-3e33-703c-747630359baa \
    --all-root \
    "${VENDOR_DLKM_EROFS}" "${VENDOR_DLKM_ROOT}"
sign_dlkm_image "${VENDOR_DLKM_EROFS}" "vendor_dlkm" "299614208" \
    "4016f74e848b0d772f89051fc7350bffd2027ffca6f7202edfa582ebb7b8f778" \
    "${REPACK_DIR}/vendor_dlkm.img"

# ---------------------------------------------------------------------------
# system_dlkm: versioned /lib/modules/<kver> EROFS image
# ---------------------------------------------------------------------------
echo "[+] Repacking system_dlkm.img"
SYSTEM_DLKM_ROOT="${WORK_DIR}/system_dlkm-root"
"${SUDO[@]}" rm -rf "${SYSTEM_DLKM_ROOT}"
mkdir -p "${SYSTEM_DLKM_ROOT}"
"${SUDO[@]}" "${FSCK_EROFS}" --extract="${SYSTEM_DLKM_ROOT}" --preserve --xattrs "${STOCK_SYSTEM_DLKM}" >/dev/null

"${SUDO[@]}" python3 - "${SYSTEM_DLKM_ROOT}" "${SYSTEM_STAGE}" <<'PY'
import os
import shutil
import sys

root, stage = sys.argv[1:3]
ts = 1640995200
moddir = os.path.join(root, "lib", "modules")


def get_label(path, default):
    try:
        return os.getxattr(path, "security.selinux")
    except OSError:
        return default


label = get_label(moddir, b"u:object_r:system_dlkm_file:s0")


def apply_meta(path, isdir, label_value):
    os.chown(path, 0, 0)
    os.chmod(path, 0o755 if isdir else 0o644)
    os.setxattr(path, "security.selinux", label_value)
    os.utime(path, (ts, ts))


for name in list(os.listdir(moddir)):
    p = os.path.join(moddir, name)
    if os.path.isdir(p):
        shutil.rmtree(p)

version = os.path.basename(stage.rstrip("/"))
newdir = os.path.join(moddir, version)
os.makedirs(newdir, mode=0o755, exist_ok=True)
apply_meta(newdir, True, label)

file_count = 0
skipped_kheaders = False
for dirpath, dirnames, filenames in os.walk(stage):
    rel = os.path.relpath(dirpath, stage)
    target_dir = newdir if rel == "." else os.path.join(newdir, rel)
    kept = [n for n in sorted(filenames) if n != "kheaders.ko"]
    if len(kept) != len(filenames):
        skipped_kheaders = True
    if not kept and rel != "." and not dirnames:
        continue
    if rel != ".":
        os.makedirs(target_dir, exist_ok=True)
        apply_meta(target_dir, True, label)
    for name in kept:
        src = os.path.join(dirpath, name)
        dst = os.path.join(target_dir, name)
        shutil.copyfile(src, dst)
        if name in ("modules.load", "modules.order"):
            with open(dst, "r", encoding="utf-8", errors="ignore") as f:
                lines = [ln for ln in f if "kheaders.ko" not in ln]
            with open(dst, "w", encoding="utf-8") as f:
                f.writelines(lines)
        apply_meta(dst, False, label)
        file_count += 1

if skipped_kheaders:
    import subprocess
    subprocess.run(["depmod", "-b", root, version], check=True)
    for dirpath, dirnames, filenames in os.walk(newdir):
        for name in filenames:
            apply_meta(os.path.join(dirpath, name), False, label)
    print("    excluded kheaders.ko from system_dlkm to fit 348160-byte partition")

for dirpath, dirnames, filenames in os.walk(root):
    for name in dirnames + filenames:
        p = os.path.join(dirpath, name)
        os.chown(p, 0, 0, follow_symlinks=False)
        os.utime(p, (ts, ts), follow_symlinks=False)
os.utime(root, (ts, ts))
print(f"    system_dlkm files: {file_count} (version {version})")
PY

SYSTEM_DLKM_EROFS="${WORK_DIR}/system_dlkm.erofs.img"
"${SUDO[@]}" rm -f "${SYSTEM_DLKM_EROFS}"
"${SUDO[@]}" "${MKFS_EROFS}" \
    -zlz4hc,level=9 \
    -T "${STOCK_TIMESTAMP}" \
    -U 489e75f8-0548-3892-9e9f-77c51f0b0425 \
    --all-root \
    "${SYSTEM_DLKM_EROFS}" "${SYSTEM_DLKM_ROOT}"
sign_dlkm_image "${SYSTEM_DLKM_EROFS}" "system_dlkm" "348160" \
    "1dfb8cc43f0a60b970992ae6284814c35bfc4168985b8f16f82c707360352c39" \
    "${REPACK_DIR}/system_dlkm.img"

echo "[+] Repacked images:"
ls -lh \
    "${REPACK_DIR}/vendor_boot.img" \
    "${REPACK_DIR}/vendor_dlkm.img" \
    "${REPACK_DIR}/system_dlkm.img"
