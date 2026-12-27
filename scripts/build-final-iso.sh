#!/bin/bash
set -e
W=/root/q8b-pve/work
ORIG=/root/q8b-pve/iso/pve-9.3-arm64.iso
mkdir -p /mnt/iso
mountpoint -q /mnt/iso || mount -o loop,ro $ORIG /mnt/iso
echo "=== fresh installer squashfs ==="
rm -rf $W/installer-final-sq
unsquashfs -q -f -d $W/installer-final-sq /mnt/iso/pve-installer.squashfs >/dev/null
python3 - <<'PY'
p='/root/q8b-pve/work/installer-final-sq/usr/share/perl5/Proxmox/Install.pm'
s=open(p).read()
old=r'''if ($fn =~ m!/(\d+\.\d+\.\d+-\d+(?:-\w+)?-pve)$!) {'''
new=r'''if ($fn =~ m!/(\d+\.\d+\.\d+-(?:\d+(?:-\w+)?-pve|edge-sc8280xp))$!) {'''
assert old in s, "regex not found"
s=s.replace(old,new,1)
old2="grub-install --target $grub_target --no-floppy --bootloader-id='proxmox' $dev"
new2="grub-install --target $grub_target --no-floppy --no-nvram --bootloader-id='proxmox' $dev"
assert old2 in s, "grub-install pattern not found"
s=s.replace(old2,new2,1)
open(p,'w').write(s)
print('final installer patches applied (kernel regex + --no-nvram)')
PY
mksquashfs $W/installer-final-sq $W/pve-installer-final.squashfs -comp zstd -noappend -quiet -no-progress
echo "=== final initrd ==="
rm -rf $W/initrd-final; cp -a $W/initrd-new $W/initrd-final
python3 - <<'PY'
p='/root/q8b-pve/work/initrd-final/init'
s=open(p).read()
old='''    if ! mount --bind /mnt /mnt/.installer-mp/cdrom; then'''
new='''    # Q8B: copy the initrd's kernel modules into the installer root (installer env has only the official 7.0.14 modules)
    mkdir -p /mnt/.installer-mp/usr/lib/modules
    if ! cp -a /lib/modules/. /mnt/.installer-mp/usr/lib/modules/; then
        debugsh_err_reboot "copy kernel modules failed"
    fi

    if ! mount --bind /mnt /mnt/.installer-mp/cdrom; then'''
assert old in s, "cdrom bind anchor not found"
s=s.replace(old,new,1)
old2='''    if [ -x "/mnt/.installer-mp/sbin/unconfigured.sh" ]; then'''
new2='''    # Q8B: load the TC956x NIC drivers before handing over to the installer
    modprobe -q tc956x_pci 2>/dev/null
    modprobe -q dwmac_tc956x 2>/dev/null
    sleep 1

    if [ -x "/mnt/.installer-mp/sbin/unconfigured.sh" ]; then'''
assert old2 in s, "switch_root anchor not found"
s=s.replace(old2,new2,1)
open(p,'w').write(s)
print('final initrd patches applied')
PY
sh -n $W/initrd-final/init && echo "init syntax ok"
(cd $W/initrd-final && find . -print0 | cpio --null -o -H newc 2>/dev/null | zstd -T0 -3 > $W/initrd-final.img)
echo "=== assemble iso tree ==="
T=$W/iso-tree
cp -f /boot/vmlinuz-7.3.6-edge-sc8280xp $T/boot/linux26
cp -f $W/initrd-final.img $T/boot/initrd.img
cp -f /root/q8b-pve/build/grub.cfg.q8b $T/boot/grub/grub.cfg
rm -f $T/pve-installer.squashfs; cp $W/pve-installer-final.squashfs $T/pve-installer.squashfs
rm -f $T/answer.toml $T/auto-installer-mode.toml 2>/dev/null || true
echo "=== xorriso ==="
cd $T
xorriso -as mkisofs -r -J -joliet-long -l -iso-level 3 -V 'PVE' --modification-date='2026112512513200' --protective-msdos-label -partition_cyl_align off -partition_offset 0 -partition_hd_cyl 100 -partition_sec_hd 32 -G --interval:local_fs:0s-15s:zero_mbrpt,zero_gpt:"$ORIG" -efi-boot-part --efi-boot-image -c '/boot/boot.cat' -e '/efi.img' -no-emul-boot -boot-load-size 16384 -o /root/q8b-pve/out/pve-q8b-9.3-arm64.iso . >/tmp/mkfinal.log 2>&1
ls -la /root/q8b-pve/out/pve-q8b-9.3-arm64.iso
sha256sum /root/q8b-pve/out/pve-q8b-9.3-arm64.iso
echo FINAL_DONE
