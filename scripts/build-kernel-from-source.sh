#!/bin/bash
# Build the Q8B BSP kernel from source with the Armbian build framework and
# repack it into proxmox-kernel-<ver>-q8b-pve_<ver>-1q8b1_arm64.deb.
#
# Inputs (environment):
#   ARMBIAN_BUILD_REPO  default https://github.com/armbian/build
#   ARMBIAN_BUILD_REF   default c5a7ea8e4b2f59dbba89f32afc139bb8020353ea (2026-11-22, edge = 7.3.6)
#   BOARD               default radxa-dragon-q8b
#   BRANCH              default edge
#   RELEASE             default trixie
#   OUT                 default <repo>/out        (repacked kernel deb goes to $OUT/debs/)
#   WORK                default <repo>/build
#
# Requirements: git, curl, and whatever the Armbian build framework installs
# (see its requirements check); ~15 GB free disk, >= 8 GB RAM.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
ARMBIAN_BUILD_REPO="${ARMBIAN_BUILD_REPO:-https://github.com/armbian/build}"
ARMBIAN_BUILD_REF="${ARMBIAN_BUILD_REF:-c5a7ea8e4b2f59dbba89f32afc139bb8020353ea}"
BOARD="${BOARD:-radxa-dragon-q8b}"
BRANCH="${BRANCH:-edge}"
RELEASE="${RELEASE:-trixie}"
FAMILY="${FAMILY:-sc8280xp}"
OUT="${OUT:-$REPO/out}"
WORK="${WORK:-$REPO/build}"
AB="$WORK/armbian-build"

mkdir -p "$WORK" "$OUT/debs"

if [ ! -d "$AB/.git" ]; then
  mkdir -p "$AB"
  git -C "$AB" init -q
  git -C "$AB" remote add origin "$ARMBIAN_BUILD_REPO"
fi
echo "=== fetching armbian/build @ $ARMBIAN_BUILD_REF ==="
git -C "$AB" fetch --depth 1 origin "$ARMBIAN_BUILD_REF"
git -C "$AB" checkout -f FETCH_HEAD
git -C "$AB" log --oneline -1

CFG="$AB/config/kernel/linux-${FAMILY}-${BRANCH}.config"
test -f "$CFG" || { echo "ERROR: kernel config not found: $CFG" >&2; exit 1; }
if ! grep -q '^CONFIG_VHOST_NET=' "$CFG"; then
  echo "=== applying Q8B config fragment (vhost-net, virtio, vfio_platform) ==="
  cat "$REPO/patches/kernel/q8b-pve.config.fragment" >> "$CFG"
fi

echo "=== compiling kernel (Armbian build framework) ==="
cd "$AB"
./compile.sh kernel BOARD="$BOARD" BRANCH="$BRANCH" RELEASE="$RELEASE" KERNEL_CONFIGURE=no SHARE_LOG=no

IMG="$(ls -t "$AB"/output/debs/linux-image-${BRANCH}-${FAMILY}_*.deb 2>/dev/null | head -1)"
DTB="$(ls -t "$AB"/output/debs/linux-dtb-${BRANCH}-${FAMILY}_*.deb 2>/dev/null | head -1)"
[ -n "$IMG" ] || { echo "ERROR: no linux-image deb produced" >&2; ls -la "$AB/output/debs" || true; exit 1; }
echo "=== kernel debs ==="
ls -la "$IMG" "$DTB" 2>/dev/null || true

echo "=== repacking into proxmox-kernel deb ==="
bash "$REPO/scripts/repack-kernel-deb.sh" "$IMG" "${DTB:-}" "$OUT/debs"
ls -la "$OUT/debs"
echo "KERNEL_SOURCE_BUILD_DONE"
