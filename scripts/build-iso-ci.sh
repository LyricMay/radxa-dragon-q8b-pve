#!/bin/bash
# Build the Radxa Dragon Q8B Proxmox VE 9.3 arm64 ISO.
#
# Inputs (environment):
#   PVE_ISO_URL      official PVE arm64 ISO (default: proxmox-ve_9.3-1-arm64.iso)
#   PVE_ISO_SHA256   expected SHA256 of the official ISO
#   KERNEL_DEB       path to the prebuilt Q8B kernel deb, or
#   KERNEL_DEB_URL   URL of the prebuilt Q8B kernel deb
#   OUT              output directory (default: <repo>/out)
#   WORK             build directory (default: <repo>/build)
#
# Requires: curl xorriso squashfs-tools zstd cpio dpkg-dev (dpkg-deb, dpkg-scanpackages) python3
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
KVER=7.3.6-edge-sc8280xp
KPKG="proxmox-kernel-${KVER}-q8b-pve"
KV="7.3.6-1q8b1"
BSV="1.1.0"
OUT="${OUT:-$REPO/out}"
WORK="${WORK:-$REPO/build}"
PVE_ISO_URL="${PVE_ISO_URL:-https://download.proxmox.com/iso/proxmox-ve_9.3-1-arm64.iso}"
PVE_ISO_SHA256="${PVE_ISO_SHA256:-a09facb34d2fcc9f5d169a85b55b008784792ac4d6e25901397854251ed0a8de}"
KERNEL_DEB="${KERNEL_DEB:-}"
KERNEL_DEB_URL="${KERNEL_DEB_URL:-}"
ISO_OUT="$OUT/pve-q8b-9.3-arm64.iso"

mkdir -p "$OUT" "$WORK"

echo "=== 1. official PVE arm64 ISO ==="
ISO="$WORK/pve-9.3-arm64.iso"
if [ ! -f "$ISO" ]; then
  curl -fL --retry 3 -o "$ISO" "$PVE_ISO_URL"
fi
echo "$PVE_ISO_SHA256  $ISO" | sha256sum -c -

echo "=== 2. Q8B kernel deb ==="
if [ -z "$KERNEL_DEB" ] && [ -n "$KERNEL_DEB_URL" ]; then
  KERNEL_DEB="$WORK/$(basename "$KERNEL_DEB_URL")"
  if [ ! -f "$KERNEL_DEB" ]; then
    curl -fL --retry 3 -o "$KERNEL_DEB" "$KERNEL_DEB_URL"
  fi
fi
if [ -z "$KERNEL_DEB" ] || [ ! -f "$KERNEL_DEB" ]; then
  echo "ERROR: set KERNEL_DEB or KERNEL_DEB_URL to the prebuilt Q8B kernel deb" >&2
  exit 1
fi
KR="$WORK/kernel-root"
rm -rf "$KR"; mkdir -p "$KR"
dpkg-deb -x "$KERNEL_DEB" "$KR"
test -f "$KR/boot/vmlinuz-$KVER"
KMOD="$KR/usr/lib/modules/$KVER"
[ -d "$KMOD" ] || KMOD="$KR/lib/modules/$KVER"
test -d "$KMOD"

echo "=== 3. meta debs + q8b-pve-bsp deb ==="
DEBS="$WORK/debs"
rm -rf "$DEBS"; mkdir -p "$DEBS"
cp "$KERNEL_DEB" "$DEBS/"

# --- proxmox-kernel-7.3.6 meta ---
MP=proxmox-kernel-7.3.6
rm -rf "$WORK/meta"; mkdir -p "$WORK/meta/DEBIAN"
cat > "$WORK/meta/DEBIAN/control" <<CTL
Package: $MP
Version: $KV
Architecture: all
Maintainer: Q8B BSP <root@q8b-pve.local>
Section: admin
Priority: optional
Depends: $KPKG, pve-firmware
Provides: linux-image-arm64, linux-image-generic, pve-kernel-7.3.6, wireguard-modules (= 1.0.0)
Replaces: pve-kernel-7.3.6
Description: Latest Proxmox Kernel Image (Q8B BSP series 7.3.6)
 Metapackage installing the Q8B BSP kernel from the 7.3.6 series.
CTL
dpkg-deb --build "$WORK/meta" "$DEBS/${MP}_${KV}_all.deb" >/dev/null

# --- proxmox-default-kernel override ---
DP=proxmox-default-kernel
DV=2.1.0+q8b1
rm -rf "$WORK/meta"; mkdir -p "$WORK/meta/DEBIAN"
cat > "$WORK/meta/DEBIAN/control" <<CTL
Package: $DP
Version: $DV
Architecture: all
Maintainer: Q8B BSP <root@q8b-pve.local>
Section: admin
Priority: optional
Depends: $MP
Description: Default Proxmox Kernel Image (Q8B BSP)
 Metapackage which installs the Q8B BSP kernel series for Proxmox VE.
CTL
dpkg-deb --build "$WORK/meta" "$DEBS/${DP}_${DV}_all.deb" >/dev/null

# --- q8b-pve-bsp ---
BP=q8b-pve-bsp
BSP="$WORK/bsp"
rm -rf "$BSP"
mkdir -p "$BSP/DEBIAN" "$BSP/boot/q8b" "$BSP/etc/grub.d" "$BSP/etc/default/grub.d" \
  "$BSP/lib/firmware/qcom/sc8280xp" "$BSP/lib/firmware/qcom/vpu" \
  "$BSP/usr/share/doc/$BP" "$BSP/usr/share/perl5/PVE/Q8B" \
  "$BSP/usr/share/pve-manager/js" "$BSP/usr/lib/q8b-pve" "$BSP/etc/systemd/system"
cp "$REPO/dtb/sc8280xp-radxa-dragon-q8b.dtb" "$BSP/boot/q8b/"
cp "$REPO/dtb/sc8280xp-radxa-dragon-q8b-el2.dtb" "$BSP/boot/q8b/"
cp "$REPO/scripts/09_q8b_dtb" "$BSP/etc/grub.d/09_q8b_dtb"; chmod 755 "$BSP/etc/grub.d/09_q8b_dtb"
cp "$REPO/patches/bsp/zz-q8b.cfg" "$BSP/etc/default/grub.d/zz-q8b.cfg"
cp "$REPO/patches/metrics/usr/share/perl5/PVE/Q8B/Metrics.pm" "$BSP/usr/share/perl5/PVE/Q8B/"
cp "$REPO/patches/metrics/usr/share/pve-manager/js/pve-q8b-metrics.js" "$BSP/usr/share/pve-manager/js/"
cp "$REPO/patches/metrics/apply-metrics.sh" "$BSP/usr/lib/q8b-pve/apply-metrics.sh"; chmod 755 "$BSP/usr/lib/q8b-pve/apply-metrics.sh"
cp "$REPO/scripts/q8b-metrics.service" "$BSP/etc/systemd/system/q8b-metrics.service"
cp -a "$REPO/firmware/sc8280xp/." "$BSP/lib/firmware/qcom/sc8280xp/"
cp -a "$REPO/firmware/vpu/." "$BSP/lib/firmware/qcom/vpu/"
cp -a "$REPO/firmware/a660_gmu.bin" "$REPO/firmware/a660_sqe.fw" "$BSP/lib/firmware/qcom/"
cp "$REPO/scripts/q8b-bsp-postinst" "$BSP/DEBIAN/postinst"; chmod 755 "$BSP/DEBIAN/postinst"
cat > "$BSP/usr/share/doc/$BP/README" <<'DOC'
q8b-pve-bsp - Radxa Dragon Q8B native BSP for Proxmox VE 9.3 arm64
- DTB: /boot/q8b/sc8280xp-radxa-dragon-q8b-el2.dtb (/chosen/radxa,enable-kvm = <1>)
- GRUB hook: /etc/grub.d/09_q8b_dtb (adds 'devicetree' + ttyMSM0 console)
- GRUB cmdline: /etc/default/grub.d/zz-q8b.cfg
- Firmware: /lib/firmware/qcom/sc8280xp (ADSP/CDSP/GPU/VPU, radxa/dragon-q8b)
- Hardware metrics in the PVE web UI: /usr/share/perl5/PVE/Q8B/Metrics.pm,
  /usr/share/pve-manager/js/pve-q8b-metrics.js, /usr/lib/q8b-pve/apply-metrics.sh
- Serial console: ttyMSM0 115200 8N1 on 40-pin UART0
DOC
cat > "$BSP/DEBIAN/control" <<CTL
Package: $BP
Version: $BSV
Architecture: arm64
Maintainer: Q8B BSP <root@q8b-pve.local>
Section: admin
Priority: optional
Depends: $KPKG, pve-manager (>= 9.0), python3
Description: Radxa Dragon Q8B BSP for Proxmox VE
 Device tree, GRUB hook, firmware, serial console and CPU/GPU metrics UI
 patch for running Proxmox VE 9.3 arm64 on the Radxa Dragon Q8B (SC8280XP).
CTL
dpkg-deb --build "$BSP" "$DEBS/${BP}_${BSV}_arm64.deb" >/dev/null
ls -la "$DEBS"

echo "=== 4. extract official ISO tree ==="
TREE="$WORK/iso-tree"
rm -rf "$TREE"; mkdir -p "$TREE"
xorriso -osirrox on:auto_chmod_on -indev "$ISO" -extract / "$TREE" >/dev/null 2>&1 || true
chmod -R u+w "$TREE"

echo "=== 5. patch pve-installer.squashfs ==="
ISQ="$WORK/installer-sq"
rm -rf "$ISQ"
unsquashfs -no-xattrs -f -d "$ISQ" "$TREE/pve-installer.squashfs" >/dev/null
python3 "$REPO/patches/installer/patch-installer.py" "$ISQ"
# optional: overlay a source-built proxmox-installer deb (from build-pve-from-source.sh)
PVE_SRC_DEBS="${PVE_SRC_DEBS:-$OUT/debs}"
PINST_DEB="$(ls "$PVE_SRC_DEBS"/proxmox-installer_*_arm64.deb 2>/dev/null | head -1 || true)"
if [ -n "$PINST_DEB" ]; then
  echo "overlaying source-built $(basename "$PINST_DEB") into the installer rootfs"
  dpkg-deb -x "$PINST_DEB" "$ISQ"
fi
mksquashfs "$ISQ" "$TREE/pve-installer.squashfs" -comp zstd -noappend -quiet -no-progress

echo "=== 6. rebuild initrd (7.3.6 modules + Q8B firmware + patches) ==="
IR="$WORK/initrd"
rm -rf "$IR"; mkdir -p "$IR"
zstd -dc "$TREE/boot/initrd.img" | (cd "$IR" && cpio -id --quiet)
rm -rf "$IR/lib/modules/"*
mkdir -p "$IR/lib/modules"
cp -a "$KMOD" "$IR/lib/modules/"
mkdir -p "$IR/lib/firmware/qcom/sc8280xp" "$IR/lib/firmware/qcom/vpu"
cp -a "$REPO/firmware/sc8280xp/." "$IR/lib/firmware/qcom/sc8280xp/"
cp -a "$REPO/firmware/vpu/." "$IR/lib/firmware/qcom/vpu/"
cp -a "$REPO/firmware/a660_gmu.bin" "$REPO/firmware/a660_sqe.fw" "$IR/lib/firmware/qcom/"
python3 "$REPO/patches/initrd/patch-initrd.py" "$IR"
(cd "$IR" && find . -print0 | cpio --null -o -H newc --quiet | zstd -T0 -3 > "$WORK/initrd-q8b.img")

echo "=== 7. update ISO tree ==="
cp -f "$KR/boot/vmlinuz-$KVER" "$TREE/boot/linux26"
cp -f "$WORK/initrd-q8b.img" "$TREE/boot/initrd.img"
cp -f "$REPO/scripts/grub.cfg.q8b" "$TREE/boot/grub/grub.cfg"
mkdir -p "$TREE/boot/q8b"
cp -f "$REPO/dtb/sc8280xp-radxa-dragon-q8b.dtb" "$TREE/boot/q8b/"
cp -f "$REPO/dtb/sc8280xp-radxa-dragon-q8b-el2.dtb" "$TREE/boot/q8b/"
PK="$TREE/proxmox/packages"
rm -f "$PK"/proxmox-kernel-7.0*.deb "$PK"/proxmox-kernel-7.0_*.deb "$PK"/proxmox-default-kernel_2.1.0_all.deb \
      "$PK"/proxmox-kernel-7.3.6*.deb "$PK"/q8b-pve-bsp_*.deb
cp -f "$DEBS"/*.deb "$PK/"
# optional: replace official pve-manager / proxmox-first-boot with source-built ones
for pat in pve-manager proxmox-first-boot; do
  d="$(ls "$PVE_SRC_DEBS"/${pat}_*.deb 2>/dev/null | head -1 || true)"
  if [ -n "$d" ]; then
    rm -f "$PK"/${pat}_*.deb
    cp -f "$d" "$PK/"
    echo "using source-built $(basename "$d")"
  fi
done
# The PVE installer installs every *.deb in /proxmox/packages via dpkg, so the
# Packages index is not strictly required; regenerate it when dpkg-scanpackages
# is available to keep the directory a valid flat repo.
if command -v dpkg-scanpackages >/dev/null 2>&1; then
  ( cd "$PK" && dpkg-scanpackages -m . /dev/null > Packages 2>/dev/null ) || true
fi
grep -c '^Package: ' "$PK/Packages" | sed 's/^/packages in index: /' || true
rm -f "$TREE/answer.toml" "$TREE/auto-installer-mode.toml"

echo "=== 8. build ISO ==="
rm -f "$ISO_OUT"
xorriso -as mkisofs \
  -r -J -joliet-long -l -iso-level 3 \
  -V 'PVE' --modification-date='2026112512513200' --protective-msdos-label \
  -partition_cyl_align off -partition_offset 0 -partition_hd_cyl 100 -partition_sec_hd 32 \
  -G --interval:local_fs:0s-15s:zero_mbrpt,zero_gpt:"$ISO" \
  -efi-boot-part --efi-boot-image -c '/boot/boot.cat' -e '/efi.img' -no-emul-boot -boot-load-size 16384 \
  -o "$ISO_OUT" "$TREE" >/dev/null 2>&1
ls -la "$ISO_OUT"
mkdir -p "$OUT/debs"
cp -f "$DEBS"/*.deb "$OUT/debs/"
( cd "$OUT" && sha256sum "$(basename "$ISO_OUT")" | tee "$(basename "$ISO_OUT").sha256" )
echo "BUILD_DONE"
