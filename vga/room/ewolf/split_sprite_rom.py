"""Emit 4 KiB sprite ROM banks as little-endian 32-bit hex words."""
import sys
from pathlib import Path


def main(path):
    data = path.read_bytes()
    if not 0 < len(data) <= 128 * 1024:
        raise SystemExit('Sprite ROM must contain 1 to 131072 bytes')
    bank_size = 4096
    count = (len(data) + bank_size - 1) // bank_size
    data = data.ljust(count * bank_size, b'\0')
    for bank in range(count):
        chunk = data[bank * bank_size:(bank + 1) * bank_size]
        path.with_name(f'sprite-{bank:02d}.hex').write_text(''.join(
            f'{int.from_bytes(chunk[i:i + 4], "little"):08x}\n'
            for i in range(0, bank_size, 4)), encoding='ascii')
    print(count)


if __name__ == '__main__':
    main(Path(sys.argv[1]))
