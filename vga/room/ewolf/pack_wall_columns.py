"""Deduplicate the 18-byte encoded columns of the detailed wall build."""
import re
import sys
from pathlib import Path


def pack(source, compact=False):
    pattern = r'(const byte ROMAREA WallData\[\] = \{)([^}]*)(\};)'
    data, = re.finditer(pattern, source)
    raw = bytes(int(value) for value in data[2].split(',') if value.strip())
    stride = 18  # two palette bytes and 64 two-bit texels
    if not raw or len(raw) % (64 * stride):
        raise ValueError('Expected complete 64-column wall textures')
    columns = [raw[i:i + stride] for i in range(0, len(raw), stride)]
    dictionary = list(dict.fromkeys(columns))
    lookup = {column: index for index, column in enumerate(dictionary)}
    ids = [lookup[column] for column in columns]
    assert len(dictionary) <= 65536 and b''.join(dictionary[i] for i in ids) == raw

    def lines(values):
        return '\n'.join(', '.join(map(str, values[i:i + 18])) + ','
                         for i in range(0, len(values), 18))

    index_type, index_data, index_size = 'unsigned short', ids, len(ids) * 2
    if compact:
        if len(dictionary) > 4096:
            raise ValueError('Wall column dictionary exceeds 12-bit indices')
        index_type, index_data = 'byte', bytearray()
        for lo, hi in zip(ids[::2], ids[1::2]):
            index_data.extend((lo & 255, (lo >> 8) | ((hi & 15) << 4), hi >> 4))
        decoded = []
        for i in range(0, len(index_data), 3):
            lo, mid, hi = index_data[i:i + 3]
            decoded.extend((lo | ((mid & 15) << 8), (mid >> 4) | (hi << 4)))
        if decoded != ids:
            raise ValueError('Packed wall column indices failed round-trip verification')
        index_size = len(index_data)

    packed = ('const byte ROMAREA WallData[] = {\n' + lines(b''.join(dictionary)) +
              f'\n}};\nconst {index_type} ROMAREA WallColumnIds[] = {{\n' + lines(index_data) + '\n};')
    print(f'Wall column bytes: {len(raw)} -> {len(dictionary) * stride + index_size}', file=sys.stderr)
    return source[:data.start()] + packed + source[data.end():]


if __name__ == '__main__':
    print(pack(Path(sys.argv[1]).read_text(), compact='--compact' in sys.argv[2:]), end='')
