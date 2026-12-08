#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
: "${OPENXC7_ROOT:?Set OPENXC7_ROOT to the extracted openXC7 directory}"
export PATH="$OPENXC7_ROOT/bin:$PATH"

mkdir -p build
"${CLANG:-clang}" --target=riscv32-unknown-elf -march=rv32im -mabi=ilp32 \
    -mno-relax -msmall-data-limit=0 -O2 -ffreestanding -nostdlib \
    "--ld-path=${LD_LLD:-ld.lld}" -Wl,-T,firmware.ld start.S room.c -o build/firmware.elf
"${LLVM_OBJCOPY:-llvm-objcopy}" -O binary build/firmware.elf build/firmware.bin
python3 - <<'PY'
from pathlib import Path
firmware = Path("build/firmware.bin").read_bytes().ljust(16384, b"\x00")
Path("build/firmware.hex").write_text("".join(
    f"{int.from_bytes(firmware[i:i+4], 'little'):08x}\n"
    for i in range(0, len(firmware), 4)
))
PY
if [[ ${1:-} == --firmware-only ]]; then
    exit 0
fi
"$(dirname "$0")/synthesize.sh" 14 nexys4ddr_room
