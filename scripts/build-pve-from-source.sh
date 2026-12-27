#!/bin/bash
# Build pve-manager (9.3.1) and proxmox-installer (9.2.14) from Proxmox git source
# with the Radxa Dragon Q8B patches, on an arm64 Debian 13 (trixie) host/container.
#
# Inputs:
#   PVE_MANAGER_REF     pve-manager commit (default: ca3bcb0f... = 9.3.1)
#   PVE_INSTALLER_REF   pve-installer branch/tag (default: master = 9.2.14)
#   OUT                 output dir (default <repo>/out) -> $OUT/debs/
#   WORK                work dir (default <repo>/build)
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
PVE_MANAGER_REF="${PVE_MANAGER_REF:-ca3bcb0f76d464d365294baa4e571388a6f21912}"
PVE_INSTALLER_REF="${PVE_INSTALLER_REF:-master}"
OUT="${OUT:-$REPO/out}"
WORK="${WORK:-$REPO/build}"
export DEBIAN_FRONTEND=noninteractive
export LANG=C.UTF-8 LC_ALL=C.UTF-8

mkdir -p "$OUT/debs" "$WORK"

echo "=== 1. Proxmox repositories ==="
if [ ! -f /etc/apt/trusted.gpg.d/proxmox-release-trixie.gpg ]; then
  curl -fsSL -o /etc/apt/trusted.gpg.d/proxmox-release-trixie.gpg https://enterprise.proxmox.com/debian/proxmox-release-trixie.gpg
fi
cat > /etc/apt/sources.list.d/q8b-pve.list <<'EOF'
deb https://download.proxmox.com/debian/pve trixie pve-no-subscription
deb https://download.proxmox.com/debian/devel trixie main
EOF
apt-get update -qq

echo "=== 2. build dependencies ==="
apt-get install -y --no-install-recommends -qq \
  build-essential dpkg-dev fakeroot lintian sq unzip git ca-certificates curl rsync python3 \
  debhelper libapt-pkg-perl libfile-readbackwards-perl libhttp-daemon-perl libpod-parser-perl \
  libtemplate-perl libtest-mockmodule-perl libproxmox-acme-perl libproxmox-rs-perl \
  libpve-access-control libpve-cluster-api-perl libpve-cluster-perl libpve-common-perl \
  libpve-guest-common-perl libpve-http-server-perl libpve-network-api-perl libpve-notify-perl \
  libpve-rs-perl libpve-storage-perl proxmox-widget-toolkit pve-cluster pve-container \
  pve-doc-generator qemu-server proxmox-biome \
  cargo geoip-bin iproute2 iso-codes libglib2.0-0t64 libgtk3-perl librsvg2-bin \
  librust-anyhow-1-dev librust-cursive-0.21+crossterm-backend-dev librust-flate2-1.1-dev \
  librust-glob-0.3-dev librust-hex-0.4-dev librust-native-tls-dev librust-pico-args-0.5-dev \
  librust-pretty-assertions-1.4-dev librust-proxmox-installer-types-0.3+legacy-dev \
  librust-proxmox-network-types-1-dev librust-proxmox-sys+crypt-dev librust-regex-1+default-dev \
  librust-rustls-0.23-dev librust-rustls-native-certs-dev librust-serde-1+default-dev \
  librust-serde-json-1+default-dev librust-serde-plain-1+default-dev librust-sha2-0.10-dev \
  librust-tempfile-3-dev librust-toml-0.8-dev librust-ureq-3-dev librust-zstd-0.13-dev \
  patchelf perl rustc shellcheck tzdata

echo "=== 3. pve-manager from source ==="
PM="$WORK/pve-manager"
if [ ! -d "$PM/.git" ]; then
  git clone --depth 50 https://github.com/proxmox/pve-manager.git "$PM"
fi
git -C "$PM" fetch --depth 50 origin "$PVE_MANAGER_REF" 2>/dev/null || true
git -C "$PM" checkout -f "$PVE_MANAGER_REF"
git -C "$PM" log --oneline -1
python3 "$REPO/patches/pve-manager/apply-source-patch.py" "$PM"
( cd "$PM" && rm -f pve-manager_*.deb && DEB_BUILD_OPTIONS=nocheck make deb >/dev/null 2>&1 )
cp -f "$PM"/pve-manager_*_all.deb "$OUT/debs/"
ls -la "$OUT/debs"/pve-manager_*.deb

echo "=== 4. proxmox-installer from source ==="
PI="$WORK/pve-installer"
if [ ! -d "$PI/Proxmox" ]; then
  rm -rf "$PI"; mkdir -p "$PI"
  curl -fsSL https://github.com/proxmox/pve-installer/archive/refs/heads/${PVE_INSTALLER_REF}.tar.gz | tar xz -C "$PI" --strip-components=1
fi
head -1 "$PI/debian/changelog"
python3 "$REPO/patches/pve-installer/apply-source-patch.py" "$PI"
( cd "$PI" && rm -f proxmox-installer_*.deb proxmox-auto-install-assistant_*.deb proxmox-first-boot_*.deb \
    && DEB_BUILD_OPTIONS=nocheck make deb >/dev/null 2>&1 )
cp -f "$PI"/proxmox-installer_*_arm64.deb "$PI"/proxmox-auto-install-assistant_*_arm64.deb "$PI"/proxmox-first-boot_*_arm64.deb "$OUT/debs/"
ls -la "$OUT/debs"/proxmox-*_arm64.deb
echo "PVE_SOURCE_BUILD_DONE"
