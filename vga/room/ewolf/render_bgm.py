"""Render E1M1's GETTHEM AdLib track from local Wolf3D Shareware data."""
import argparse
from pathlib import Path
import struct
import wave

import pyopl


def render(header, audio, output):
    # STARTMUSIC (261) + GETTHEM_MUS (3), per the WL1 engine.
    chunk = 264
    if len(header) < (chunk + 2) * 4:
        raise ValueError('Truncated AUDIOHED.WL1')
    start, end = struct.unpack_from('<II', header, chunk * 4)
    if not start + 2 <= end <= len(audio):
        raise ValueError('Invalid music chunk bounds')
    size, = struct.unpack_from('<H', audio, start)
    if not size or size % 4 or start + 2 + size > end:
        raise ValueError('Invalid AdLib event stream')
    events = list(struct.iter_unpack('<BBH', audio[start + 2:start + 2 + size]))
    ticks = sum(event[2] for event in events)
    if not 0 < ticks <= 700 * 600:
        raise ValueError('Unexpected music duration')
    rate = 44100
    opl = pyopl.opl(rate, 2, 1)
    output.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(output), 'wb') as wav:
        wav.setparams((1, 2, rate, 0, 'NONE', 'not compressed'))
        for register, value, delay in events:
            opl.writeReg(register, value)
            remaining = delay * (rate // 700)
            while remaining:
                frames = min(remaining, 512)
                pcm = bytearray(frames * 2)
                opl.getSamples(pcm)
                wav.writeframesraw(pcm)
                remaining -= frames
    return ticks / 700


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--data', required=True, type=Path, help='Folder with AUDIOHED.WL1 and AUDIOT.WL1')
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    seconds = render((args.data / 'AUDIOHED.WL1').read_bytes(),
                     (args.data / 'AUDIOT.WL1').read_bytes(), args.output)
    print(f'Rendered GETTHEM: {seconds:.2f} s')
