#!/bin/bash
# Repack Armbian kernel packages (built from source) into the Q8B Proxmox kernel deb.
# Usage: repack-kernel-deb.sh <linux-image-*.deb> <linux-dtb-*.deb> [outdir]
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
IMG_DEB="${1:?usage: repack-kernel-deb.sh <linux-image.deb> <linux-dtb.deb> [outdir]}"
DTB_DEB="${2:-}"
OUT="${3:-$REPO/out}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

dpkg-deb -x "$IMG_DEB" "$TMP/img"
KVER="$(ls "$TMP/img/boot" 2>/dev/null | sed -n 's/^vmlinuz-//p' | head -1)"
[ -n "$KVER" ] || { echo "ERROR: no /boot/vmlinuz-* in $IMG_DEB" >&2; exit 1; }
KMAJ="$(printf '%s' "$KVER" | cut -d- -f1)"
KV="${KMAJ}-1q8b1"
KP="proxmox-kernel-${KVER}-q8b-pve"

B="$TMP/pkg"
mkdir -p "$B/DEBIAN" "$B/boot" "$B/usr/lib/modules" "$B/usr/lib/linux-image-$KVER/qcom"
cp -a "$TMP/img/boot/vmlinuz-$KVER" "$TMP/img/boot/System.map-$KVER" "$TMP/img/boot/config-$KVER" "$B/boot/"
cp -a "$TMP/img/lib/modules/$KVER" "$B/usr/lib/modules/"
# DTB: prefer the dtb package, fall back to the repo's EL1 DTB
DTB_SRC=""
if [ -n "$DTB_DEB" ] && [ -f "$DTB_DEB" ]; then
  dpkg-deb -x "$DTB_DEB" "$TMP/dtb"
  DTB_SRC="$TMP/dtb/boot/dtb-$KVER/qcom/sc8280xp-radxa-dragon-q8b.dtb"
fi
if [ ! -f "$DTB_SRC" ]; then
  DTB_SRC="$REPO/dtb/sc8280xp-radxa-dragon-q8b.dtb"
fi
cp -a "$DTB_SRC" "$B/usr/lib/linux-image-$KVER/qcom/sc8280xp-radxa-dragon-q8b.dtb"

cat > "$B/DEBIAN/control" <<CTL
Package: $KP
Version: $KV
Architecture: arm64
Maintainer: Q8B BSP <root@q8b-pve.local>
Section: kernel
Priority: optional
Depends: initramfs-tools | linux-initramfs-tool, kmod, busybox
Provides: linux-image-arm64, linux-image-generic, pve-kernel-$KMAJ, proxmox-kernel-$KMAJ, wireguard-modules (= 1.0.0)
Description: Proxmox VE arm64 kernel for Radxa Dragon Q8B
 Native Q8B BSP kernel built from source with the Armbian build framework
 ($KVER), Q8B DTS, TC956x 2.5GbE, EL2/KVM.
CTL
sed "s/^KVER=.*/KVER=$KVER/" "$REPO/scripts/q8b-kernel-postinst" > "$B/DEBIAN/postinst"
sed "s/^KVER=.*/KVER=$KVER/" "$REPO/scripts/q8b-kernel-postrm" > "$B/DEBIAN/postrm"
chmod 755 "$B/DEBIAN/postinst" "$B/DEBIAN/postrm"
mkdir -p "$OUT"
dpkg-deb --build "$B" "$OUT/${KP}_${KV}_arm64.deb" >/dev/null
echo "built: $OUT/${KP}_${KV}_arm64.deb"
