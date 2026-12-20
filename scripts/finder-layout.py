#!/usr/bin/env python3
"""Write the Finder view for a mounted installer image, using stdlib + macOS."""
from ctypes import CDLL, POINTER, byref, c_char_p, c_int, c_long, c_short, c_ubyte, c_void_p, string_at
from io import BytesIO
from pathlib import Path
import os
import plistlib
import struct
import sys
import unicodedata

# Layout dimensions and icon centers are in Finder points, not image pixels.
WIDTH, HEIGHT = 664, 436
ICON_SIZE = 96
APP_POSITION, APPLICATIONS_POSITION = (168, 222), (496, 222)
BACKGROUND = ".background/installer.tiff"


def picture_alias(parent, picture):
    # Finder's icvp record expects a classic Alias record, not bookmark data.
    # Generate it after mounting so it identifies the image's actual filesystem.
    core = CDLL("/System/Library/Frameworks/CoreServices.framework/CoreServices")
    FSRef = c_ubyte * 80
    AliasHandle = POINTER(c_void_p)
    core.FSPathMakeRef.argtypes = [c_char_p, POINTER(FSRef), c_void_p]
    core.FSPathMakeRef.restype = c_int
    core.FSNewAlias.argtypes = [POINTER(FSRef), POINTER(FSRef), POINTER(AliasHandle)]
    core.FSNewAlias.restype = c_short
    core.GetHandleSize.argtypes = [AliasHandle]
    core.GetHandleSize.restype = c_long
    core.DisposeHandle.argtypes = [AliasHandle]
    core.DisposeHandle.restype = None

    def reference(path):
        ref = FSRef()
        status = core.FSPathMakeRef(os.fsencode(path), byref(ref), None)
        if status != 0:
            raise OSError(f"Cannot reference {path} ({status})")
        return ref

    root, image = reference(parent), reference(picture)
    alias = AliasHandle()
    status = core.FSNewAlias(byref(root), byref(image), byref(alias))
    if status != 0 or not alias:
        raise OSError(f"Cannot create Finder background alias ({status})")
    try:
        return string_at(alias[0], core.GetHandleSize(alias))
    finally:
        core.DisposeHandle(alias)


def numbers(*args):
    return struct.pack(f">{len(args)}I", *args)


def record(name, key, kind, value):
    filename = name.encode("utf-16-be")
    return numbers(len(filename) // 2) + filename + key + kind + value


def blob(name, key, value):
    return record(name, key, b"blob", numbers(len(value)) + value)


def plist(key, data):
    return blob(".", key, plistlib.dumps(data, fmt=plistlib.FMT_BINARY))


def icon(name, center):
    # Finder uses the icon center, and four legacy short fields follow it.
    return blob(name, b"Iloc", struct.pack(">IIHHHH", *center, 0xFFFF, 0xFFFF, 0xFFFF, 0))


def ds_store(records):
    """A .DS_Store containing one B-tree leaf, per DSStoreFormat.pod."""
    # https://metacpan.org/dist/Mac-Finder-DSStore/view/DSStoreFormat.pod
    master_offset, leaf_offset, allocator_offset = 0x20, 0x1000, 0x2000
    page_size, allocator_size = 0x1000, 0x800
    free_lists = [[] for _ in range(32)]
    # The first 64 bytes contain the file header and B-tree master. The
    # ranges not occupied by those or the leaf/allocator are buddy blocks.
    for start, end in [(0x40, leaf_offset), (allocator_offset + allocator_size, 1 << 31)]:
        while start < end:
            size = start & -start
            while size > end - start:
                size //= 2
            free_lists[size.bit_length() - 1].append(start)
            start += size

    addresses = [allocator_offset | 11, master_offset | 5, leaf_offset | 12]
    allocator = (
        numbers(3, 0, *addresses, *([0] * 253)) + numbers(1) + b"\x04DSDB" + numbers(1)
        + b"".join(numbers(len(offsets), *offsets) for offsets in free_lists)
    )
    leaf = numbers(0, len(records)) + b"".join(records)
    if len(leaf) > page_size or len(allocator) > allocator_size:
        raise ValueError("Finder layout does not fit its allocated page")

    data = bytearray(4 + allocator_offset + allocator_size)

    def put(offset, section):
        data[offset:offset + len(section)] = section

    put(0, numbers(1) + b"Bud1" + numbers(allocator_offset, allocator_size, allocator_offset))
    put(4 + master_offset, numbers(2, 0, len(records), 1, page_size))
    put(4 + leaf_offset, leaf)
    put(4 + allocator_offset, allocator)
    return data


def layout(root, app):
    normalized = unicodedata.normalize("NFD", app)
    app = next(path.name for path in root.iterdir() if unicodedata.normalize("NFD", path.name) == normalized)
    picture = picture_alias(root, root / BACKGROUND)
    window = {
        "WindowBounds": f"{{{{160, 100}}, {{{WIDTH}, {HEIGHT}}}}}",
        "ContainerShowSidebar": False,
        "PreviewPaneVisibility": False,
        "ShowPathbar": False,
        "ShowSidebar": False,
        "ShowStatusBar": False,
        "ShowTabView": False,
        "ShowToolbar": False,
    }
    view = {
        "arrangeBy": "none",
        "backgroundType": 2,
        "backgroundColorRed": 0.96,
        "backgroundColorGreen": 0.93,
        "backgroundColorBlue": 0.95,
        "backgroundImageAlias": picture,
        "gridOffsetX": 0.0,
        "gridOffsetY": 0.0,
        "gridSpacing": 80.0,
        "iconSize": float(ICON_SIZE),
        "labelOnBottom": True,
        "showIconPreview": True,
        "showItemInfo": False,
        "textSize": 13.0,
        "scrollPositionX": 0.0,
        "scrollPositionY": 0.0,
        "viewOptionsVersion": 1,
    }
    return ds_store([
        plist(b"bwsp", window),
        record(".", b"icvl", b"type", b"icnv"),
        plist(b"icvp", view),
        record(".", b"vSrn", b"long", numbers(1)),
        icon("Applications", APPLICATIONS_POSITION),
        icon(app, APP_POSITION),
    ])


def read_layout_records(data):
    if data[:8] != numbers(1) + b"Bud1":
        raise ValueError("Invalid Finder layout header")
    allocator, = struct.unpack_from(">I", data, 8)
    addresses = 4 + allocator + 8

    def block(index):
        address, = struct.unpack_from(">I", data, addresses + 4 * index)
        return 4 + (address & ~31)

    # The writer uses a single leaf, referenced by the B-tree master (block 1).
    leaf, height, count, nodes, page_size = struct.unpack_from(">5I", data, block(1))
    if (height, count, nodes, page_size) != (0, 6, 1, 4096):
        raise ValueError("Invalid Finder layout tree")
    offset = block(leaf)
    child, records = struct.unpack_from(">II", data, offset)
    if child or records != count:
        raise ValueError("Invalid Finder layout leaf")
    page = BytesIO(data[offset + 8:offset + page_size])

    def read_int():
        return struct.unpack(">I", page.read(4))[0]

    result = {}
    for _ in range(count):
        name_size = read_int() * 2
        name = unicodedata.normalize("NFC", page.read(name_size).decode("utf-16-be"))
        key, kind = page.read(4), page.read(4)
        if kind not in (b"blob", b"type", b"long"):
            raise ValueError("Invalid Finder layout record type")
        size = read_int() if kind == b"blob" else 4
        value = page.read(size)
        if len(value) != size:
            raise ValueError("Truncated Finder layout record")
        result[name, key] = value
    return result


def check_layout(path, app):
    records = read_layout_records(path.read_bytes())
    if records[".", b"icvl"] != b"icnv" or records[".", b"vSrn"] != numbers(1):
        raise ValueError("Finder will not open in icon view")
    window = plistlib.loads(records[".", b"bwsp"])
    if window.get("WindowBounds") != f"{{{{160, 100}}, {{{WIDTH}, {HEIGHT}}}}}":
        raise ValueError("Unexpected Finder installer window bounds")
    for filename, position in (("Applications", APPLICATIONS_POSITION), (app, APP_POSITION)):
        location = records.get((unicodedata.normalize("NFC", filename), b"Iloc"), b"")
        if location[:8] != numbers(*position):
            raise ValueError(f"Incorrect Finder icon location for {filename}")
    view = plistlib.loads(records[".", b"icvp"])
    expected = {
        "backgroundType": 2,
        "iconSize": float(ICON_SIZE),
        "scrollPositionX": 0.0,
        "scrollPositionY": 0.0,
    }
    if any(view.get(key) != value for key, value in expected.items()) or not view.get("backgroundImageAlias"):
        raise ValueError("Incomplete Finder icon view settings")


if __name__ == "__main__":
    checking = sys.argv[1:2] == ["--check"]
    if len(sys.argv) != (4 if checking else 3):
        raise SystemExit("Usage: finder-layout.py MOUNT_POINT APP_NAME | --check DS_STORE APP_NAME")
    if checking:
        try:
            check_layout(Path(sys.argv[2]), sys.argv[3])
        except (KeyError, OSError, ValueError, struct.error, plistlib.InvalidFileException) as error:
            raise SystemExit(f"Invalid Finder installer layout: {error}")
    else:
        root = Path(sys.argv[1]).resolve()
        (root / ".DS_Store").write_bytes(layout(root, sys.argv[2]))
