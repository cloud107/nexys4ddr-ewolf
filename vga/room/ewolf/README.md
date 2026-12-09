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

## Recommended 576×288 hardware-accelerated build

Build from this directory on Linux or WSL using your own unpacked Shareware 1.4 data (see the file requirements below). This is normal gameplay; do not add `--practice`.

```sh
OPENXC7_ROOT=/path/to/openxc7 ./build.sh --wl1 /path/to/unpacked-wl1 \
  --color --hud --host-audio --quality-576-hwwall --mouse-look --strafe
out=build/wl1-color-hud-audio-quality-576-fast-hwwall-mouse-look-strafe/build
bit="$out/nexys4ddr_ewolf_wl1_color_hud_audio_quality_576_fast_hwwall_mouse_look_strafe.bit"
openFPGALoader -b nexys_a7_100 "$bit"             # Temporary JTAG load
# After testing and backing up the existing SPI image:
openFPGALoader -b nexys_a7_100 -f --verify "$bit" # Persistent SPI install
```

The board outputs 640×480 VGA, displaying the 576×288 internal scene in a 640×320 area above the original HUD. The FPGA draws wall columns directly into the back buffer; the PicoRV32 still handles the ray casting, sprites, weapon, HUD and gameplay. This build uses 132/135 RAMB36 blocks (8 KiB of main RAM is mapped to LUTRAM), passed the full VGA/HUD simulation, and met 100 MHz in place-and-route (110.46 MHz estimated maximum).

On the board at 100 MHz, short E1M1 tests measured a median of 29.76 FPS both idle and during a fixed turn, with occasional 19.84 FPS samples. The 576×288 build rendered about 12% more scene pixels than the 544×272 hardware build at the same measured medians. These tests do not measure worst-case campaign performance. The 640×320 and 720×360 source options are experiments, not validated boot images: neither has completed validation at 100 MHz.

For combined Windows keyboard, mouse and sound, after following the setup below, run:

```powershell
python windows_audio.py --port COM3 --keyboard --samples 'C:\path\to\VSWAP.WL1' --bgm build/getthem.wav
```

Use your own COM port and paths; omit `--bgm` if you have not rendered the music. Do not commit or distribute the WL1 data, generated firmware images, bitstreams, SPI dumps or rendered music containing original assets without checking the asset license.

## Build and load (three-level demo)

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

## Original Wolfenstein 3D Shareware levels

Use matching `GAMEMAPS.WL1`, `MAPHEAD.WL1`, `VGAHEAD.WL1`, and `VSWAP.WL1` from an unpacked Shareware 1.4 distribution. Keep the data outside Git. The WL1 build uses the original maps, wall textures and sprites, converted to ewolf3d's 16-shade renderer. It still runs on PicoRV32 and uses the Nexys controls and HUD; it does not run the DOS EXE or restore DOS audio or menus.

From this directory on Linux, macOS or WSL:

```sh
./build.sh --wl1 /path/to/unpacked-wl1 --firmware-only
OPENXC7_ROOT=/path/to/openxc7 ./build.sh --wl1 /path/to/unpacked-wl1
```

The outputs are under `build/wl1/build/`; the full build produces `nexys4ddr_ewolf_wl1.bit`. The demo still uses `build/` and has no WL1 dependency. The WL1 build reserves 352 KiB for firmware RAM instead of the demo's 128 KiB; it still reserves at least 4 KiB for stack at link time. Check openXC7's resource and timing report before loading. Use the existing Windows loader or openFPGALoader without `-f` to try the bitstream without overwriting Flash. Reload the demo bitstream to fall back.

To smoke-test the WL1 firmware in Icarus (after `--firmware-only`):

```sh
iverilog -g2012 -s testbench -Ptestbench.RAM_BITS=19 -Ptestbench.RAM_BYTES=360448 \
  -o build/wl1/test ../picorv32.v ../keyboard.v ../serial_keys.v ../room.v testbench.sv
(cd build/wl1 && vvp ./test)
```

The simulation checks boot and first complete frame, not level progression. On hardware, verify E1M1, its ordinary exit to E1M2, the secret floor and its return to E1M2, and the final victory separately. Do not redistribute generated firmware or bitstreams containing the original data without checking the data license.

### Color and practice options

Add `--color` to use 16 representative colors from the original VGA palette instead of grayscale. Textures and sprites are still compressed; this is not the DOS 256-color renderer. The bitstream is `build/wl1-color/build/nexys4ddr_ewolf_wl1_color.bit`.

Add `--practice` to enable invulnerability and unlimited ammunition. With both flags, the bitstream is `build/wl1-color-practice/build/nexys4ddr_ewolf_wl1_color_practice.bit`. Neither option replaces the default grayscale build.

### Original status bar

Add `--hud` to draw the original 320×40 status bar, including the portrait, floor, score, lives, health, ammo, keys, and equipped weapon. The same Shareware 1.4 data directory must also contain `VGADICT.WL1` and `VGAGRAPH.WL1`. The healthy portrait glances left and right; the damaged portraits change with health but use a single pose per damage tier.

```sh
OPENXC7_ROOT=/path/to/openxc7 ./build.sh --wl1 /path/to/unpacked-wl1 --color --practice --hud
```

This combination writes `build/wl1-color-practice-hud/build/nexys4ddr_ewolf_wl1_color_practice_hud.bit`. The existing bitstreams are not replaced.

### Higher-resolution test build

Add `--hd` to a WL1 build with `--hud` to render the 3D view at 256×128 instead of 128×64. The 640×480 VGA mode, displayed view size, and HUD layout stay the same. This build allocates 368 KiB of firmware RAM and writes to a separate `-hd` directory; omit `--hd` for the original build. Check the timing report and test the frame rate on the board before replacing a flash image.

Add `--quality` instead of `--hd` for the 320×160 comparison build. The rendered viewport fills the area above the unchanged 320×40 HUD; VGA remains 640×480. Outputs are isolated in a `-quality` directory. The build emits `ewolf render` lines with five hexadecimal cycle counts at 100 MHz: clear, walls, sprites/weapon, composition (including HUD), and wait for display swap.

Use `--quality-fast` in place of `--quality` to keep the 320×160 viewport and original HUD while moving the 16-color viewport lookup into VGA scanout. Firmware transfers packed 4-bit pixels rather than expanding each pixel to RGB332. This builds a separate `-quality-fast` image; the profiling lines remain available for comparison.

Use `--quality-plus` with `--wl1`, `--color` and `--hud` for a separate 320×160 build with direct RGB444 scanout for the same 16 scene colors. The HUD stays RGB332 and is only redrawn when its displayed state changes in the current back buffer. Use the existing `ewolf render` diagnostics to compare performance with `--quality-fast`.

Use `--quality-detail` in place of `--quality-plus` to encode the original wall textures with four colors per column rather than four colors per group of four columns. This retains the 16-color scene palette, RGB444 output, HUD caching, and 320×160 resolution. Compare texture fidelity and room-transition performance before making it the boot image.

Use `--quality-384` for a separate 384×192 native render. VGA timing stays at 640×480; the FPGA scales the scene to 640×320 with nearest-neighbor sampling and leaves the original HUD unchanged. This build allocates 400 KiB of firmware RAM and retains detailed wall textures, RGB444 scanout, and profiling.

Use `--quality-384-fast` to build a separate speed variant at the same 384×192 resolution. It keeps the same wall colors and samples, but stores display indices directly in the decoded wall cache and compiles the renderer with `-O2`. Compare `ewolf render` timings at the same position and angle before choosing between the two builds.

`--quality-416-fast` and `--quality-448-fast` extend that renderer to 416×208 and 448×224. These are native 3D render sizes, not VGA output modes. Both routed at 100 MHz using 132 of 135 RAMB36 blocks. The 448 build deduplicates identical encoded wall columns without changing their decoded pixels and packs the scene and HUD more tightly in each display bank. A larger native render needs a new framebuffer layout: a 480×240 scene alone takes 14,400 words, and this design's logical HUD starts at word 12,800.

On the 100 MHz board, short UART samples at the E1M1 spawn gave both 416×208 and 448×224 an idle median of 19.84 FPS and a fixed-turn median of 14.88 FPS. At 448×224 all six turn samples were 14.88 FPS, and steady idle samples had less than 0.4 ms left before the next swap. These are spot measurements, not worst-case campaign performance. 448×224 passed complete VGA scene/HUD simulation and is the highest tested mode in this layout; increasing resolution without first reducing render cost would sacrifice frame-rate headroom. Testing used SRAM only.

### Experimental back-buffer rendering

`--quality-448-clear` is a same-resolution comparison that clears the packed viewport in batches of 32-bit writes. `--quality-448-direct`, `--quality-480-direct`, and `--quality-512-direct` additionally render into the display back buffer over a byte-enabled CPU port. There is no separate CPU scene buffer and no scene copy at presentation. The HUD follows the packed scene in each bank; VGA reads only the front bank and the banks still swap at vertical blank. The 448 direct design routed at 100 MHz with 120 of 135 RAMB36 blocks, compared with 132 for the copy-based design. Compare render-stage times on hardware before choosing a mode: eliminating the copy does not eliminate per-pixel read/modify/write work.

On the 100 MHz board, both 480×240 and 512×256 direct builds produced an idle median of 19.84 FPS and a fixed-turn median of 14.88 FPS in short E1M1 spawn samples. 512×256 used 128/135 RAMB36 blocks, cleared the scene in about 2.08 ms, and spent up to about 60 ms on walls in the sampled turn. The unchanged-HUD compose stage was about 0.01 ms. These are SRAM-only telemetry results, not full-campaign performance or visual verification.

The 544×272 direct build routed with 132/135 RAMB36 blocks and an estimated 100.82 MHz maximum at the 100 MHz constraint. It passed full VGA/HUD simulation and ran on the board, but the same short E1M1 benchmark gave 14.88 FPS idle and 13.39 FPS turning (four turn samples, 11.90–14.88 FPS). Wall rendering reached 67.75 ms in that test. The board was returned to 512×256 as the highest tested mode that met the frame-rate target. The 576×288 attempt failed placement: the netlist used 88 RAMB36 blocks for CPU RAM and 48 for the framebuffer, one more than the device has. Reducing CPU RAM to 344 KiB with losslessly packed 12-bit wall indices passed the firmware linker guard but still mapped to 88 CPU RAM blocks. This is a limit of the tested memory mapping, not a limit of the FPGA with a different memory architecture.

### Experimental hardware wall renderer

`--quality-512-hwwall` and `--quality-544-hwwall` use the same textures and fixed-point sampling as the direct software renderer. The CPU still casts rays, clips each wall column, and renders sprites and HUD. The FPGA samples each submitted wall column and updates the packed back buffer without changing adjacent pixels. The CPU waits for wall completion before drawing sprites; VGA still swaps only during vertical blank. `wall_column_tb.sv` checks sampling, clipping, adjacent nibbles, and buffer isolation. The full `testbench.sv` can compare deterministic scene/HUD signatures against the software image. The 512 hardware version routed with 128/135 RAMB36 blocks at the 100 MHz constraint; routing alone does not establish performance.

At both 512×256 and 544×272, the software and hardware builds matched scene/HUD signatures for the first two presented frames and passed the full scanout test. In an SRAM-only E1M1 spawn test, the 544×272 hardware build reached a median of 29.76 FPS both idle and turning, versus 14.88 and 13.39 FPS for the 544×272 software build. Its wall stage took about 13.6–14.8 ms in the turn samples; these short tests do not characterize the whole campaign.

## Windows keyboard and mouse

For proportional mouse turning, build the matching FPGA image with `--mouse-look` (separate `-mouse-look` output) and use `Wolf3D-FPGA-MouseLook-Smooth.exe`. The controller sends signed horizontal movement, not turn-key pulses. Older FPGA images ignore those movement packets; keyboard and left-click firing still work. Try the new image in SRAM before replacing Flash.

For A/D strafing, add `--strafe` to the FPGA build with `--mouse-look` and run the current `windows_audio.py --keyboard` controller. W/S and Up/Down move forward and backward, A/D strafe left and right, and Left/Right still turn. Click inside the controller to capture the mouse; this first click does not fire. Move the mouse horizontally to turn; after capture, left click or Space fires, and E uses doors and switches. Esc releases the mouse; switching away clears PC input and returns control to the board's HOST keyboard. Keep only one controller or audio listener on the COM port.

## Windows sound effects

Build with `--wl1`, `--color`, `--hud`, and `--host-audio` and load the resulting `build/wl1-color-hud-audio/build/nexys4ddr_ewolf_wl1_color_hud_audio.bit` into SRAM. On Windows, install `pyserial==3.5`, then run `python windows_audio.py --port COM3 --samples PATH_TO_VSWAP.WL1` from this directory. Use the matching local Shareware 1.4 data and your board's actual COM port. Keep the listener running while playing; it does not need focus. Close other applications using the same serial port. Use `--test` to play one sample without opening the serial port.

The board sends effect IDs, not PCM audio. Windows plays original digitized samples where available and short synthesized cues for selected events without samples. New effects can interrupt older effects. The board's HOST keyboard works independently of the listener; add `--keyboard` to control the game from the focused Windows window.

For optional background music, install `pyopl==2.0` and `pygame-ce==2.5.6` in the listener's Python environment. Run `python render_bgm.py --data PATH_TO_UNPACKED_WL1 --output build/getthem.wav` with local `AUDIOHED.WL1` and `AUDIOT.WL1`, then append `--bgm build/getthem.wav` to the listener command. This loops the original E1M1 track under the sound effects; it does not change tracks between levels or require rebuilding the bitstream.

## Standalone boot and updates

On macOS or Linux, connect the board's USB-JTAG port and use openFPGALoader
to program and verify the onboard SPI flash.

```sh
openFPGALoader -b nexys_a7_100 -f --verify build/nexys4ddr_ewolf.bit
```

Set JP1 to SPI with the board powered off. Power the board back on to boot
from flash. The VGA display and a compatible keyboard connected to the
board's HOST port can be used without the Windows keyboard bridge.
