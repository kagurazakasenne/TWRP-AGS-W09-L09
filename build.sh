#!/usr/bin/env bash
# Compile the AGS-W09 kernel and emit kernel_blob = Image.gz + board-id-patched AGS-W09 DTB.
set -euo pipefail
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "${GITHUB_WORKSPACE:-$SELF_DIR}"
echo "workdir: $(pwd)"
ROOT=$(pwd)
K="$ROOT/kernel"
OUT="$ROOT/out"
GCC="$ROOT/gcc/bin/aarch64-linux-android-"
mkdir -p "$OUT"

export ARCH=arm64
export CROSS_COMPILE="$GCC"
export KBUILD_BUILD_USER=builder
export KBUILD_BUILD_HOST=lineageos
export KBUILD_BUILD_TIMESTAMP="$(LC_ALL=C date -u '+%a %b %-d 12:00:00 UTC %Y')"

cd "$K"

echo "===== defconfig ====="
make O="$OUT" ARCH=arm64 merge_msm8937_64_defconfig

echo "===== verify DEVTMPFS in generated .config ====="
grep -E '^CONFIG_DEVTMPFS' "$OUT/.config" || { echo "FATAL: DEVTMPFS missing"; exit 1; }
if ! grep -q '^CONFIG_DEVTMPFS=y' "$OUT/.config"; then
    echo "forcing DEVTMPFS on in .config"
    ./scripts/config --file "$OUT/.config" --enable DEVTMPFS --disable DEVTMPFS_MOUNT
    make O="$OUT" ARCH=arm64 olddefconfig
    grep -E '^CONFIG_DEVTMPFS' "$OUT/.config"
fi

echo "===== build Image.gz-dtb ====="
make O="$OUT" ARCH=arm64 CROSS_COMPILE="$GCC" \
     HOSTCFLAGS="-O2 -fcommon -Wno-error" \
     -j"$(nproc)" Image.gz-dtb

DTB_IN="$OUT/arch/arm64/boot/dts/qcom/huawei_msm8917_ags_w09_va.dtb"
ls -l "$OUT/arch/arm64/boot/Image.gz" "$DTB_IN"

echo "===== patch DTB (board-id for the engineering aboot + ramoops) ====="
python3 "$ROOT/patch_dtb.py" "$DTB_IN" "$OUT/ags_w09.dtb" --ramoops

cat "$OUT/arch/arm64/boot/Image.gz" "$OUT/ags_w09.dtb" > "$ROOT/kernel_blob"

echo "===== result ====="
ls -l "$ROOT/kernel_blob"
sha256sum "$ROOT/kernel_blob"
strings "$OUT/vmlinux" | awk '/^Linux version/ && !f {print; f=1}'
echo "===== config sanity ====="
grep -E '^CONFIG_DEVTMPFS|^CONFIG_ANDROID_BINDER_IPC=|^CONFIG_F2FS_FS=' "$OUT/.config"
