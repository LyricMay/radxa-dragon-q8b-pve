#!/bin/bash
# Standalone installer: copy the Q8B metrics files into a running PVE host and patch it.
set -e
SRC="$(cd "$(dirname "$0")" && pwd)"
install -D -m 0644 "$SRC/usr/share/perl5/PVE/Q8B/Metrics.pm" /usr/share/perl5/PVE/Q8B/Metrics.pm
install -D -m 0644 "$SRC/usr/share/pve-manager/js/pve-q8b-metrics.js" /usr/share/pve-manager/js/pve-q8b-metrics.js
bash "$SRC/apply-metrics.sh"
