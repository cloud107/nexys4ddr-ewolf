"""Double-click launcher for the Nexys 4 DDR game keyboard bridge."""
import argparse
import tkinter as tk
from tkinter import messagebox

import serial
from serial.tools import list_ports

from windows_audio import keyboard_window


def board_port():
    candidates = [p.device for p in list_ports.comports()
                  if (p.vid, p.pid) == (0x0403, 0x6010)
                  and (p.serial_number or '').endswith('B')]
    if len(candidates) == 1:
        return candidates[0]
    if candidates:
        raise RuntimeError('Multiple matching ports: ' + ', '.join(candidates) +
                           '. Launch with --port COMx to choose one.')
    raise RuntimeError('No FPGA UART found. Connect the board USB cable and check the FTDI driver.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--port', help='Override automatic discovery, e.g. COM3')
    args = parser.parse_args()
    try:
        device = args.port or board_port()
        with serial.Serial(device, 115200, timeout=0, write_timeout=0.1) as port:
            keyboard_window(port)
    except (serial.SerialException, RuntimeError) as error:
        root = tk.Tk()
        root.withdraw()
        try:
            messagebox.showerror('Wolf3D FPGA Keyboard',
                                 f'{error}\n\nClose other keyboard or audio bridges before retrying.',
                                 parent=root)
        finally:
            root.destroy()


if __name__ == '__main__':
    main()
