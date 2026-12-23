# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
"""usb-media-qmp.py WORKDIR: runs the guest of usb-media-test.sh and does what it asks on
its console: "@plug NAME PORT", "@pull NAME" (QMP device_add/device_del of a usb-storage),
"@sum NAME" (records an image's hash, compares it the next time)."""
import glob, hashlib, json, os, re, socket, subprocess, sys, threading, time

w = sys.argv[1]
names = sorted(os.path.basename(p)[:-4] for p in glob.glob(w + "/*.img"))
cmd = ["qemu-system-arm", "-M", "virt,highmem=off", "-cpu", "cortex-a15", "-m", "256", "-nographic", "-no-reboot", "-nic", "none",
       "-kernel", w + "/zImage", "-initrd", w + "/initramfs.cpio.gz", "-append", "console=ttyAMA0 loglevel=5 panic=1",
       "-qmp", "unix:/tmp/qmp,server=on,wait=off", "-device", "qemu-xhci,id=xhci", "-device", "usb-hub,bus=xhci.0,port=2,id=hub"]
for n in names:
    cmd += ["-blockdev", "driver=raw,node-name=%s,file.driver=file,file.filename=%s/%s.img" % (n, w, n)]
cmd += ["-device", "usb-storage,bus=xhci.0,port=1,drive=music,id=d_music"]
p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
threading.Timer(1500, p.kill).start()
time.sleep(1)
s = socket.socket(socket.AF_UNIX); s.connect("/tmp/qmp"); f = s.makefile("rw")

def qmp(c, **a):
    f.write(json.dumps({"execute": c, "arguments": a}) + "\n"); f.flush()
    while True:
        r = json.loads(f.readline())
        if "return" in r or "error" in r:
            if "error" in r: print("QMP", c, a, r, flush=True)
            return r
f.readline(); qmp("qmp_capabilities")
sums = {}
for line in iter(p.stdout.readline, b""):
    line = line.decode("utf-8", "replace").rstrip("\r\n"); print(line, flush=True)
    m = re.match(r"@(plug|pull|sum) (\S+) ?(\S*)$", line)
    if not m: continue
    op, n, port = m.groups()
    if op == "plug":
        # QEMU lets go of a pulled drive's image a moment after the guest has seen it go
        for _ in range(50):
            if "return" in qmp("device_add", driver="usb-storage", bus="xhci.0", port=port, drive=n, id="d_" + n): break
            time.sleep(0.1)
    elif op == "pull": qmp("device_del", id="d_" + n)
    else:
        h = hashlib.sha256(open("%s/%s.img" % (w, n), "rb").read()).hexdigest()
        if n in sums: print("RESULT %s image %s unchanged by the mounts" % ("ok" if sums[n] == h else "FAIL", n), flush=True)
        sums[n] = h
os._exit(0)
