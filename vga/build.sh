#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
: "${OPENXC7_ROOT:?Set OPENXC7_ROOT to the extracted openXC7 directory}"
export PATH="$OPENXC7_ROOT/bin:$PATH"

part=xc7a100tcsg324-1
db="$OPENXC7_ROOT/share/nextpnr/external/prjxray-db/artix7"
mkdir -p build
yosys -Q -l build/synth.log -p 'read_verilog -sv top.v; synth_xilinx -arch xc7 -top top; write_json build/vga.json'
nextpnr-xilinx --device "$part" --freq 100 --json build/vga.json \
    -o xdc=nexys4ddr.xdc -o fasm=build/vga.fasm --report build/report.json
fasm2frames --part "$part" --db-root "$db" build/vga.fasm > build/vga.frames
xc7frames2bit --part_file "$db/$part/part.yaml" --part_name "$part" \
    --frm_file build/vga.frames --output_file build/nexys4ddr_vga.bit
