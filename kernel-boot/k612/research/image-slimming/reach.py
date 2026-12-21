#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
"""reach.py ROOT TIER OUT USED - list what a slimmer root does not need, as trim-nand.list "rm" lines.

ROOT is an unpacked NAND root, TIER is practical or floor, USED is used-on-car.txt (files two car
runs read). Kept: those files, the programs the scripts and LIVI start, the tier's patterns, and
every library those need (NEEDED). OUT gets the rest; OUT.why says why each kept file is kept.
Research tool (image-slimming-measured-20261221.md); the image build does not use it.
"""
import collections, fnmatch, importlib.util, os, sys
ROOT, TIER, OUT, TOUCHED = sys.argv[1:5]
if TIER not in ('practical', 'floor'): sys.exit('TIER is practical or floor')
# the ELF and path helpers of the image build's own trim tool (it reads sys.argv when loaded)
trim = os.environ.get('TRIM_NAND', os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../rootfs-nand/trim-nand.py'))
sys.argv = [trim, ROOT, '/dev/null', '/tmp']
spec = importlib.util.spec_from_file_location('trim_nand', trim)
T = importlib.util.module_from_spec(spec); spec.loader.exec_module(T)
L = 'usr/lib/arm-linux-gnueabihf'
G = L + '/gstreamer-1.0/libgst'
# --- programs every tier needs: scripts in the root, LIVI's Command::new, call canceller, SSH/admin minimum
PROG = '''dash sh env setsid nohup nice renice sleep mkdir chmod chown ln rm mv cp cat grep sed tail head tr awk mawk cut
 timeout flock kill ps pgrep pkill id echo true false test [ ls date stat wc sort uniq touch basename dirname readlink df du
 dbus-daemon dbus-send dbus-uuidgen avahi-daemon avahi-browse avahi-publish avahi-publish-service bluetoothctl
 pipewire pipewire-pulse wireplumber pactl ip sysctl rfkill sync mount umount uname dmesg hostname chroot sha256sum
 ldconfig iconvconfig ldd ld.so amixer aplay arecord i2cget login su nologin
 xargs find printf expr seq tee vi less mkfifo mknod free top uptime dd od cmp tar gzip gunzip zcat pidof lsmod pacat test'''.split()
COMFY = '''bash strace btmon btmgmt gst-inspect-1.0 gst-launch-1.0 gst-device-monitor-1.0 v4l2-ctl media-ctl i2cdetect i2cset i2cdump i2ctransfer
 pw-cli pw-dump pw-top wpctl alsactl speaker-test tc ss bridge kmod insmod rmmod modprobe modinfo depmod dpkg-query pw-link fuser lsblk blkid
 diff watch vmstat pmap taskset chrt ionice nsenter unshare losetup dbus-monitor avahi-resolve gst-play-1.0 hcitool hciconfig passwd chpasswd'''.split()
KEEP = '''opt/** etc/openp2000/** usr/local/** root/** usr/lib/openp2000/** usr/lib/p2000-kmod/** usr/lib/firmware/**
 usr/share/p2000-stock/** usr/share/doc/*/copyright usr/share/common-licenses/** usr/share/doc/*openp2000* usr/share/doc/openp2000/**
 usr/libexec/bluetooth/bluetoothd usr/lib/os-release usr/share/alsa/** usr/share/pipewire/*.conf usr/share/wireplumber/**
 usr/share/dbus-1/** usr/share/zoneinfo/** usr/share/terminfo/** usr/lib/ssl/** var/** packages*.txt p2000-*
 etc/** usr/lib/ld-linux-armhf.so.3 usr/lib/sysctl.d/** usr/lib/modprobe.d/** usr/lib/modules/** usr/lib/gio/**'''.split()
DROPETC = '''etc/apt etc/X11 etc/timidity etc/gtk-3.0 etc/fonts etc/openal etc/openni2 etc/vulkan etc/glvnd etc/perl etc/cron.daily etc/logrotate.d
 etc/rc?.d etc/init.d etc/udev etc/systemd/** etc/dconf etc/ssl/certs etc/ca-certificates* etc/kernel etc/sensors* etc/debconf.conf etc/credstore*
 var/lib/apt var/lib/systemd var/cache/apt'''.split()
PLUG = [f'{L}/pipewire-0.3/libpipewire-module-{m}.so' for m in ('echo-cancel','filter-chain','loopback','protocol-native','protocol-pulse','client-node','client-device','adapter','rt','access','metadata','link-factory','session-manager','spa-device-factory','spa-node-factory','spa-device','spa-node','fallback-sink')] + [
 f'{L}/spa-0.2/aec/libspa-aec-p2000.so', f'{L}/spa-0.2/aec/libspa-aec-null.so', f'{L}/spa-0.2/libspa.so', f'{L}/spa-0.2/support/*', f'{L}/spa-0.2/control/*',
 f'{L}/spa-0.2/filter-graph/libspa-filter-graph.so', f'{L}/spa-0.2/filter-graph/*builtin.so', f'{L}/wireplumber-0.5/*',
 f'{L}/gconv/**', f'{L}/gio/modules/giomodule.cache', f'{L}/libnss_*', f'{L}/libthread_db*', f'{L}/security/pam_unix.so', f'{L}/security/pam_deny.so', f'{L}/security/pam_permit.so', f'{L}/security/pam_nologin.so',f'{L}/security/pam_env.so',f'{L}/security/pam_limits.so',f'{L}/security/pam_rootok.so',f'{L}/security/pam_warn.so']
GSTMIN = 'faad alsa opus opusparse audiorate level'.split()
GSTCOMFY = 'autodetect audiomixmatrix playback isomp4 id3demux typefindfunctions pbtypes videoconvertscale videofilter videorate jpeg video4linux2 audiomixer audiotestsrc videotestsrc fbdevsink opusparse'.split()
if TIER == 'practical':
    PROG += COMFY
    PLUG += [f'{G}{p}.so' for p in GSTMIN + GSTCOMFY] + [f'{L}/spa-0.2/audiotestsrc/*']
    PROG += ['bluetoothd']
    KEEP += ['usr/share/libdrm/**','usr/share/glib-2.0/schemas/**','usr/lib/locale/**','usr/share/alsa-card-profile/**']
else:
    PROG += ['bluetoothd']; PLUG = [p for p in PLUG if 'filter-graph' not in p and 'filter-chain' not in p]
    PLUG += [f'{G}{p}.so' for p in GSTMIN]
    KEEP = [k for k in KEEP if k not in ('usr/share/zoneinfo/**','usr/share/terminfo/**')] + ['usr/share/zoneinfo/Etc/UTC','usr/share/zoneinfo/Australia/*','usr/share/zoneinfo/Europe/*','usr/share/terminfo/x/xterm*','usr/share/terminfo/l/linux','usr/share/terminfo/v/vt100']

files = [r for r in T.walk_files()]
fset = set(files)
def m(rel, pats):
    for p in pats:
        if p.endswith('/**'):
            if rel.startswith(p[:-2]): return True
        elif fnmatch.fnmatchcase(rel, p) or rel.startswith(p + '/'): return True
    return False
isdrop = lambda r: m(r, DROPETC)
keep = set(); why = {}
def add(rel, w):
    """keep REL, the symlinks on the way and its target"""
    todo = [rel]
    while todo:
        r = todo.pop()
        d, b = os.path.split(r)
        rd = T.resolve(d) if d else ''
        if rd is None: return
        r = (rd + '/' + b).lstrip('/')
        if r in keep or not os.path.lexists(T.full(r)): return
        keep.add(r); why[r] = w
        if os.path.islink(T.full(r)):
            t = os.readlink(T.full(r))
            todo.append(os.path.normpath(t.lstrip('/') if t.startswith('/') else os.path.join(os.path.dirname(r), t)))
# the kernel id in the census is another build's
for line in open(TOUCHED):
    p = line.strip().lstrip('/')
    if 'libcrypto' in p or p.endswith('/busctl') or 'libsystemd-shared' in p or p.endswith('dconf-service'): continue  # 0.6.0 core links no libcrypto; busctl: shim
    add(p, 'read on the car')
missing = []
for p in PROG:
    hit = False
    for d in ('usr/bin','usr/sbin','usr/local/bin','usr/local/sbin'):
        if os.path.lexists(f'{ROOT}/{d}/{p}'): add(f'{d}/{p}', 'program'); hit = True
    if not hit: missing.append(p)
for r in files:
    if (m(r, KEEP) and not isdrop(r)) or m(r, PLUG): add(r, 'pattern')
# NEEDED closure
dirs = T.ld_dirs(); done = set()
while True:
    new = [r for r in keep if r not in done]
    if not new: break
    for r in new:
        done.add(r)
        if not T.is_elf(r): continue
        d = T.elf_dyn(r)
        if not d: continue
        o = os.path.dirname(r)
        sp = [p.replace('$ORIGIN','/'+o).replace('${ORIGIN}','/'+o).lstrip('/') for p in d[1]] + dirs
        for n in d[0]:
            for s in sp:
                c = os.path.normpath(s + '/' + n)
                if T.resolve(c): add(c, 'NEEDED by ' + r); break
drop = sorted(fset - keep)
open(OUT+'.why','w').write(''.join('%s\t%s\n'%(k,why[k]) for k in sorted(keep)))
# collapse: a directory whose every file is dropped becomes one line
keepdirs = set()
for k in keep:
    d = os.path.dirname(k)
    while d: keepdirs.add(d); d = os.path.dirname(d)
lines, seen = [], set()
MOUNT = {'boot','dev','home','media','mnt','proc','run','srv','sys','tmp','var','root','etc','usr','opt'}
def topgone(r):
    best = r; d = os.path.dirname(r)
    while d and d not in keepdirs and d.split('/')[0] == d and d in MOUNT: return best
    if '/spa-0.2/' in r: return r
    while d and d not in keepdirs and d not in MOUNT:
        best = d; d = os.path.dirname(d)
    return best
for r in drop:
    if r.split('/')[0] in ('dev','proc','sys','run','tmp','home','mnt','media','boot','srv'): continue
    t = topgone(r)
    if t not in seen: seen.add(t); lines.append(t)
with open(OUT, 'w') as f:
    f.write(f'group {TIER}: generated by reach.py\n')
    for t in lines: f.write('rm ' + t.replace('[', '[[]') + '\n')
sz = lambda s: sum(os.lstat(T.full(r)).st_size for r in s)
print(f'{TIER}: keep {len(keep)} files {sz(keep)/1e6:.1f} MB raw; drop {len(drop)} files {sz(drop)/1e6:.1f} MB raw, {len(lines)} rm lines; not in image: {" ".join(missing)}')
