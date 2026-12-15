#!/usr/bin/python3 -I
"""Extract the inner kernel from an Ubuntu stubble-wrapped vmlinuz.

usage: extract-linux.py <vmlinuz> <out>

Ubuntu arm64 vmlinuz is a PE "stubble" wrapper whose embedded .dtbauto DTBs
override GRUB's `devicetree` command. The real kernel (an EFI zboot PE image)
is in the `.linux` section. The section is located through the PE section
table (no hard-coded offset). If there is no `.linux` section the image is not
wrapped and is copied unchanged. Exit status != 0 on any inconsistency.
"""
import struct
import sys


def die(msg):
    sys.exit(f"extract-linux: {msg}")


src, out = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
if data[:2] != b'MZ':
    die("not a PE image (no MZ)")
pe = struct.unpack_from('<I', data, 0x3c)[0]
if data[pe:pe + 4] != b'PE\0\0':
    die("bad PE signature")
nsec, = struct.unpack_from('<H', data, pe + 6)
optsz, = struct.unpack_from('<H', data, pe + 20)
tab = pe + 24 + optsz
inner = None
for i in range(nsec):
    off = tab + 40 * i
    name = data[off:off + 8].rstrip(b'\0')
    vsize, vaddr, rawsize, rawptr = struct.unpack_from('<IIII', data, off + 8)
    if name == b'.linux':
        if rawptr + rawsize > len(data):
            die(".linux section out of file bounds")
        inner = data[rawptr:rawptr + rawsize]
        break
if inner is None:
    inner = data  # plain kernel image, not stubble-wrapped
if inner[:2] != b'MZ':
    die("inner kernel is not a PE/EFI image")
open(out, 'wb').write(inner)
kind = 'zboot ' + inner[0x18:0x1c].decode('ascii', 'replace') if inner[4:8] == b'zimg' else 'plain'
print(f"extract-linux: {'.linux section' if inner is not data else 'whole image'}, {len(inner)} bytes, {kind}")
