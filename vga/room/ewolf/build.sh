#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
source_dir=build/upstream
revision=95ae44a52340b332d03476ad12b3203f17729949
mkdir -p build
if [[ ! -d "$source_dir/.git" ]]; then
    git init -q "$source_dir"
    git -C "$source_dir" fetch -q --depth 1 https://github.com/pbrook/ewolf3d "$revision"
    git -C "$source_dir" checkout -q --detach FETCH_HEAD
fi
if [[ "$(git -C "$source_dir" rev-parse HEAD)" != "$revision" ]]; then
    echo 'Unexpected ewolf3d checkout revision' >&2
    exit 1
fi
mkdir -p build/generated
cp "$source_dir"/*.[ch] build/generated/
cc -Ibuild/generated build/generated/build_tables.c -lm -o build/build_tables
build/build_tables > build/generated/tables.c
python3 generate_assets.py build/generated
src=build/generated
"${CLANG:-clang}" --target=riscv32-unknown-elf -march=rv32im -mabi=ilp32 \
    -mno-relax -msmall-data-limit=0 -Oz -ffunction-sections -fdata-sections \
    -ffreestanding -nostdlib -std=gnu11 -DLUMINARY -DNEXYS \
    -Wno-deprecated-non-prototype -Wno-implicit-function-declaration \
    -Iinclude -I"$src" "--ld-path=${LD_LLD:-ld.lld}" \
    -Wl,--gc-sections,-T,firmware.ld,-Map,build/firmware.map \
    start.S platform.c "$src"/{tables,assets,fixed_math,objs,id_ca,id_vh,id_us,wl_act1,wl_act2,wl_act3,wl_agent,wl_game,wl_inter,wl_main,wl_play,wl_state,vi_comm,wl_draw}.c \
    -o build/firmware.elf
"${LLVM_OBJCOPY:-llvm-objcopy}" -O binary build/firmware.elf build/firmware.bin

python3 - <<'PY'
from pathlib import Path
firmware = Path("build/firmware.bin").read_bytes()
firmware += bytes((-len(firmware)) % 4)
Path("build/firmware.hex").write_text("".join(
    f"{int.from_bytes(firmware[i:i+4], 'little'):08x}\n"
    for i in range(0, len(firmware), 4)
))
PY
if [[ ${1:-} != --firmware-only ]]; then
    ../synthesize.sh 17 nexys4ddr_ewolf
fi
