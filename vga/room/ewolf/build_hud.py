"""Convert original WL1 HUD pictures to compact RGB332 assets."""
import ast
import struct
import sys
from pathlib import Path


def read_file(folder, name):
    files = [p for p in folder.iterdir() if p.is_file() and p.name.lower() == name]
    if len(files) != 1:
        raise ValueError(f'expected exactly one {name.upper()} in {folder}')
    return files[0].read_bytes()


def emit(source, generated):
    dictionary = read_file(source, 'vgadict.wl1')
    graph = read_file(source, 'vgagraph.wl1')
    head = read_file(source, 'vgahead.wl1')
    if len(dictionary) != 1024 or len(head) != 471:
        raise ValueError('expected Shareware 1.4 graphics dictionary and header')
    nodes = list(struct.iter_unpack('<HH', dictionary))
    offsets = [int.from_bytes(head[i:i+3], 'little') for i in range(0, len(head), 3)]
    limits = sorted({o for o in offsets if o < len(graph)} | {len(graph)})

    def unpack(chunk, expected):
        start = offsets[chunk]
        end = next((o for o in limits if o > start), 0)
        if end < start + 4 or struct.unpack_from('<I', graph, start)[0] != expected:
            raise ValueError(f'invalid size for graphics chunk {chunk}')
        node = 254
        pixels = bytearray()
        for value in graph[start+4:end]:
            for bit in range(8):
                child = nodes[node][value >> bit & 1]
                if child < 256:
                    pixels.append(child)
                    if len(pixels) == expected:
                        return pixels
                    node = 254
                elif child < 511:
                    node = child - 256
                else:
                    raise ValueError(f'invalid Huffman node in chunk {chunk}')
        raise ValueError(f'truncated graphics chunk {chunk}')

    dimensions = list(struct.iter_unpack('<HH', unpack(0, 144 * 4)))
    block = (generated / 'objs.c').read_text().split('gamepal[] =', 1)[1].split('};', 1)[0]
    values = [ord(ast.literal_eval(v)) if v.startswith("'") else int(v, 0)
              for token in block.strip()[1:].split(',') if (v := token.strip())]
    if len(values) < 768 or any(not 0 <= v <= 63 for v in values[:768]):
        raise ValueError('invalid upstream VGA palette')
    rgb = [((r * 7 + 31) // 63 << 5) | ((g * 7 + 31) // 63 << 2) | ((b * 3 + 31) // 63)
           for r, g, b in zip(values[:768:3], values[1:768:3], values[2:768:3])]
    chunks = [98, *range(103, 143)]
    lines = ['#include "hud.h"']
    table = []
    for chunk in chunks:
        # Animate the healthy face; reuse the center portrait for each damage tier.
        if 124 <= chunk <= 141:
            center = 125 + (chunk - 124) // 3 * 3
            if chunk != center:
                table.append(f'    {{24, 32, HUD_BITS_{center}, p{center}, d{center}}},')
                continue
        w, h = dimensions[chunk - 3]
        expect = ((320, 40) if chunk == 98 else (48, 24) if chunk < 107 else
                  (8, 16) if chunk < 121 else (24, 32))
        if (w, h) != expect:
            raise ValueError(f'wrong dimensions for graphics chunk {chunk}: {w}x{h}')
        planar = unpack(chunk, w * h)
        pixels = bytes(rgb[planar[(x % 4) * (w * h // 4) + y * w // 4 + x // 4]]
                       for y in range(h) for x in range(w))
        palette = sorted(set(pixels))
        index = {c: i for i, c in enumerate(palette)}
        bits = (len(palette) - 1).bit_length()
        words = []
        for pos in range(0, len(pixels), 4):
            words.append(sum(index[c] << (i * bits) for i, c in enumerate(pixels[pos:pos+4])))
        # Pack groups of four into a continuous, byte-aligned stream (two groups per pair).
        packed = bytearray()
        for i in range(0, len(words), 2):
            packed.extend((words[i] | (words[i+1] << (4 * bits))).to_bytes(bits, 'little'))
        for i in range(len(words)):
            pair = int.from_bytes(packed[(i//2)*bits:(i//2+1)*bits], 'little')
            recovered = bytes(palette[(pair >> ((4*(i%2)+j)*bits)) & ((1<<bits)-1)] for j in range(4))
            if recovered != pixels[4*i:4*i+4]:
                raise ValueError(f'packing error in chunk {chunk}')
        for prefix, data in [('p', palette), ('d', packed or b'\0')]:
            lines.append(f'static const uint8_t {prefix}{chunk}[] = {{')
            lines.extend('    ' + ','.join(map(str, data[i:i+24])) + ',' for i in range(0, len(data), 24))
            lines.append('};')
        lines.append(f"#define HUD_BITS_{chunk} {bits}")
        table.append(f'    {{{w}, {h}, {bits}, p{chunk}, d{chunk}}},')
    lines.extend(['const struct hud_picture hud_pictures[] = {', *table, '};'])
    (generated / 'hud_assets.c').write_text('\n'.join(lines) + '\n', encoding='ascii')


if __name__ == '__main__':
    try:
        emit(Path(sys.argv[1]), Path(sys.argv[2]))
    except (OSError, ValueError, struct.error) as error:
        sys.exit(f'WL1 HUD: {error}')
