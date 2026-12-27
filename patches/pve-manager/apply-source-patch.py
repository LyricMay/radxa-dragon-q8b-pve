#!/usr/bin/env python3
"""Patch a pve-manager source tree with the Q8B hardware metrics UI/API changes.

Usage: apply-source-patch.py <pve-manager source root>

Adds:
  PVE/Q8B/Metrics.pm                 - collects CPU/GPU usage, freq, temp
  PVE/API2/Nodes.pm                  - "q8b" object in /nodes/{node}/status
  www/manager6/q8b-metrics.js        - node Summary panel (added to JSSRC)
"""
import os
import shutil
import sys

src = sys.argv[1]
here = os.path.dirname(os.path.abspath(__file__))
metrics = os.path.normpath(os.path.join(here, '..', 'metrics'))

# 1. Perl module (+ Makefile and SUBDIRS entry so it is installed by `make install`)
dst = os.path.join(src, 'PVE', 'Q8B', 'Metrics.pm')
os.makedirs(os.path.dirname(dst), exist_ok=True)
shutil.copy(os.path.join(metrics, 'usr/share/perl5/PVE/Q8B/Metrics.pm'), dst)
q8b_mk = os.path.join(src, 'PVE', 'Q8B', 'Makefile')
if not os.path.exists(q8b_mk):
    open(q8b_mk, 'w').write(
        "include ../../defines.mk\n\n"
        "all:\n\n"
        ".PHONY: install\n"
        "install:\n"
        "\tinstall -d $(PERLLIBDIR)/PVE/Q8B\n"
        "\tinstall -m 0644 Metrics.pm $(PERLLIBDIR)/PVE/Q8B/\n\n"
        ".PHONY: clean\n"
        "clean:\n"
    )
pve_mk = os.path.join(src, 'PVE', 'Makefile')
s = open(pve_mk).read()
if 'Q8B' not in s.split('\n')[2]:
    s = s.replace('SUBDIRS=API2 Status CLI Service Ceph Jobs', 'SUBDIRS=API2 Status CLI Service Ceph Jobs Q8B', 1)
    open(pve_mk, 'w').write(s)

# 2. Nodes.pm
nodes = os.path.join(src, 'PVE', 'API2', 'Nodes.pm')
s = open(nodes).read()
if 'use PVE::Q8B::Metrics;' not in s:
    lines = s.split('\n')
    idx = 0
    for i, l in enumerate(lines):
        if l.startswith('use PVE::'):
            idx = i
    lines.insert(idx + 1, 'use PVE::Q8B::Metrics;')
    s = '\n'.join(lines)
if '$res->{q8b}' not in s:
    old = """        $res->{rootfs} = {
            total => $dinfo->{blocks},
            avail => $dinfo->{bavail},
            used => $dinfo->{used},
            free => $dinfo->{blocks} - $dinfo->{used},
        };

        return $res;"""
    new = old.replace(
        '        return $res;',
        '        $res->{q8b} = eval { PVE::Q8B::Metrics::get_metrics() } // {};\n\n        return $res;',
    )
    if old not in s:
        sys.exit('status return anchor not found in PVE/API2/Nodes.pm')
    s = s.replace(old, new, 1)
open(nodes, 'w').write(s)

# 3. Web UI panel
js_src = os.path.join(metrics, 'usr/share/pve-manager/js/pve-q8b-metrics.js')
js_dst = os.path.join(src, 'www', 'manager6', 'q8b-metrics.js')
shutil.copy(js_src, js_dst)
mk = os.path.join(src, 'www', 'manager6', 'Makefile')
s = open(mk).read()
if 'q8b-metrics.js' not in s:
    anchor = '# end of JSSRC list'
    if anchor not in s:
        sys.exit('JSSRC anchor not found in www/manager6/Makefile')
    s = s.replace(anchor, '\tq8b-metrics.js\t\t\t\t\\\n' + anchor, 1)
    open(mk, 'w').write(s)

print('pve-manager source patched (Q8B metrics API + UI)')
