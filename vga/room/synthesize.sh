#!/usr/bin/env bash
set -euo pipefail
: "${OPENXC7_ROOT:?Set OPENXC7_ROOT to the extracted openXC7 directory}"
export PATH="$OPENXC7_ROOT/bin:$PATH"
hardware="$(cd "$(dirname "$0")" && pwd)"
part=xc7a100tcsg324-1
db="$OPENXC7_ROOT/share/nextpnr/external/prjxray-db/artix7"
ram_params="chparam -set RAM_ADDRESS_BITS $1"
if [[ $# -ge 3 ]]; then
    ram_params+=" -set RAM_BYTES $3"
fi
if [[ ${4:-0} =~ ^([1-9]|1[0123])$ ]]; then
    ram_params+=" -set INDEXED_VIEW $4"
fi
if [[ ${5:-0} == 1 ]]; then ram_params+=" -set WALL_HW 1"; fi
if [[ ${6:-0} == 8192 ]]; then ram_params+=" -set RAM_TAIL_BYTES 8192"; fi
if [[ ${7:-0} =~ ^([1-9]|[12][0-9]|3[012])$ ]]; then ram_params+=" -set SPRITE_ROM_BANKS $7"; fi
# Optional workaround for synthesis crashes in wide-LUT mapping.
synth_flags=
if [[ ${EWOLF_NARROW_LUTS:-0} == 1 ]]; then synth_flags=-nowidelut; fi
rm -f "build/$2.bit"
yosys -Q -l build/synth.log -p "read_verilog \"$hardware/picorv32.v\" \"$hardware/keyboard.v\" \"$hardware/serial_keys.v\" \"$hardware/room.v\"; $ram_params room; synth_xilinx -arch xc7 -top room $synth_flags; write_json build/room.json"
nextpnr-xilinx --device "$part" --freq 100 --json build/room.json \
    -o xdc="$hardware/room.xdc" -o fasm=build/room.fasm --report build/report.json
# PS/2 is open drain. Replace the pull setting on F4 and B2 because
# this openXC7 backend emits PULLTYPE.NONE for these inputs.
awk '
    /^RIOB33_X57Y123[.]IOB_Y0[.]PULLTYPE[.]NONE$/ { clock++; sub(/NONE$/, "PULLUP") }
    /^RIOB33_X57Y129[.]IOB_Y1[.]PULLTYPE[.]NONE$/ { data++; sub(/NONE$/, "PULLUP") }
    { print }
    END { if (clock != 1 || data != 1) exit 1 }
' build/room.fasm > build/room-pullup.fasm
fasm2frames --part "$part" --db-root "$db" build/room-pullup.fasm > build/room.frames
xc7frames2bit --part_file "$db/$part/part.yaml" --part_name "$part" \
    --frm_file build/room.frames --output_file "build/$2.bit"
