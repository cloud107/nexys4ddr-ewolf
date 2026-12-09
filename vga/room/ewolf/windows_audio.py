"""Play WL1 game events on Windows, without sending input to the FPGA."""
import argparse
import math
import re
import struct
import wave
import winsound
from pathlib import Path

# Wolf3D sound enum -> original Sound Blaster sample, per ewolf3d sd_comm.c.
DIGITAL = {21:0, 41:1, 19:2, 18:3, 26:4, 24:5, 11:6, 51:7, 55:8,
           50:9, 59:10, 60:11, 29:12, 22:13, 25:13, 16:14, 46:15,
           56:20, 58:21, 61:22, 72:32}
TONES = {6:(155,), 9:(280,190,120), 12:(600,900), 30:(420,690), 31:(520,650),
         33:(490,730), 34:(490,730), 35:(660,880), 36:(660,880), 37:(660,880),
         38:(420,690,900), 40:(523,659,784), 44:(523,659,784,1047), 45:(660,880)}
RATE = 7000


def samples(path):
    data = path.read_bytes()
    count, _, first = struct.unpack_from('<3H', data)
    if not 0 < first < count - 1 or len(data) < 6 + count * 6:
        raise ValueError('Invalid VSWAP directory')
    offsets = struct.unpack_from(f'<{count}I', data, 6)
    sizes = struct.unpack_from(f'<{count}H', data, 6 + count * 4)

    def page(i):
        start, size = offsets[i], sizes[i]
        if not size or start < 6 + count * 6 or start + size > len(data):
            raise ValueError(f'Invalid VSWAP sound page {i}')
        return data[start:start + size]

    directory = page(count - 1)
    result = {}
    for event, sample in DIGITAL.items():
        if 4 * (sample + 1) > len(directory):
            continue
        start, size = struct.unpack_from('<HH', directory, 4 * sample)
        pages = (size + 4095) // 4096
        if not size or first + start + pages > count - 1:
            continue
        pcm = b''.join(page(first + start + i) for i in range(pages))
        if len(pcm) < size:
            raise ValueError(f'Truncated sound {sample}')
        result[event] = pcm[:size]
    for event, notes in TONES.items():
        result.setdefault(event, bytes(128 + round(32 * (1 - i/420) * math.sin(2*math.pi*f*i/RATE))
                                       for f in notes for i in range(420)))
    return result


def write_wav(path, pcm):
    with wave.open(str(path), 'wb') as out:
        out.setparams((1, 1, RATE, 0, 'NONE', 'not compressed'))
        out.writeframes(pcm)


def play_events(play, pending, data):
    pending.extend(data)
    while (end := pending.find(b'\n')) >= 0:
        line = pending[:end]
        del pending[:end + 1]
        if re.fullmatch(rb'![0-9a-f]{2}', line):
            event = int(line[1:], 16)
            if play(event):
                print(f'Played sound {event}', flush=True)
    if len(pending) > 128:
        pending.clear()


KEYS = dict(w=1, up=1, s=2, down=2, left=4, right=8,
            space=16, e=32, a=64, d=128)


class MouseInput:
    def __init__(self):
        self.clear()

    def clear(self):
        self.firing = False
        self.fire_until = 0.0
        self.motion = 0
        self.discard_pending = True

    def press(self, now):
        self.firing = True
        self.fire_until = now + 0.12

    def move(self, delta):
        self.motion += delta

    def packet(self, mask, now):
        keys = bytes([0x80 | (self.apply(mask, now) & 63), 0xc0 | (mask >> 6)])
        motion, self.motion = max(-512, min(511, self.motion)), 0
        if mask & (KEYS['left'] | KEYS['right']):
            return keys + b'\x00'
        # Each byte carries a signed six-bit delta. Split rather than stretching
        # a fast movement over future ticks.
        packets = bytearray(keys)
        if self.discard_pending:
            packets.append(0)
            self.discard_pending = False
        while motion:
            part = max(-32, min(31, motion))
            packets.append(part & 63)
            motion -= part
        return bytes(packets)

    def release(self):
        self.firing = False

    def apply(self, mask, now):
        if self.firing or now < self.fire_until:
            mask |= KEYS['space']
        return mask


def keyboard_window(port, play=None):
    import ctypes
    from ctypes import wintypes
    from time import monotonic
    import tkinter as tk
    import serial

    root = tk.Tk()
    root.title('Wolf3D - PC Keyboard + Audio' if play else 'Wolf3D FPGA Keyboard')
    root.resizable(False, False)
    tk.Label(root, text='Click to capture mouse  |  Esc to release\n'
            'Move mouse: turn    Left click: fire\n'
            'W/S: forward/back    A/D: strafe    Left/Right arrows: turn\n'
            'E: use    Space: fire',
            padx=24, pady=18, justify='center').pack()
    audio_status = 'Audio active; ' if play else ''
    status = tk.StringVar(value=f'{port.port} connected; {audio_status}waiting for focus')
    tk.Label(root, textvariable=status, pady=8).pack()
    held, pending = set(), bytearray()
    mouse = MouseInput()
    focused = False
    captured = False
    failure = None
    user32 = ctypes.WinDLL('user32', use_last_error=True)
    user32.GetCursorPos.argtypes = [ctypes.POINTER(wintypes.POINT)]
    user32.SetCursorPos.argtypes = [ctypes.c_int, ctypes.c_int]

    def center():
        return (root.winfo_rootx() + root.winfo_width() // 2,
                root.winfo_rooty() + root.winfo_height() // 2)

    def release_mouse():
        nonlocal captured
        captured = False
        mouse.clear()
        root.configure(cursor='')

    def sample_mouse():
        x, y = center()
        point = wintypes.POINT()
        if not user32.GetCursorPos(ctypes.byref(point)):
            release_mouse()
        elif (point.x, point.y) != (x, y):
            if user32.SetCursorPos(x, y):
                mouse.move(point.x - x)
            else:
                release_mouse()

    def send_keys():
        mask = 0
        for key in held:
            mask |= KEYS[key]
        port.write(mouse.packet(mask, monotonic()))

    def tick():
        nonlocal failure
        try:
            data = port.read(min(port.in_waiting, 4096))
            if play:
                play_events(play, pending, data)
            if focused:
                if captured:
                    sample_mouse()
                send_keys()
        except (serial.SerialException, RuntimeError) as error:
            failure = error
            root.destroy()
            return
        root.after(15, tick)

    def focus_in(_):
        nonlocal focused
        focused = True
        status.set(f'{port.port} connected; {audio_status}PC keyboard active')

    def focus_out(_):
        nonlocal focused
        focused = False
        held.clear()
        release_mouse()
        status.set(f'{port.port} connected; {audio_status}waiting for focus')
        try:
            port.write(b'\x40')  # Return input to the board HOST keyboard.
        except serial.SerialException:
            pass

    def key(event, down):
        name = event.keysym.lower()
        if focused and name in KEYS:
            if down:
                held.add(name)
            else:
                held.discard(name)
            return 'break'

    def mouse_press(_):
        nonlocal captured
        if not captured:
            root.focus_set()
            if focused and user32.SetCursorPos(*center()):
                captured = True
                root.configure(cursor='none')
        else:
            mouse.press(monotonic())
        return 'break'

    def escape(_):
        release_mouse()
        return 'break'

    root.bind('<ButtonPress-1>', mouse_press)
    root.bind('<ButtonRelease-1>', lambda event: mouse.release())
    root.bind('<Escape>', escape)
    root.bind('<FocusIn>', focus_in)
    root.bind('<FocusOut>', focus_out)
    root.bind('<KeyPress>', lambda event: key(event, True))
    root.bind('<KeyRelease>', lambda event: key(event, False))
    root.after(0, tick)
    try:
        root.mainloop()
        if failure:
            raise failure
    finally:
        try:
            port.write(b'\x40')
        except serial.SerialException:
            pass


def main():
    import tempfile
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--samples', type=Path, required=True, help='Local Shareware VSWAP.WL1')
    ap.add_argument('--port', default='COM3')
    ap.add_argument('--test', action='store_true', help='Play a local sample without opening COM')
    ap.add_argument('--keyboard', action='store_true', help='Use the PC keyboard while the game control window is focused')
    ap.add_argument('--bgm', type=Path, help='Loop this WAV beneath the game effects')
    args = ap.parse_args()
    with tempfile.TemporaryDirectory(prefix='ewolf-sfx-') as tmp:
        paths = {}
        for event, pcm in samples(args.samples).items():
            paths[event] = str(Path(tmp) / f'{event}.wav')
            write_wav(paths[event], pcm)
        mixer = None
        try:
            if args.bgm:
                from pygame import mixer
                mixer.init(frequency=44100, size=-16, channels=2, buffer=512)
                effects = {event: mixer.Sound(path) for event, path in paths.items()}
                effect_channel = mixer.Channel(0)
                mixer.music.load(str(args.bgm))
                mixer.music.set_volume(0.30)
                mixer.music.play(loops=-1)
                print(f'Looping BGM: {args.bgm.name}', flush=True)

                def play(event):
                    if event not in effects:
                        return False
                    effect_channel.play(effects[event])
                    return True
            else:
                def play(event):
                    if event not in paths:
                        return False
                    winsound.PlaySound(paths[event], winsound.SND_FILENAME |
                                       winsound.SND_ASYNC | winsound.SND_NODEFAULT)
                    return True

            if args.test:
                if mixer:
                    import time
                    play(24)
                    assert mixer.music.get_busy() and effect_channel.get_busy()
                    time.sleep(effects[24].get_length())
                    assert mixer.music.get_busy()
                    print('Music and sound effect playback succeeded.', flush=True)
                else:
                    winsound.PlaySound(paths[24], winsound.SND_FILENAME | winsound.SND_NODEFAULT)
                    print('Windows playback succeeded.', flush=True)
                return
            import serial
            with serial.Serial(args.port, 115200, timeout=0 if args.keyboard else 0.25,
                               write_timeout=0.1) as port:
                print(f'Listening on {args.port}; {len(paths)} effects loaded.', flush=True)
                if args.keyboard:
                    keyboard_window(port, play)
                else:
                    pending = bytearray()
                    while True:
                        play_events(play, pending, port.read(1))
        finally:
            if mixer:
                mixer.quit()
            else:
                winsound.PlaySound(None, 0)


if __name__ == '__main__':
    try:
        main()
    except KeyboardInterrupt:
        pass
