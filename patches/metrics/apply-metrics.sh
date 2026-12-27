#!/bin/bash
# Apply the Q8B hardware metrics patch to a PVE host (idempotent).
#   - /usr/share/perl5/PVE/API2/Nodes.pm : add "q8b" object to /nodes/{node}/status
#   - /usr/share/pve-manager/index.html.tpl : load pve-q8b-metrics.js
# Expects /usr/share/perl5/PVE/Q8B/Metrics.pm and
# /usr/share/pve-manager/js/pve-q8b-metrics.js to be installed already.
set -e

# If pve-manager was built from source with the Q8B patch, the widget is already
# bundled into pvemanagerlib.js and Nodes.pm is already patched -> nothing to do.
if grep -q 'q8bMetrics' /usr/share/pve-manager/js/pvemanagerlib.js 2>/dev/null; then
    echo "pve-manager already includes the Q8B metrics patch (source build); skipping"
    exit 0
fi

python3 - <<'PY'
import os, re, sys

changed_api = False
nodes = '/usr/share/perl5/PVE/API2/Nodes.pm'
if os.path.exists(nodes):
    s = open(nodes).read()
    if 'use PVE::Q8B::Metrics;' not in s:
        lines = s.split('\n')
        idx = 0
        for i, l in enumerate(lines):
            if l.startswith('use PVE::'):
                idx = i
        lines.insert(idx + 1, 'use PVE::Q8B::Metrics;')
        s = '\n'.join(lines)
        changed_api = True
    if '$res->{cpuinfo}->{model}' not in s:
        old = """        $res->{cpuinfo} = PVE::ProcFSTools::read_cpuinfo();\n"""
        new = old + """
        # Q8B: replace the generic "ARM part 0xd4b" with the official SoC name
        if (($res->{cpuinfo}->{model} // '') =~ m/^ARM part 0xd4b/) {
            $res->{cpuinfo}->{model} = 'Qualcomm Snapdragon 8cx Gen 3 (SC8280XP)';
        }
"""
        if old in s:
            s = s.replace(old, new, 1)
            changed_api = True
        else:
            print("WARN: cpuinfo anchor not found in Nodes.pm", file=sys.stderr)
    if '$res->{q8b}' not in s:
        old = """        $res->{rootfs} = {
            total => $dinfo->{blocks},
            avail => $dinfo->{bavail},
            used => $dinfo->{used},
            free => $dinfo->{blocks} - $dinfo->{used},
        };

        return $res;"""
        new = """        $res->{rootfs} = {
            total => $dinfo->{blocks},
            avail => $dinfo->{bavail},
            used => $dinfo->{used},
            free => $dinfo->{blocks} - $dinfo->{used},
        };

        $res->{q8b} = eval { PVE::Q8B::Metrics::get_metrics() } // {};

        return $res;"""
        if old in s:
            s = s.replace(old, new, 1)
            changed_api = True
        else:
            print("WARN: status return anchor not found in Nodes.pm", file=sys.stderr)
    if changed_api:
        open(nodes, 'w').write(s)
        print("patched PVE/API2/Nodes.pm")

tpl = '/usr/share/pve-manager/index.html.tpl'
if os.path.exists(tpl):
    s = open(tpl).read()
    changed = False
    if 'pve-q8b-metrics.js' not in s:
        old = '<script type="text/javascript" src="/pve2/js/pvemanagerlib.js?ver=[% version %]-[% manager_mtime %]"></script>'
        if old in s:
            s = s.replace(old, old + '\n    <script type="text/javascript" src="/pve2/js/pve-q8b-metrics.js?v=1.2.1"></script>', 1)
            changed = True
        else:
            print("WARN: pvemanagerlib.js script tag not found in index.html.tpl", file=sys.stderr)
    # cache-bust: pin a version query so browsers do not keep an old widget build
    s2 = re.sub(r'pve-q8b-metrics\.js(?:\?[^"]*)?', 'pve-q8b-metrics.js?v=1.2.1', s)
    if s2 != s:
        s = s2
        changed = True
    if changed:
        open(tpl, 'w').write(s)
        print("patched pve-manager/index.html.tpl")
PY

# restart the services that load the patched files (only when running)
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
    systemctl try-restart pvedaemon pveproxy 2>/dev/null || true
fi
