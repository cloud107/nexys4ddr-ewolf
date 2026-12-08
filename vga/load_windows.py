"""Load a Nexys 4 DDR bitstream via the installed Windows FTDI D2XX driver."""
import ctypes as ct
from pathlib import Path
import argparse
import time

DEVICE_ID = 0x03631093


class Jtag:
    def __init__(self, channel_a):
        self.dll = ct.WinDLL("ftd2xx.dll")
        self.handle = ct.c_void_p()
        self.call("OpenEx", ct.c_char_p(channel_a.encode("ascii")), 1, ct.byref(self.handle))

    def call(self, name, *args):
        result = getattr(self.dll, "FT_" + name)(*args)
        if result:
            raise OSError(f"FT_{name}: status {result}")

    def write(self, data):
        count = ct.c_ulong()
        self.call("Write", self.handle, data, len(data), ct.byref(count))
        if count.value != len(data):
            raise OSError(f"Short FTDI write: {count.value}/{len(data)}")

    def read(self, length):
        data = ct.create_string_buffer(length)
        count = ct.c_ulong()
        self.call("Read", self.handle, data, length, ct.byref(count))
        if count.value != length:
            raise OSError(f"Short FTDI read: {count.value}/{length}")
        return data.raw

    def tms(self, bits, count, tdi=0, read=False):
        self.write(bytes((0x6B if read else 0x4B, count - 1, bits | (tdi << 7))))

    def reset(self):
        self.tms(0x1F, 6)  # five ones, then Run-Test/Idle

    def instruction(self, code):
        self.tms(0x03, 4)
        self.write(bytes((0x3B, 4, code & 31)))
        self.tms(1, 1, code >> 5, read=True)
        self.tms(1, 2)
        self.write(b"\x87")
        low, high = self.read(2)
        return (low >> 3) | ((high >> 7) << 5)

    def idle_clocks(self, byte_count):
        self.write(b"\x19" + (byte_count - 1).to_bytes(2, "little") + bytes(byte_count))

    def identify(self):
        self.call("SetTimeouts", self.handle, 2000, 5000)
        self.call("SetBitMode", self.handle, 0, 0)
        self.call("SetBitMode", self.handle, 0, 2)
        self.call("Purge", self.handle, 3)
        self.write(bytes.fromhex("8a 97 8d 85 86 05 00 80 e8 eb 82 00 60 aa 87"))
        if self.read(2) != b"\xfa\xaa":
            raise OSError("FTDI failed MPSSE synchronization")
        self.reset()
        self.tms(1, 3)  # enter Shift-DR with the default IDCODE instruction
        self.write(b"\x39\x03\x00\x00\x00\x00\x00\x87")
        device = int.from_bytes(self.read(4), "little")
        self.reset()
        print(f"JTAG IDCODE: 0x{device:08x}", flush=True)
        if device & 0x0FFFFFFF != DEVICE_ID:
            raise OSError("Expected XC7A100T")

    def load(self, payload):
        self.instruction(0x0B)
        deadline = time.monotonic() + 2
        while not self.instruction(0x3F) & 0x10:
            if time.monotonic() > deadline:
                raise OSError("FPGA INIT_B stayed low")
        self.idle_clocks(15000)
        self.instruction(0x05)
        self.tms(1, 3)
        for offset in range(0, len(payload) - 1, 16384):
            chunk = payload[offset:min(offset + 16384, len(payload) - 1)]
            self.write(b"\x19" + (len(chunk) - 1).to_bytes(2, "little") + chunk)
        last = payload[-1]
        self.write(bytes((0x1B, 6, last & 127)))
        self.tms(1, 1, last >> 7)
        self.tms(1, 2)
        self.instruction(0x0C)
        self.idle_clocks(250)
        self.reset()
        status = self.instruction(0x3F)
        print(f"FPGA IR status: 0x{status:02x}", flush=True)
        if status & 0x33 != 0x31:
            raise OSError("FPGA did not report INIT_B and DONE")
        print("SRAM configuration complete (DONE=1).")


def bit_payload(path):
    with path.open("rb") as stream:
        def read(length):
            value = stream.read(length)
            if len(value) != length:
                raise ValueError("Truncated Xilinx bitstream")
            return value

        def size(length):
            return int.from_bytes(read(length), "big")

        read(size(2))
        if size(2) != 1:
            raise ValueError("Invalid Xilinx bitstream header")
        for expected in b"abcd":
            if read(1)[0] != expected:
                raise ValueError("Invalid Xilinx bitstream field")
            field = read(size(2)).rstrip(b"\0")
            if expected == ord("b") and field != b"xc7a100tcsg324-1":
                raise ValueError(f"Incorrect FPGA part: {field!r}")
        if read(1) != b"e":
            raise ValueError("Missing configuration payload")
        payload = read(size(4))
    if bytes.fromhex("aa995566") not in payload[:256]:
        raise ValueError("Missing configuration sync word")
    reverse = bytes(int(f"{i:08b}"[::-1], 2) for i in range(256))
    return payload.translate(reverse)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", required=True, help="FTDI channel A serial, including its A suffix")
    parser.add_argument("bitstream", nargs="?", type=Path)
    args = parser.parse_args()
    payload = bit_payload(args.bitstream) if args.bitstream else None
    jtag = Jtag(args.serial)
    try:
        jtag.identify()
        if payload is not None:
            jtag.load(payload)
    finally:
        try:
            jtag.call("SetBitMode", jtag.handle, 0, 0)
        finally:
            jtag.call("Close", jtag.handle)


if __name__ == "__main__":
    main()
