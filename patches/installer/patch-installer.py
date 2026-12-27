#!/usr/bin/env python3
"""Patch the unsquashed Proxmox VE 9.3 arm64 installer root for the Radxa Dragon Q8B.

Two changes in usr/share/perl5/Proxmox/Install.pm:
  1. accept the Q8B BSP kernel name (7.3.6-edge-sc8280xp) in the kernel version
     detection regex; without it the installer aborts at 99% with
     "unable to detect kernel version".
  2. pass --no-nvram to grub-install: the Q8B UEFI firmware boots
     \\EFI\\BOOT\\BOOTAA64.EFI (which the installer overwrites with the PVE GRUB),
     so no NVRAM boot entry is required and the install works even when the
     firmware's efibootmgr support is limited.
"""
import sys

root = sys.argv[1]
p = f"{root}/usr/share/perl5/Proxmox/Install.pm"
s = open(p).read()

old = r"if ($fn =~ m!/(\d+\.\d+\.\d+-\d+(?:-\w+)?-pve)$!) {"
new = r"if ($fn =~ m!/(\d+\.\d+\.\d+-(?:\d+(?:-\w+)?-pve|edge-sc8280xp))$!) {"
if old in s:
    s = s.replace(old, new, 1)
elif new not in s:
    sys.exit("kernel version regex not found in Install.pm")

old2 = "grub-install --target $grub_target --no-floppy --bootloader-id='proxmox' $dev"
new2 = "grub-install --target $grub_target --no-floppy --no-nvram --bootloader-id='proxmox' $dev"
if old2 in s:
    s = s.replace(old2, new2, 1)
elif new2 not in s:
    sys.exit("grub-install line not found in Install.pm")

open(p, "w").write(s)
print("Install.pm patched (kernel regex + --no-nvram)")
