# ewolf3d on Nexys 4 DDR

This port runs the upstream ewolf3d wall renderer, map decompressor, door
logic, and actor loop on the existing PicoRV32 SoC. The build fetches a pinned
revision of the [upstream source](https://github.com/pbrook/ewolf3d).
The three maps, wall textures, human sentry sprites, and VGA status display are generated
locally. No WL1 data files are required.

The campaign goes through the brick depot, stone barracks, and metal service wing.
Walk up to a door and press E. Face a green exit panel and press E to advance.
Ammo and medkits are scattered through the levels. The top marks show the
current level. After the final exit, press Space to restart the campaign.
Use WASD or the arrow keys to move and turn, and Space or the center board
button to fire. The closest visible target behind the reticle takes damage.
For reliable key release, plug the keyboard into Windows and run
`windows_keyboard.ps1`. Keep its window focused while playing, and leave the
FPGA connected to Windows via the board's USB-JTAG port. The bridge sends
the current key state and clears it on focus loss. It supports continuous
turning while a key is held. FPGA-side input clears if the bridge stops
transmitting. Reset the FPGA CPU to return to the board's HOST input.
The engine renders in a 128×64 indexed-color buffer. The platform adapter
expands it into the existing 320×200 VGA buffer with black margins.

## Build and load

Use the same LLVM, Yosys, and openXC7 installation as the parent room
project. This build configures 128 KiB of program RAM in BRAM.

```sh
OPENXC7_ROOT=/path/to/openxc7 ./build.sh
iverilog -g2012 -s testbench -o build/test ../picorv32.v ../keyboard.v ../serial_keys.v ../room.v testbench.sv
vvp build/test
```

Use the existing Windows Python loader to load
`build/nexys4ddr_ewolf.bit`. To return to the three-level prototype,
reload the parent project's `build/nexys4ddr_room.bit`.

The UART emits a startup line and one diagnostic line every 32 frames.
It also logs input changes. The eight hexadecimal fields report frame interval in 100 MHz cycles,
input mask, health, ammo, number of living targets, PS/2 diagnostics, view angle, and level (bit 8 indicates campaign completion).

## Standalone boot and updates

On macOS or Linux, connect the board's USB-JTAG port and use openFPGALoader
to program and verify the onboard SPI flash.

```sh
openFPGALoader -b nexys_a7_100 -f --verify build/nexys4ddr_ewolf.bit
```

Set JP1 to SPI with the board powered off. Power the board back on to boot
from flash. The VGA display and a compatible keyboard connected to the
board's HOST port can be used without the Windows keyboard bridge.
