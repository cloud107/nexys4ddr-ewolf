"""Generate original map and original wall and character art for the embedded engine."""
from pathlib import Path
import sys

path = Path(sys.argv[1])

levels = (
    (
        "###############",
        "#.....#.......#",
        "#.a...#.g.....#",
        "#.p...V......X#",
        "#.....#.......#",
        "#..##.#..##...#",
        "#..##.#..##.g.#",
        "#.....#...m...#",
        "#.....#.......#",
        "###############",
    ),
    (
        "%%%%%%%%%%%%%%%",
        "%p....%.......%",
        "%..a..%.....g.%",
        "%.....V.......%",
        "%%%%%%%..%%%..%",
        "%....g...%....%",
        "%....%...V...X%",
        "%....%%%%%....%",
        "%..m..........%",
        "%%%%%%%%%%%%%%%",
    ),
    (
        "+++++++++++++++",
        "+p....+.......+",
        "+..a..V..g....+",
        "+.....+.......+",
        "+..++++++H+++++",
        "+..+......+...+",
        "+..V..g...V..X+",
        "+..+....m.+...+",
        "+..+..g...+...+",
        "+++++++++++++++",
    ),
)
wall_codes = {"#": 1, "%": 2, "+": 3, "X": 21, "V": 90, "H": 91}
objects = {"p": 20, "g": 108, "a": 49, "m": 48}


def pack_map(layout, plane):
    values = []
    for y in range(64):
        for x in range(64):
            cell = layout[y][x] if y < len(layout) and x < len(layout[0]) else "#"
            values.append(objects.get(cell, 16) if plane else wall_codes.get(cell, 107))
    # Precompiled input for ewolf3d: Carmack-length, then RLEW words.
    words = [8192]
    since = 0
    while since < len(values):
        end = since + 1
        while end < len(values) and values[end] == values[since]:
            end += 1
        if end - since >= 4:
            words.extend([0xabcd, end - since, values[since]])
        else:
            words.extend(values[since:end])
        since = end
    return [len(words) * 2 & 255, len(words) * 2 >> 8] + [
        byte for word in words for byte in (word & 255, word >> 8)
    ]


def asset(name, data):
    return f"static const byte {name}[] = {{{','.join(map(str, data))}}};\n"


def encode_sprite(pixels):
    """Encode transparent vertical runs as ewolf3d sprite posts."""
    pixels = list(pixels)
    left = min(x for x, _, _ in pixels)
    right = max(x for x, _, _ in pixels)
    lookup = {(x, y): value for x, y, value in pixels}
    columns = []
    for x in range(left, right + 1):
        y = 0
        column = []
        while y < 64:
            if (x, y) not in lookup:
                y += 1
                continue
            start = y
            run = []
            while (x, y) in lookup:
                run.append(lookup[x, y])
                y += 1
            column.extend((len(run), start, 0))
            if len(run) & 1:
                run.append(0)
            column.extend((run[i] << 4) | run[i + 1] for i in range(0, len(run), 2))
        columns.append(column)
    header_bytes = 2 + ((len(columns) + 1) * 12 + 7) // 8
    offsets = [header_bytes]
    for column in columns:
        offsets.append(offsets[-1] + len(column))
    offset_bits = sum(value << (12 * i) for i, value in enumerate(offsets))
    return [left, right, *offset_bits.to_bytes(header_bytes - 2, "little"),
            *(byte for column in columns for byte in column)]


def sentry(crouch=0, hurt=False):
    # Original guard silhouette in a 64x64 cell. Zero is transparent.
    pixels = {}

    def rect(x0, y0, x1, y1, tone, shade=None):
        for y in range(y0, y1):
            for x in range(x0, x1):
                color = shade if shade is not None and x < x0 + 2 else tone
                scaled_y = 62 - (62 - y) * (64 - crouch) // 64
                pixels[x, scaled_y] = color

    rect(25, 8, 39, 20, 11, 8)
    rect(24, 7, 40, 12, 6, 4)
    rect(27, 5, 37, 9, 7)
    rect(28, 13, 30, 15, 3)
    rect(34, 13, 36, 15, 3)
    rect(29, 19, 35, 23, 9)
    rect(20, 23, 44, 40, 12 if hurt else 7, 5)
    rect(22, 22, 42, 25, 9)
    rect(17, 25, 23, 39, 7, 5)
    rect(41, 25, 47, 39, 7, 5)
    rect(17, 38, 22, 43, 11, 8)
    rect(42, 38, 47, 43, 11, 8)
    rect(22, 37, 42, 41, 3)
    rect(30, 37, 34, 41, 12)
    rect(23, 41, 30, 58, 6, 4)
    rect(34, 41, 41, 58, 6, 4)
    rect(21, 56, 30, 62, 3, 2)
    rect(34, 56, 43, 62, 3, 2)
    return encode_sprite((x, y, color) for (x, y), color in pixels.items())


def floor_sprite(ammo=False):
    if ammo:
        pixels = [(x, y, 13 if y < 55 else 8) for x in range(29, 35) for y in range(52, 62)]
    else:
        pixels = [(x, y, 11 if x > 42 else 5 + ((x + y) & 1))
                  for x in range(14, 49) for y in range(54, 62)
                  if not (x in (14, 48) and y in (54, 61))]
    return encode_sprite(pixels)


# Source RGB332 palette. Walls store four palette indices per column group.
palette = (0x25, 0x49, 0x24, 0x44, 0x84, 0xad, 0x4d, 0x52,
           0x77, 0xda, 0x2e, 0x6e, 0xb7, 0xf4, 0x5d, 0xff)


def texture(material):
    shades = {
        "brick": (2, 3, 4, 5), "stone": (2, 6, 11, 12),
        "panel": (10, 7, 8, 12), "door": (10, 11, 12, 13),
        "exit": (10, 11, 14, 15), "exit_on": (10, 7, 14, 15),
    }[material]

    def texel(x, y):
        grit = ((x * 23) ^ (y * 47) ^ (x * y * 11)) & 31
        if material in ("brick", "stone"):
            height, width = (16, 32) if material == "brick" else (32, 32)
            u = (x + (y // height % 2) * 16) % width
            v = y % height
            if u == 0 or v == 0:
                return 0
            if u == 1 or v == 1:
                return 3
            return 1 if u == width - 1 or v == height - 1 or grit < 5 else 2
        if material == "panel":
            u, v = x % 32, y % 32
            if u in (0, 31) or v in (0, 31):
                return 0
            if u in (3, 28) and v in (3, 28):
                return 3
            return 1 if v >= 28 or grit < 4 else 2
        if material.startswith("exit") and 13 <= x < 51 and 13 <= y < 28:
            # Repeating emergency chevrons on the green sign.
            return 3 if (x + abs(20 - y)) % 12 < 3 else 2
        if x in range(27, 38) and y in range(35, 40):
            return 3
        if x < 3 or x >= 61 or y % 16 < 2:
            return 0
        return 2 if y % 16 == 2 or grit > 28 else 1

    packed = []
    for block in range(16):
        packed.extend((shades[0] * 16 + shades[1], shades[2] * 16 + shades[3]))
        for part in range(64):
            byte = 0
            for subpixel in range(4):
                x, y = divmod(block * 256 + part * 4 + subpixel, 64)
                byte |= texel(x, y) << (subpixel * 2)
            packed.append(byte)
    return packed


wall = [byte for material in ("brick", "stone", "panel", "door", "exit", "exit_on")
        for byte in texture(material)]
map_assets = "".join(asset(f"plane{level}_{plane}", pack_map(layout, plane))
                     for level, layout in enumerate(levels) for plane in range(2))
plane_names = ",".join(f"plane{level}_{plane}"
                       for level in range(len(levels)) for plane in range(2))

(path / "mapheaders.c").write_text("static const word RLEWtag = 0xabcd;\n")
(path / "assets.c").write_text(
    '#include "wl_def.h"\n' +
    map_assets +
    f'const byte *const MapPlane[NUMMAPS * 2] = {{{plane_names}}};\n' +
    f'const unsigned nexys_level_count = {len(levels)};\n' +
    f'const byte nexys_palette[16] = {{{",".join(map(str, palette))}}};\n' +
    'const myint PMSpriteStart = 128, PMSoundStart = 128;\n' +
    'pool_id PageAddr[128];\n'
    'const byte WallChunks[128] = {[2 ... 3] = 1, [4 ... 5] = 2, '
    '[40 ... 41] = 4, [42 ... 43] = 5, [120 ... 127] = 3};\n' +
    f'const byte WallData[] = {{{",".join(map(str, wall))}}};\n' +
    'const byte pal4bit[256] = {' +
    ",".join(f'[{31-index}] = {index}' for index in range(16)) + '};\n' +
    asset("guard", sentry()) + asset("hurt_guard", sentry(hurt=True)) +
    asset("falling_guard", sentry(crouch=27, hurt=True)) +
    asset("fallen_guard", floor_sprite()) + asset("ammo_clip", floor_sprite(ammo=True)) +
    asset("medkit", encode_sprite((x, y, 4 if 30 <= x < 34 or 55 <= y < 58 else 15)
                                  for x in range(26, 38) for y in range(51, 62))) +
    'const byte *const SpriteChunks[SPR_TOTAL] = {\n'
    '    [SPR_GRD_S_1 ... SPR_GRD_W4_8] = guard,\n'
    '    [SPR_GRD_SHOOT1 ... SPR_GRD_SHOOT3] = guard,\n'
    '    [SPR_GRD_PAIN_1] = hurt_guard, [SPR_GRD_PAIN_2] = hurt_guard,\n'
    '    [SPR_GRD_DIE_1] = hurt_guard, [SPR_GRD_DIE_2] = falling_guard,\n'
    '    [SPR_GRD_DIE_3] = fallen_guard, [SPR_GRD_DEAD] = fallen_guard,\n'
    '    [SPR_STAT_25] = medkit, [SPR_STAT_26] = ammo_clip,\n};\n'
)
# Keep the upstream engine unchanged outside these platform hooks.
header = path / "id_heads.h"
header.write_text(header.read_text().replace(
    "defined(LUMINARY) && !defined(DEBUG)", "defined(LUMINARY) && !defined(DEBUG) && !defined(NEXYS)"))
main = path / "wl_main.c"
main.write_text(main.read_text().replace("#ifdef LUMINARY", "#if defined(LUMINARY) && !defined(NEXYS)"))
math_source = (path / "misc.c").read_text().split("myshort atan2fix(", 1)[1]
(path / "fixed_math.c").write_text('#include "wl_def.h"\nmyshort atan2fix(' + math_source)

draw = path / "wl_draw.c"
draw.write_text(draw.read_text().replace(
    "Ceiling[gamestate_episode*10+mapon]", "0x1f"
).replace("floor = 0x19", "floor = 0x1e").replace(
    "\tDrawPlayerWeapon();", "\t/* The platform draws a reticle instead. */"
).replace(
    "sprite = PM_GetSpritePage(shapenum);",
    "sprite = PM_GetSpritePage(shapenum);\n\tif (!sprite) return;"
).replace(
    "if (!obj->viewheight)\n\t\t\t\tcontinue;",
    "if (!obj->viewheight) {\n\t\t\t\tobj->flags &= ~FL_VISABLE;\n\t\t\t\tcontinue;\n\t\t\t}"
))
agent = path / "wl_agent.c"
source = agent.read_text()
begin = source.index("void GunAttack(")
end = source.index("/*", begin)
source = source[:begin] + """void GunAttack(objtype *ob)
{
    objtype *closest = NULL;
    for (objtype *candidate = obj_next(ob); candidate; candidate = obj_next(candidate)) {
        unsigned required = FL_SHOOTABLE | FL_VISABLE;
        if ((candidate->flags & required) == required &&
            abs(candidate->viewx - centerx) < shootdelta &&
            (!closest || candidate->transx < closest->transx) &&
            CheckLine(candidate))
            closest = candidate;
    }
    madenoise = true;
    if (closest) {
        int dx = abs(closest->tilex - ob->tilex);
        int dy = abs(closest->tiley - ob->tiley);
        DamageActor(closest, dx < 4 && dy < 4 ? 25 : 15);
    }
}

""" + source[end:]
agent.write_text(source)
