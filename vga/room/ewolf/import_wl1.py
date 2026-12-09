"""Stage local WL1 data and generate the page table used by ewolf3d."""
import shutil
import struct
import sys
from pathlib import Path

NAMES = ('gamemaps.wl1', 'maphead.wl1', 'vgahead.wl1', 'vswap.wl1')


def require(condition, message):
    if not condition:
        raise ValueError(message)


def stage(folder, destination):
    items = list(folder.iterdir())
    files = {}
    for name in NAMES:
        matches = [p for p in items if p.is_file() and p.name.lower() == name]
        require(len(matches) == 1, f'expected exactly one {name.upper()} in {folder}')
        files[name] = matches[0]
    head = files['maphead.wl1'].read_bytes()
    maps = files['gamemaps.wl1'].read_bytes()
    require(len(head) >= 42, 'truncated MAPHEAD.WL1')
    offsets = struct.unpack_from('<10I', head, 2)
    for level, offset in enumerate(offsets, 1):
        require(0 < offset <= len(maps) - 38, f'invalid map header: E1M{level}')
        *planes, a, b, _, width, height = struct.unpack_from('<3I5H', maps, offset)
        require((width, height) == (64, 64), f'E1M{level} is not 64 by 64')
        for start, length in zip(planes, (a, b)):
            require(4 <= length <= 16384 and 0 < start <= len(maps) - length,
                    f'invalid map plane: E1M{level}')
    vga = files['vgahead.wl1'].read_bytes()
    require(len(vga) >= 6 and len(vga) % 3 == 0, 'invalid VGAHEAD.WL1')
    swap = files['vswap.wl1'].read_bytes()
    require(len(swap) >= 6, 'truncated VSWAP.WL1')
    count, sprites, sound = struct.unpack_from('<3H', swap)
    table_end = 6 + count * 6
    require(0 < sprites < sound <= count <= 1024 and table_end <= len(swap),
            'invalid VSWAP.WL1 directory')
    rows = []
    for i in range(sound):
        offset, = struct.unpack_from('<I', swap, 6 + 4 * i)
        size, = struct.unpack_from('<H', swap, 6 + 4 * count + 2 * i)
        require(not size or (table_end <= offset <= len(swap) - size and offset % 256 == 0
                             and offset >> 8 <= 65535 and size <= 4096
                             and (i >= sprites or size == 4096)),
                f'invalid VSWAP.WL1 page {i}')
        rows.append(f'    {{{offset >> 8 if size else 0}, {size}}},')
    destination.mkdir(parents=True, exist_ok=True)
    for name, original in files.items():
        shutil.copyfile(original, destination / name)
    (destination / 'pagemap.c').write_text(
        '#include "wl_def.h"\n'
        f'const myint PMSpriteStart = {sprites}, PMSoundStart = {sound};\n'
        f'pool_id PageAddr[{sprites}];\n'
        '#ifdef HOST\n'
        f'_Static_assert(SPR_NULLSPRITE == {sound - sprites}, "Unexpected WL1 sprite set");\n'
        f'const PageListStruct PMPages[{sound + 1}] = {{\n' + '\n'.join(rows) +
        '\n    {0, 0}, /* SPR_NULLSPRITE */\n};\n#endif\n',
        encoding='ascii')


def write_palette(destination):
    palette = [((i * 7 + 7) // 15) * 36 + (i * 3 + 7) // 15 for i in range(16)]
    (destination / 'wl1_platform.c').write_text(
        '#include "wl_def.h"\n'
        'const byte nexys_palette[16] = {' + ', '.join(map(str, palette)) + '};\n',
        encoding='ascii')


if __name__ == '__main__':
    try:
        if len(sys.argv) == 3 and sys.argv[1] == '--palette':
            write_palette(Path(sys.argv[2]))
        elif len(sys.argv) == 3:
            stage(Path(sys.argv[1]), Path(sys.argv[2]))
        else:
            sys.exit('Usage: import_wl1.py SOURCE DESTINATION | --palette DESTINATION')
    except (OSError, ValueError) as error:
        sys.exit(f'WL1 import: {error}')
