#!/usr/bin/env bash
set -euo pipefail
origin=$(cd "$(dirname "$0")" && pwd)
mode=demo
firmware_only=false
practice=false
color=false
hud=false
hd=false
quality=false
quality_fast=false
quality_plus=false
texture_detail=false
quality_384=false
wall_fast=false
fast_clear=false
direct_view=false
wall_hw=false
wide_width=384
host_audio=false
mouse_look=false
strafe=false
wl1_dir=
while (($#)); do
    case "$1" in
        --host-audio) host_audio=true; shift ;;
        --mouse-look) mouse_look=true; shift ;;
        --strafe) strafe=true; shift ;;
        --hd) hd=true; shift ;;
        --quality) quality=true; shift ;;
        --quality-416-fast|--quality-448-fast|--quality-448-clear|--quality-448-direct|--quality-480-direct|--quality-512-direct|--quality-544-direct|--quality-576-direct|--quality-512-hwwall|--quality-544-hwwall|--quality-576-hwwall|--quality-640-hwwall|--quality-720-hwwall)
            wide_width=${1#--quality-}; wide_width=${wide_width%%-*}
            fast_clear=false; direct_view=false; wall_hw=false
            if [[ $1 == *-clear || $1 == *-direct ]]; then fast_clear=true; fi
            if [[ $1 == *-direct ]]; then direct_view=true; fi
            if [[ $1 == *-hwwall ]]; then wall_hw=true; direct_view=true; fast_clear=true; fi
            quality=true; quality_fast=true; quality_plus=true; texture_detail=true; quality_384=true; wall_fast=true; shift ;;
        --quality-384-fast) quality=true; quality_fast=true; quality_plus=true; texture_detail=true; quality_384=true; wall_fast=true; shift ;;
        --quality-384) quality=true; quality_fast=true; quality_plus=true; texture_detail=true; quality_384=true; shift ;;
        --quality-detail) quality=true; quality_fast=true; quality_plus=true; texture_detail=true; shift ;;
        --quality-plus) quality=true; quality_fast=true; quality_plus=true; shift ;;
        --quality-fast) quality=true; quality_fast=true; shift ;;
        --hud) hud=true; shift ;;
        --color) color=true; shift ;;
        --practice) practice=true; shift ;;
        --firmware-only) firmware_only=true; shift ;;
        --wl1) wl1_dir=$(cd "${2:?Usage: --wl1 DIRECTORY}" && pwd); mode=wl1; shift 2 ;;
        *) echo "Usage: $0 [--wl1 DIRECTORY] [--color] [--hud] [--hd | --quality | --quality-fast | --quality-plus | --quality-detail | --quality-384 | --quality-384-fast | --quality-416-fast | --quality-448-fast | --quality-448-clear | --quality-{448,480,512,544,576}-direct | --quality-{512,544,576,640,720}-hwwall] [--host-audio] [--mouse-look] [--strafe] [--practice] [--firmware-only]" >&2; exit 2 ;;
    esac
done
if $strafe && ! $mouse_look; then
    printf "%s
" "--strafe requires --mouse-look" >&2
    exit 2
fi
cd "$origin"
if { $practice || $color || $hud || $host_audio; } && [[ $mode != wl1 ]]; then
    echo '--practice, --color, --hud and --host-audio require --wl1 DIRECTORY' >&2
    exit 2
fi
if $hd && $quality; then
    echo "Choose either --hd or --quality" >&2
    exit 2
fi
if { $hd || $quality; } && { [[ $mode != wl1 ]] || ! $hud; }; then
    echo "--hd and --quality require --wl1 DIRECTORY and --hud" >&2
    exit 2
fi
if $quality_plus && ! $color; then
    echo "--quality-plus requires --color" >&2
    exit 2
fi
if [[ $mode == wl1 ]]; then
    out=build/wl1
    if $color; then out+=-color; fi
    if $practice; then out+=-practice; fi
    if $hud; then out+=-hud; fi
    if $host_audio; then out+=-audio; fi
    if $hd; then out+=-hd; fi
    if $quality; then out+=-quality; fi
    if $wall_fast; then out+=-$wide_width-fast; elif $quality_384; then out+=-384; elif $texture_detail; then out+=-detail; elif $quality_plus; then out+=-plus; elif $quality_fast; then out+=-fast; fi
else
    out=.
fi
if $wall_hw; then out+=-hwwall; elif $direct_view; then out+=-direct; elif $fast_clear; then out+=-clear; fi
if $mouse_look; then
    if [[ $mode == demo ]]; then out=build/demo; fi
    out+=-mouse-look
    if $strafe; then out+=-strafe; fi
fi
mkdir -p "$out/build/generated"
cd "$out"
if [[ $mode == wl1 ]]; then
    python3 -I "$origin/import_wl1.py" "$wl1_dir" build/generated
fi
source_dir=$origin/build/upstream
revision=95ae44a52340b332d03476ad12b3203f17729949
mkdir -p build
if [[ ! -d "$source_dir/.git" ]]; then
    git init -q "$source_dir"
fi
if ! git -C "$source_dir" rev-parse --verify HEAD >/dev/null 2>&1; then
    git -C "$source_dir" fetch -q --depth 1 https://github.com/pbrook/ewolf3d "$revision"
    git -C "$source_dir" checkout -q --detach FETCH_HEAD
fi
if [[ "$(git -C "$source_dir" rev-parse HEAD)" != "$revision" ]]; then
    echo 'Unexpected ewolf3d checkout revision' >&2
    exit 1
fi
rm -f build/firmware.{elf,bin,hex,map}
src=build/generated
mkdir -p "$src"
cp "$source_dir"/*.[ch] "$src/"
python3 "$origin/adapt_engine.py" "$src" "$mode" "$color" "$host_audio" "$texture_detail"
view_flags=()
if $hd; then view_flags=(-DNEXYS_VIEW_WIDTH=256); fi
if $quality_384; then view_flags=(-DNEXYS_VIEW_WIDTH="$wide_width"); elif $quality; then view_flags=(-DNEXYS_VIEW_WIDTH=320); fi
"${CC:-cc}" "${view_flags[@]}" -I"$src" "$src/build_tables.c" -lm -o build/build_tables
build/build_tables > "$src/tables.c"
flags=()
ram_tail_bytes=0
ram_bits=17
ram_bytes=131072
if [[ $mode == demo ]]; then
    python3 "$origin/generate_assets.py" "$src"
    assets=("$src/assets.c")
    bit_name=nexys4ddr_ewolf
else
    (
        cd "$src"
        hostcc() { "${CC:-cc}" -DHOST -std=gnu11 -Wno-implicit-function-declaration "$@" -lm; }
        hostcc build_mapheaders.c -o build_mapheaders
        ./build_mapheaders > mapheaders.c
        hostcc build_mapdata.c mapheaders.c -o build_mapdata
        ./build_mapdata > mapdata.c
        if $color; then
            hostcc -I. "$origin/build_wl1_color.c" -o build_pal4bit
        else
            hostcc build_pal4bit.c -o build_pal4bit
        fi
        ./build_pal4bit > pal4bit.c
        hostcc build_walls.c pagemap.c pal4bit.c -o build_walls
        ./build_walls > walls.c
        if [[ $wide_width -ge 448 ]]; then
            wall_pack_flags=()
            if [[ $wide_width == 576 ]]; then wall_pack_flags+=(--compact); fi
            python3 -I "$origin/pack_wall_columns.py" walls.c "${wall_pack_flags[@]}" > walls-packed.c
            mv walls-packed.c walls.c
        fi
        hostcc build_sprites.c pagemap.c pal4bit.c -o build_sprites
        ./build_sprites > sprites.c
        if (( wide_width >= 640 )); then
            # Relocate only sprite data (the CPU still uses the ordinary pointers).
            python3 -I -c 'from pathlib import Path; p=Path("sprites.c"); p.write_text(p.read_text().replace("ROMAREA", "__attribute__((section(\".sprite_rom\")))"))'
        fi
    )
    assets=("$src"/{mapdata,pagemap,pal4bit,walls,sprites}.c)
    if ! $color; then
        python3 "$origin/import_wl1.py" --palette "$src"
        assets+=("$src/wl1_platform.c")
    fi
    flags=(-DNEXYS_WL1)
    ram_bits=19
    ram_bytes=360448
    bit_name=nexys4ddr_ewolf_wl1
    if $color; then bit_name+=_color; fi
fi
if $practice; then
    flags+=(-DNEXYS_PRACTICE)
    bit_name+=_practice
fi
if $hud; then
    python3 -I "$origin/build_hud.py" "$wl1_dir" "$src"
    assets+=("$origin/hud.c" "$src/hud_assets.c")
    flags+=(-DNEXYS_HUD)
    bit_name+=_hud
fi
if $host_audio; then
    flags+=(-DNEXYS_HOST_AUDIO)
    bit_name+=_audio
fi
if $hd; then
    ram_bytes=376832
    bit_name+=_hd
fi
if $quality; then
    ram_bytes=393216
    flags+=(-DNEXYS_RENDER_PROFILE)
    bit_name+=_quality
fi
if $quality_fast; then
    flags+=(-DNEXYS_INDEXED_VIEW)
    if $quality_plus; then
        flags+=(-DNEXYS_QUALITY_PLUS)
        if $quality_384; then
            ram_bytes=409600
            if $direct_view; then
                ram_bytes=360448
                # The block mapper groups this RAM in 8 KiB steps. Pack the
                # wall dictionary indices to meet the linker stack guard at 344 KiB.
                if [[ $wide_width == 576 ]]; then
                    ram_bytes=352256
                    if $wall_hw; then ram_tail_bytes=8192; fi
                    flags+=(-DNEXYS_WALL_DICT12)
                fi
                if (( wide_width >= 640 )); then ram_bytes=237568; fi
                flags+=(-DNEXYS_DIRECT_VIEW)
            fi
            if [[ $wide_width -ge 448 ]]; then flags+=(-DNEXYS_WALL_DICT); fi
            bit_name+=_$wide_width
            if $fast_clear; then flags+=(-DNEXYS_FAST_CLEAR); fi
            if $wall_fast; then
                flags+=(-DNEXYS_WALL_FAST)
                bit_name+=_fast
            fi
        elif $texture_detail; then bit_name+=_detail; else bit_name+=_plus; fi
    else
        bit_name+=_fast
    fi
fi
if $wall_hw; then bit_name+=_hwwall; flags+=(-DNEXYS_WALL_HW); elif $direct_view; then bit_name+=_direct; elif $fast_clear; then bit_name+=_clear; fi
if $mouse_look; then
    flags+=(-DNEXYS_MOUSE_LOOK)
    bit_name+=_mouse_look
    if $strafe; then
        flags+=(-DNEXYS_STRAFE)
        bit_name+=_strafe
    fi
fi
target_flags=(--target=riscv32-unknown-elf -march=rv32im -mabi=ilp32
    -mno-relax -msmall-data-limit=0 -ffunction-sections -fdata-sections
    -ffreestanding -std=gnu11 -DLUMINARY -DNEXYS "${flags[@]}" "${view_flags[@]}"
    -Wno-deprecated-non-prototype -Wno-implicit-function-declaration
    -I"$origin/include" -I"$origin" -I"$src")
renderer=$src/wl_draw.c
if $wall_fast; then
    renderer=build/wl_draw.o
    "${CLANG:-clang}" "${target_flags[@]}" -O2 -c "$src/wl_draw.c" -o "$renderer"
fi
"${CLANG:-clang}" "${target_flags[@]}" -Oz -nostdlib "--ld-path=${LD_LLD:-ld.lld}" \
    -Wl,--gc-sections,--defsym=nexys_ram_bytes="$ram_bytes",-T,"$origin/firmware.ld",-Map,build/firmware.map \
    "$origin/start.S" "$origin/platform.c" "${assets[@]}" \
    "$src"/{tables,fixed_math,objs,id_ca,id_vh,id_us,wl_act1,wl_act2,wl_act3,wl_agent,wl_game,wl_inter,wl_main,wl_play,wl_state,vi_comm}.c "$renderer" \
    -o build/firmware.elf
sprite_banks=0
if (( wide_width >= 640 )); then
    "${LLVM_OBJCOPY:-llvm-objcopy}" --dump-section .sprite_rom=build/sprites.bin build/firmware.elf
    sprite_banks=$(python3 -I "$origin/split_sprite_rom.py" build/sprites.bin)
fi
"${LLVM_OBJCOPY:-llvm-objcopy}" -R .sprite_rom -O binary build/firmware.elf build/firmware.bin
python3 - "$ram_bytes" "$ram_tail_bytes" <<'PY'
import sys
from pathlib import Path
firmware = Path('build/firmware.bin').read_bytes()
firmware += bytes((-len(firmware)) % 4)
ram_bytes, tail_bytes = map(int, sys.argv[1:])
if len(firmware) > ram_bytes - tail_bytes:
    raise SystemExit('Initialized firmware exceeds the BRAM region')
Path('build/firmware.hex').write_text(''.join(
    f'{int.from_bytes(firmware[i:i+4], "little"):08x}\n'
    for i in range(0, len(firmware), 4)
))
PY
if ! $firmware_only; then
    indexed_view=0
    if [[ $wide_width == 720 ]]; then indexed_view=13;
    elif $direct_view; then indexed_view=$((6 + (wide_width - 448) / 32));
    elif $quality_384; then indexed_view=$((3 + (wide_width - 384) / 32)); elif $quality_plus; then indexed_view=2; elif $quality_fast; then indexed_view=1; fi
    hw=0; if $wall_hw; then hw=1; fi
    "$origin/../synthesize.sh" "$ram_bits" "$bit_name" "$ram_bytes" "$indexed_view" "$hw" "$ram_tail_bytes" "$sprite_banks"
fi
