#!/bin/bash
set -euo pipefail
W=/root/q8b-pve/work
OUT=/root/q8b-pve/out
mkdir -p "$OUT"
KVER=7.3.6-edge-sc8280xp

if [ ! -f "$W/initrd-q8b.img" ]; then
  echo "=== rebuild initrd for $KVER ==="
  rm -rf "$W/initrd-new"
  cp -a "$W/initrd" "$W/initrd-new"
  rm -rf "$W/initrd-new/lib/modules/"*
  cp -a /lib/modules/$KVER "$W/initrd-new/lib/modules/"
  depmod -a -b "$W/initrd-new" "$KVER"
  mkdir -p "$W/initrd-new/lib/firmware/qcom/sc8280xp" "$W/initrd-new/lib/firmware/qcom/vpu"
  for f in qccdsp8280.mbn qcdxkmsuc8280.mbn qcslpi8280.mbn qcvss8280.mbn SC8280XP-Radxa-Dragon-Q8B-tplg.bin; do
    [ -f /lib/firmware/qcom/sc8280xp/$f ] && cp -a /lib/firmware/qcom/sc8280xp/$f "$W/initrd-new/lib/firmware/qcom/sc8280xp/"
  done
  [ -d /lib/firmware/qcom/sc8280xp/radxa ] && cp -a /lib/firmware/qcom/sc8280xp/radxa "$W/initrd-new/lib/firmware/qcom/sc8280xp/"
  [ -f /lib/firmware/qcom/vpu/vpu20_p4_gen2_s6.mbn ] && cp -a /lib/firmware/qcom/vpu/vpu20_p4_gen2_s6.mbn "$W/initrd-new/lib/firmware/qcom/vpu/"
  for f in a660_gmu.bin a660_sqe.fw; do [ -f /lib/firmware/qcom/$f ] && cp -a /lib/firmware/qcom/$f "$W/initrd-new/lib/firmware/qcom/"; done
  (cd "$W/initrd-new" && find . -print0 | cpio --null -o -H newc 2>/dev/null | zstd -T0 -3 > "$W/initrd-q8b.img")
fi
ls -la "$W/initrd-q8b.img"

echo "=== remaster ISO ==="
rm -f "$OUT/pve-q8b-9.3-arm64.iso"
args=(
  -indev /root/q8b-pve/iso/pve-9.3-arm64.iso
  -outdev "$OUT/pve-q8b-9.3-arm64.iso"
  -boot_image any keep
  -volume_date uuid 2026112512513200
  -overwrite on
  -map /boot/vmlinuz-$KVER /boot/linux26
  -map "$W/initrd-q8b.img" /boot/initrd.img
  -map /root/q8b-pve/build/grub.cfg.q8b /boot/grub/grub.cfg
  -map /root/q8b-pve/build/q8b-el2.dtb /boot/q8b/sc8280xp-radxa-dragon-q8b-el2.dtb
  -map /root/q8b-pve/build/q8b-dtb-orig.dtb /boot/q8b/sc8280xp-radxa-dragon-q8b.dtb
  -rm /proxmox/packages/proxmox-kernel-7.0.14-30-pve-signed_7.0.14-30_arm64.deb /proxmox/packages/proxmox-kernel-7.0_7.0.14-30_arm64.deb /proxmox/packages/proxmox-default-kernel_2.1.0_all.deb
)
for d in /root/q8b-pve/debs-out/*.deb; do
  args+=( -map "$d" "/proxmox/packages/$(basename "$d")" )
done
args+=( -commit )
xorriso "${args[@]}"
ls -la "$OUT"
echo "=== verify ==="
xorriso -indev "$OUT/pve-q8b-9.3-arm64.iso" -pvd_info 2>/dev/null | grep -E 'Creation Time|Modif'
xorriso -indev "$OUT/pve-q8b-9.3-arm64.iso" -report_el_torito plain 2>/dev/null | head -8
