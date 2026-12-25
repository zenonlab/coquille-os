# Firmware variables of a PC with Windows and Linux, as files: `efibootmgr` reads and writes them for real through
# EFIVARFS_PATH (libefivar's own variable). Usage: python3 -I efivars-essai.py <new folder>
#   Boot0000 Windows (its loader), Boot0005 Linux (partition LINUX, \EFI\BOOT\BOOTX64.EFI), Boot0001 the same loader on
#   ANOTHER partition (a key): never ours. Order 0000,0001: Linux known by the firmware, absent from its order.
import os
import struct
import sys
import uuid

GUID = "8be4df61-93ca-11d2-aa0d-00e098032b8c"
WINDOWS = "11111111-2222-3333-4444-555555555555"
LINUX = "0c3a9732-7c1d-48e9-821e-f262baea1647"
OTHER = "99999999-2222-3333-4444-555555555555"


def text(s):
    return s.encode("utf-16-le") + b"\0\0"


def node(kind, sub, body):
    return struct.pack("<BBH", kind, sub, 4 + len(body)) + body


def entry(name, part, partuuid, loader):
    disk = struct.pack("<IQQ", part, 2048, 204800) + uuid.UUID(partuuid).bytes_le + b"\x02\x02"
    path = node(4, 1, disk) + node(4, 4, text(loader)) + node(0x7F, 0xFF, b"")
    return struct.pack("<IH", 1, len(path)) + text(name) + path


variables = {
    "Boot0000": entry("Windows Boot Manager", 1, WINDOWS, "\\EFI\\Microsoft\\Boot\\bootmgfw.efi"),
    "Boot0005": entry("Linux", 5, LINUX, "\\EFI\\BOOT\\BOOTX64.EFI"),
    "Boot0001": entry("Key", 1, OTHER, "\\EFI\\BOOT\\BOOTX64.EFI"),
    "BootOrder": struct.pack("<HH", 0, 1),
}
os.makedirs(sys.argv[1])
for name, value in variables.items():
    with open(os.path.join(sys.argv[1], f"{name}-{GUID}"), "wb") as f:
        f.write(struct.pack("<I", 7) + value)
