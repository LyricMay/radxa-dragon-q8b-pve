#!/usr/bin/env python3
"""Patch the PVE initramfs /init for the Radxa Dragon Q8B.

 1. copy the initrd's kernel modules (/lib/modules) into the installer
    environment root before switch_root: the pve-installer squashfs only ships
    the official 7.0.14 modules, so without this the tc956x NIC drivers of the
    7.3.6-edge-sc8280xp kernel cannot be loaded and the installer reports
    "could not find any supported network interface cards".
 2. modprobe tc956x_pci / dwmac_tc956x before switch_root so eth0/eth1 are
    already present when the installer starts.
"""
import sys

root = sys.argv[1]
p = f"{root}/init"
s = open(p).read()

anchor = "    if ! mount --bind /mnt /mnt/.installer-mp/cdrom; then"
copy_block = """    # Q8B: copy the initrd's kernel modules into the installer root
    mkdir -p /mnt/.installer-mp/usr/lib/modules
    if ! cp -a /lib/modules/. /mnt/.installer-mp/usr/lib/modules/; then
        debugsh_err_reboot "copy kernel modules failed"
    fi

"""
if "copy the initrd's kernel modules" not in s:
    if anchor not in s:
        sys.exit("cdrom bind anchor not found in initrd /init")
    s = s.replace(anchor, copy_block + anchor, 1)

anchor2 = '    if [ -x "/mnt/.installer-mp/sbin/unconfigured.sh" ]; then'
mod_block = """    # Q8B: load the TC956x NIC drivers before handing over to the installer
    modprobe -q tc956x_pci 2>/dev/null
    modprobe -q dwmac_tc956x 2>/dev/null
    sleep 1

"""
if "load the TC956x NIC drivers" not in s:
    if anchor2 not in s:
        sys.exit("switch_root anchor not found in initrd /init")
    s = s.replace(anchor2, mod_block + anchor2, 1)

open(p, "w").write(s)
print("initrd /init patched (module copy + tc956x modprobe)")
