#!/bin/bash
set -euo pipefail
KVER=7.3.6-edge-sc8280xp
B=/root/q8b-pve/build
P=/root/q8b-pve/debs-out
mkdir -p "$B" "$P"
rm -f "$P"/*.deb

# ---------- 1. kernel package ----------
KP="proxmox-kernel-${KVER}-q8b-pve"
KV="7.3.6-1q8b1"
rm -rf "$B/$KP"; mkdir -p "$B/$KP/DEBIAN" "$B/$KP/boot" "$B/$KP/usr/lib/modules" "$B/$KP/usr/lib/linux-image-$KVER/qcom"
cp -a /boot/vmlinuz-$KVER /boot/System.map-$KVER /boot/config-$KVER "$B/$KP/boot/"
cp -a /lib/modules/$KVER "$B/$KP/usr/lib/modules/"
cp -a /usr/lib/linux-image-$KVER/qcom/sc8280xp-radxa-dragon-q8b.dtb "$B/$KP/usr/lib/linux-image-$KVER/qcom/"
cat > "$B/$KP/DEBIAN/control" <<CTL
Package: $KP
Version: $KV
Architecture: arm64
Maintainer: Q8B BSP <root@q8b-pve.local>
Section: kernel
Priority: optional
Depends: initramfs-tools | linux-initramfs-tool, kmod, busybox
Provides: linux-image-arm64, linux-image-generic, pve-kernel-7.3.6, proxmox-kernel-7.3.6, wireguard-modules (= 1.0.0)
Description: Proxmox VE arm64 kernel for Radxa Dragon Q8B
 Native Q8B BSP kernel based on the Armbian/Radxa 7.3.6-edge-sc8280xp
 kernel (Q8B DTS, TC956x 2.5GbE, PCIe OF fix, EL2/KVM).
CTL
cp "$B/q8b-kernel-postinst" "$B/$KP/DEBIAN/postinst"
cp "$B/q8b-kernel-postrm" "$B/$KP/DEBIAN/postrm"
chmod 755 "$B/$KP/DEBIAN/postinst" "$B/$KP/DEBIAN/postrm"
dpkg-deb --build "$B/$KP" "$P/${KP}_${KV}_arm64.deb" >/dev/null

# ---------- 2. proxmox-kernel-7.3.6 meta ----------
MP="proxmox-kernel-7.3.6"
MV="7.3.6-1q8b1"
rm -rf "$B/$MP"; mkdir -p "$B/$MP/DEBIAN"
cat > "$B/$MP/DEBIAN/control" <<CTL
Package: $MP
Version: $MV
Architecture: all
Maintainer: Q8B BSP <root@q8b-pve.local>
Section: admin
Priority: optional
Depends: $KP, pve-firmware
Provides: linux-image-arm64, linux-image-generic, pve-kernel-7.3.6, wireguard-modules (= 1.0.0)
Replaces: pve-kernel-7.3.6
Description: Latest Proxmox Kernel Image (Q8B BSP series 7.3.6)
 Metapackage installing the Q8B BSP kernel from the 7.3.6 series.
CTL
dpkg-deb --build "$B/$MP" "$P/${MP}_${MV}_all.deb" >/dev/null

# ---------- 3. proxmox-default-kernel override ----------
DP="proxmox-default-kernel"
DV="2.1.0+q8b1"
rm -rf "$B/$DP"; mkdir -p "$B/$DP/DEBIAN"
cat > "$B/$DP/DEBIAN/control" <<CTL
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
dpkg-deb --build "$B/$DP" "$P/${DP}_${DV}_all.deb" >/dev/null

# ---------- 4. q8b-pve-bsp ----------
BP="q8b-pve-bsp"
BV="1.0.0"
rm -rf "$B/$BP"; mkdir -p "$B/$BP/DEBIAN" "$B/$BP/boot/q8b" "$B/$BP/etc/grub.d" "$B/$BP/etc/default/grub.d" \
  "$B/$BP/lib/firmware/qcom/sc8280xp" "$B/$BP/lib/firmware/qcom/vpu" "$B/$BP/usr/share/doc/$BP"
cp "$B/q8b-el2.dtb" "$B/$BP/boot/q8b/sc8280xp-radxa-dragon-q8b-el2.dtb"
cp "$B/q8b-dtb-orig.dtb" "$B/$BP/boot/q8b/sc8280xp-radxa-dragon-q8b.dtb"
cp "$B/09_q8b_dtb" "$B/$BP/etc/grub.d/09_q8b_dtb"; chmod 755 "$B/$BP/etc/grub.d/09_q8b_dtb"
cp "$B/99-q8b.cfg" "$B/$BP/etc/default/grub.d/99-q8b.cfg"
cp "$B/q8b-bsp-postinst" "$B/$BP/DEBIAN/postinst"; chmod 755 "$B/$BP/DEBIAN/postinst"
# firmware
FW=/lib/firmware
for f in qccdsp8280.mbn qcdxkmsuc8280.mbn qcslpi8280.mbn qcvss8280.mbn qupv3fw.elf SC8280XP-Radxa-Dragon-Q8B-tplg.bin; do
  [ -f "$FW/qcom/sc8280xp/$f" ] && cp -a "$FW/qcom/sc8280xp/$f" "$B/$BP/lib/firmware/qcom/sc8280xp/" || echo "WARN missing fw $f"
done
[ -d "$FW/qcom/sc8280xp/radxa" ] && cp -a "$FW/qcom/sc8280xp/radxa" "$B/$BP/lib/firmware/qcom/sc8280xp/"
for f in vpu20_p4_gen2_s6.mbn; do [ -f "$FW/qcom/vpu/$f" ] && cp -a "$FW/qcom/vpu/$f" "$B/$BP/lib/firmware/qcom/vpu/"; done
for f in a660_gmu.bin a660_sqe.fw; do [ -f "$FW/qcom/$f" ] && cp -a "$FW/qcom/$f" "$B/$BP/lib/firmware/qcom/"; done
[ -d "$FW/qcom/sc8280xp/LENOVO" ] && mkdir -p "$B/$BP/lib/firmware/qcom/sc8280xp/LENOVO" && cp -a "$FW/qcom/sc8280xp/LENOVO/21BX" "$B/$BP/lib/firmware/qcom/sc8280xp/LENOVO/" 2>/dev/null || true
cat > "$B/$BP/usr/share/doc/$BP/README" <<'DOC'
q8b-pve-bsp - Radxa Dragon Q8B native BSP for Proxmox VE 9.3 arm64
- DTB: /boot/q8b/sc8280xp-radxa-dragon-q8b-el2.dtb (/chosen/radxa,enable-kvm = <1>)
- GRUB hook: /etc/grub.d/09_q8b_dtb (adds 'devicetree' + ttyMSM0 console)
- Firmware: /lib/firmware/qcom/sc8280xp (ADSP/CDSP/GPU/VPU, radxa/dragon-q8b)
- Serial console: ttyMSM0 115200 8N1 on 40-pin UART0
DOC
cat > "$B/$BP/DEBIAN/control" <<CTL
Package: $BP
Version: $BV
Architecture: arm64
Maintainer: Q8B BSP <root@q8b-pve.local>
Section: admin
Priority: optional
Depends: $KP
Description: Radxa Dragon Q8B BSP for Proxmox VE
 Device tree, GRUB hook, firmware and serial console configuration for
 running Proxmox VE 9.3 arm64 on the Radxa Dragon Q8B (SC8280XP).
CTL
dpkg-deb --build "$B/$BP" "$P/${BP}_${BV}_arm64.deb" >/dev/null

ls -la "$P"
for d in "$P"/*.deb; do echo "--- $(basename "$d")"; dpkg-deb -I "$d" | grep -E 'Package|Version|Architecture|Depends|Provides' | head -6; done
