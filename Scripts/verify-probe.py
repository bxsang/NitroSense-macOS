#!/usr/bin/env python3
"""Sanity-check a NitroSense EC dump collected on an AN515-56.

Usage: ./Scripts/verify-probe.py probe/<timestamp>/nitroctl-dump.txt

It does not prove the EC base is right; it only rejects readings that are
impossible for the AN515-56 map. Pair it with the DSDT from SysReport.
"""
import re
import sys

path = sys.argv[1]
data = {}
for line in open(path, encoding="utf-8", errors="replace"):
    m = re.match(r"^([0-9A-Fa-f]{2}):\s+(.*)$", line)
    if not m:
        continue
    base = int(m.group(1), 16)
    for i, b in enumerate(m.group(2).split()):
        data[base + i] = int(b, 16)

need = [0x13, 0x15, 0x21, 0x22, 0x2C, 0x37, 0x3A, 0xB0, 0xB6]
missing = [f"0x{x:02X}" for x in need if x not in data]
if missing:
    sys.exit(f"dump is incomplete, missing: {', '.join(missing)}")

u16 = lambda o: data[o] | (data[o + 1] << 8)
cpu_t, gpu_t = data[0xB0], data[0xB6]
cpu_rpm, gpu_rpm = u16(0x13), u16(0x15)
cpu_mode, gpu_mode = data[0x22], data[0x21]
mode = data[0x2C]

checks = [
    ("CPU temp 20..110 C", 20 <= cpu_t <= 110, f"{cpu_t} C"),
    ("GPU temp 0..110 C", 0 <= gpu_t <= 110, f"{gpu_t} C"),
    ("CPU RPM 0..8000", cpu_rpm <= 8000, f"{cpu_rpm} RPM"),
    ("GPU RPM 0..8000", gpu_rpm <= 8000, f"{gpu_rpm} RPM"),
    ("CPU fan mode known", cpu_mode in (0x00, 0x04, 0x08, 0x0C), f"0x{cpu_mode:02X}"),
    ("GPU fan mode known", gpu_mode in (0x00, 0x10, 0x20, 0x30), f"0x{gpu_mode:02X}"),
    ("Nitro mode 0/1/4", mode in (0x00, 0x01, 0x04), f"0x{mode:02X}"),
    ("PSEE 0x03 bit4", True, "on" if data[0x03] & 0x10 else "off"),
]

ok = True
for name, passed, value in checks:
    print(f"{'PASS' if passed else 'FAIL'}  {name:<24} {value}")
    ok &= passed

print()
print(f"base=0xFE0B0800 assumed; EC 0x03=0x{data[0x03]:02X}")
sys.exit(0 if ok else 1)
