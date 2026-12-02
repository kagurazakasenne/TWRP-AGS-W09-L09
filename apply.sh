#!/usr/bin/env bash
# Apply the LineageOS-17.1 kernel patch series (gabin8/LineageOS-17.1-HUAWEI-MediaPad-T3-10)
# on top of clienthax/android_kernel_huawei_AGS-W09 @ b4cffd28 (android-7.x).
set -euo pipefail
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "${GITHUB_WORKSPACE:-$SELF_DIR}"
echo "workdir: $(pwd)"
K=kernel

echo "===== copy binder backport into drivers/staging/android ====="
echo "target check:"
ls -d "$K/drivers/staging/android" || { echo "FATAL: $K/drivers/staging/android missing"; ls "$K" | head; exit 1; }
mkdir -p "$K/drivers/staging/android/uapi"
cp binder/binder.c binder/binder.h binder/binder_alloc.c binder/binder_alloc.h \
   binder/binder_alloc_selftest.c binder/binder_trace.h binder/Kconfig binder/Makefile \
   "$K/drivers/staging/android/"
cp binder/uapi/binder.h "$K/drivers/staging/android/uapi/binder.h"

# Upstream tree carries CRLF in some files; Kconfig/make must see LF only.
for f in binder.c binder.h binder_alloc.c binder_alloc.h binder_alloc_selftest.c \
         binder_trace.h Kconfig Makefile uapi/binder.h ; do
    sed -i 's/\r$//' "$K/drivers/staging/android/$f"
done
echo "CRLF stripped from copied sources"

ORDER="oreo-camera-v2
lcdkit-cabc-restore
backend-dai-name-table
panel-node-name
prima-mdns-filter-oops
ambient-caps-3.18
dcheck-root-err-ptr
defconfig-android10
mdss-no-rotator-planar-yuv
mmput-async-3.18
defconfig-ipv6-rpfilter
conntrack-sip-segment-list-init
modem-board-info-smem-vendor2
parade-empty-buffer-log
smb1360-battery-no-thermal-zone"

for p in $ORDER; do
    echo "===== apply $p ====="
    if patch -p1 -d "$K" -N --no-backup-if-mismatch < "patches/$p.patch" > /tmp/patch.log 2>&1; then
        tail -3 /tmp/patch.log
    else
        echo "----- patch output -----"
        cat /tmp/patch.log
        echo "FATAL: $p failed to apply"
        exit 1
    fi
done

echo "===== extra: enable CONFIG_DEVTMPFS ====="
# Android 9+ (TWRP 3.7 uses a Pie-based init) mounts devtmpfs on /dev in first stage.
# The stock Huawei 3.18 defconfig leaves it disabled; Oreo userspace coped, Pie does not.
DEF="$K/arch/arm64/configs/merge_msm8937_64_defconfig"
sed -i 's/\r$//' "$DEF"
if grep -q '^CONFIG_DEVTMPFS=y' "$DEF"; then
    echo "already enabled"
elif grep -q '^# CONFIG_DEVTMPFS is not set' "$DEF"; then
    sed -i 's/^# CONFIG_DEVTMPFS is not set$/CONFIG_DEVTMPFS=y/' "$DEF"
    echo "patched existing line"
else
    printf '\nCONFIG_DEVTMPFS=y\nCONFIG_DEVTMPFS_MOUNT=n\n' >> "$DEF"
    echo "appended"
fi
grep -n 'DEVTMPFS' "$DEF"

echo "===== patch series applied ====="
