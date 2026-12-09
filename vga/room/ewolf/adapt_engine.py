from pathlib import Path
import sys

path = Path(sys.argv[1])
mode = sys.argv[2]
color = sys.argv[3] == "true"
host_audio = sys.argv[4] == "true"
texture_detail = len(sys.argv) > 5 and sys.argv[5] == "true"


def replace_once(file, before, after):
    source = file.read_text()
    if source.count(before) != 1:
        raise SystemExit(f"Unexpected engine patch target in {file.name}")
    file.write_text(source.replace(before, after))


# Share dimensions between the renderer and host-generated angle table.
header = path / "wl_def.h"
replace_once(header, "#define vwidth 128\n#define vpitch 64\n#define vheight 64",
    "#ifndef NEXYS_VIEW_WIDTH\n#define NEXYS_VIEW_WIDTH 128\n#endif\n"
    "#define vwidth NEXYS_VIEW_WIDTH\n#define vpitch (vwidth / 2)\n#define vheight (vwidth / 2)")
for before, after in (("#define MAXVIEWWIDTH 128", "#define MAXVIEWWIDTH NEXYS_VIEW_WIDTH"),
                      ("#define viewwidth 128", "#define viewwidth vwidth"),
                      ("#define sviewheight 64", "#define sviewheight vheight")):
    replace_once(header, before, after)
if texture_detail:
    replace_once(header, "#define WALLCBLOCK\t\t16", "#define WALLCBLOCK\t\t64")
tables = path / "build_tables.c"
for before, after in (
    ("pa[128]", "pa[MAXVIEWWIDTH]"),
    ("halfview = 64;", "halfview = MAXVIEWWIDTH / 2;"),
    ('\tif (MAXVIEWWIDTH != 128)\n\t  printf("#error MAXVIEWWIDTH %d, expected 128\\n", MAXVIEWWIDTH);\n', ''),
    ("VIEWGLOBAL/128/facedist", "VIEWGLOBAL/MAXVIEWWIDTH/facedist"),
    ("pixelangle[128]", "pixelangle[MAXVIEWWIDTH]"),
    ("i < 128;", "i < MAXVIEWWIDTH;"),
):
    replace_once(tables, before, after)

if host_audio:
    replace_once(path / "sd_comm.h",
        "#define SD_PlaySound(n) do {} while (0)\n#define PlaySoundLocGlobal(s, id, gx, gy)",
        "void nexys_sound(unsigned sound);\n"
        "void nexys_sound_at(unsigned sound, fixed x, fixed y);\n"
        "#define SD_PlaySound(n) nexys_sound(n)\n"
        "#define PlaySoundLocGlobal(s, id, gx, gy) nexys_sound_at(s, gx, gy)")
    # The embedded build has no area1 variable at this location; use the
    # same distance check as other positional sounds instead.
    replace_once(path / "wl_act1.c", "#ifdef ENABLE_AUDIO\n\t\tif (getareabyplayer(area1))",
        "#if defined(ENABLE_AUDIO) || defined(NEXYS_HOST_AUDIO)\n\t\tif (1)")

if color:
    walls = path / "build_walls.c"
    source = walls.read_text()
    # Choose four frequent colors per block without treating palette index as brightness.
    start = source.index("\t    if (bestpos < 15)")
    end = source.index("\n\t}", start)
    source = source[:start] + source[end:]
    source = source.replace('byte data[16];', 'unsigned data[16];')
    source = source.replace('bestmatch = 16;', 'bestmatch = 3 * 63 * 63 + 1;')
    source = source.replace('abs(p[j] - val[n])', 'nexys_color_distance[p[j]][val[n]]')
    walls.write_text(source.replace('#include "wl_def.h"',
        '#include "wl_def.h"\nextern const unsigned short nexys_color_distance[16][16];'))
    cache = path / "id_ca.c"
    source = cache.read_text()
    for n, index in enumerate(('src[0] >> 4', 'src[0] & 0x0f', 'src[1] >> 4', 'src[1] & 0x0f')):
        before = f'pal[{n}] = 0x1f - ({index});'
        if source.count(before) != 1:
            raise SystemExit(f'Unexpected wall decoder: {before}')
        source = source.replace(before, f'''#ifdef NEXYS_WALL_FAST
        pal[{n}] = {index};
#else
        pal[{n}] = nexys_wall_colors[{index}];
#endif''')
    # Select a deduplicated column once per 64 texels; the inner decoder is unchanged.
    a = '    y = WallChunks[pagenum] * (64 * 64 / 4 + WALLCBLOCK * 2);'
    b = '    for (x = 0; x < WALLCBLOCK; x++) {'
    if source.count(a) != 1 or source.count(b) != 1:
        raise SystemExit('Unexpected wall dictionary anchors')
    source = source.replace(a, '#ifndef NEXYS_WALL_DICT\n\t' + a)
    source = source.replace(b, '#endif\n\t' + b + '\n#ifdef NEXYS_WALL_DICT\n'
        '#ifdef NEXYS_WALL_DICT12\n'
        '            extern const byte WallColumnIds[];\n'
        '            unsigned column = WallChunks[pagenum] * 64 + x;\n'
        '            const byte *pair = WallColumnIds + (column / 2) * 3;\n'
        '            unsigned id = (column & 1) ? (pair[1] >> 4) | (pair[2] << 4)\n'
        '                                      : pair[0] | ((pair[1] & 15) << 8);\n'
        '            src = WallData + id * 18;\n'
        '#else\n'
        '            extern const unsigned short WallColumnIds[];\n'
        '            src = WallData + WallColumnIds[WallChunks[pagenum] * 64 + x] * 18;\n'
        '#endif\n#endif')
    cache.write_text(source.replace('#include "wl_def.h"',
        '#include "wl_def.h"\nextern const byte nexys_wall_colors[16];'))

# Prepare the shared bare-metal platform hooks before mode-specific changes.
header = path / "id_heads.h"
header.write_text(header.read_text().replace(
    "defined(LUMINARY) && !defined(DEBUG)", "defined(LUMINARY) && !defined(DEBUG) && !defined(NEXYS)"))
main = path / "wl_main.c"
main.write_text(main.read_text().replace("#ifdef LUMINARY", "#if defined(LUMINARY) && !defined(NEXYS)"))
math_source = (path / "misc.c").read_text().split("myshort atan2fix(", 1)[1]
(path / "fixed_math.c").write_text('#include "wl_def.h"\nmyshort atan2fix(' + math_source)

draw = path / "wl_draw.c"
source = draw.read_text().replace(
    "sprite = PM_GetSpritePage(shapenum);",
    "sprite = PM_GetSpritePage(shapenum);\n\tif (!sprite) return;"
)
if mode == "demo":
    source = source.replace("Ceiling[gamestate_episode*10+mapon]", "0x1f").replace(
        "floor = 0x19", "floor = 0x1e"
    ).replace("\tDrawPlayerWeapon();", "\t/* The platform draws a reticle instead. */")
    source = source.replace(
        "if (!obj->viewheight)\n\t\t\t\tcontinue;",
        "if (!obj->viewheight) {\n\t\t\t\tobj->flags &= ~FL_VISABLE;\n\t\t\t\tcontinue;\n\t\t\t}"
    )
clear = ('\tVL_Bar(xoffset, yoffset, viewwidth, sviewheight / 2, ceiling);\n'
         '\tVL_Bar(xoffset, yoffset + sviewheight / 2, viewwidth, sviewheight / 2, floor);')
if source.count(clear) != 1:
    raise SystemExit('Unexpected viewport clear target')
source = source.replace(clear, '#ifdef NEXYS_FAST_CLEAR\n'
    '    extern void nexys_clear_view(unsigned, unsigned);\n'
    '    nexys_clear_view(ceiling, floor);\n#else\n' + clear + '\n#endif')
for anchor, probe in (
    ('/* clear out the traced array */', '''extern uint32_t nexys_render_clock(void);
    extern void nexys_render_profile(uint32_t, uint32_t, uint32_t);
    uint32_t draw_start = nexys_render_clock();'''),
    ('\tWallRefresh();', 'uint32_t walls_start = nexys_render_clock();'),
    ('/* draw all the scaled images */', 'uint32_t sprites_start = nexys_render_clock();'),
    ('/* show screen and time last cycle */', '''nexys_render_profile(walls_start - draw_start, sprites_start - walls_start,
        nexys_render_clock() - sprites_start);'''),
):
    if source.count(anchor) != 1:
        raise SystemExit(f'Unexpected render profiling anchor: {anchor}')
    source = source.replace(anchor, '#ifdef NEXYS_RENDER_PROFILE\n    ' + probe + '\n#endif\n' + anchor)
# The fast wall cache already contains display indices, not VGA DAC indices.
# ScaledDraw4 (sprite drawing) remains unchanged.
for expression in ('pal4bit[gfx[frac >> 16]]',):
    start = source.index('static void ScaledDraw(')
    end = source.index('static void ScaleLine(', start)
    draw_wall = source[start:end]
    if draw_wall.count(expression) != 2:
        raise SystemExit('Unexpected wall sampling targets in wl_draw.c')
    source = (source[:start] + '#ifdef NEXYS_WALL_FAST\n' +
              draw_wall.replace(expression, 'gfx[frac >> 16]') + '#else\n' +
              draw_wall + '#endif\n' + source[end:])
a = 'static void ScaledDraw(byte *gfx, myint count, byte *vid, int x,\n'
b = '#ifdef EMBEDDED\n    vid += x >> 1;'
start = source.index(a)
end = source.index('#else\n' + a, start)
fast = source[start:end]
if fast.count(b) != 1:
    raise SystemExit('Unexpected fast wall renderer')
fast = fast.replace(b, '#if defined(NEXYS_WALL_HW)\n'
    '    extern void nexys_wall_column(const byte *, unsigned, const byte *, unsigned, unsigned, unsigned);\n'
    '    nexys_wall_column(gfx, count, vid, x, frac, delta);\n'
    '#elif defined(EMBEDDED)\n    vid += x >> 1;')
source = source[:start] + fast + source[end:]
anchor = '\tWallRefresh();'
if source.count(anchor) != 1:
    raise SystemExit('Unexpected wall completion anchor')
source = source.replace(anchor, anchor + '\n#ifdef NEXYS_WALL_HW\n'
    '    extern void nexys_wall_fence(void);\n    nexys_wall_fence();\n#endif')
draw.write_text(source)
replace_once(path / "vi_comm.h", "extern byte framebuffer[];\n#define gfxbuf4 framebuffer",
    "#ifdef NEXYS_DIRECT_VIEW\n#define gfxbuf4 ((byte *)0x10000000u)\n#else\n"
    "extern byte framebuffer[];\n#define gfxbuf4 framebuffer\n#endif")

agent = path / "wl_agent.c"
source = agent.read_text()
anchor = '\tthrustspeed = 0;'
if source.count(anchor) != 1:
    raise SystemExit('Unexpected movement patch target in wl_agent.c')
source = source.replace(anchor, '#ifdef NEXYS_MOUSE_LOOK\n'
    '\textern int nexys_read_mouse(void);\n'
    '\tint mouse = nexys_read_mouse();\n'
    '\tif (!controlx && !gamestate.victoryflag && !buttonstate[bt_strafe])\n'
    '\t\tanglefrac += mouse;\n'
    '#endif\n' + anchor)
anchor = '// forward/backwards move'
if source.count(anchor) != 1:
    raise SystemExit('Unexpected forward movement patch target in wl_agent.c')
source = source.replace(anchor, '''
#ifdef NEXYS_STRAFE
    extern unsigned nexys_read_strafe(void);
    unsigned strafe = nexys_read_strafe();
    if (!gamestate.victoryflag && (strafe == 1 || strafe == 2)) {
        angle = ob->angle + (strafe == 1 ? ANGLES/4 : 3*ANGLES/4);
        if (angle >= ANGLES) angle -= ANGLES;
        Thrust(angle, 35L*tics*MOVESCALE); // Match BASEMOVE in wl_play.c.
    }
#endif
// forward/backwards move''')
for anchor, replacement in (
    ("\tgamestate.ammo--;", "#ifndef NEXYS_PRACTICE\n\tgamestate.ammo--;\n#endif"),
    ("\tLastAttacker = attacker;", "#ifdef NEXYS_PRACTICE\n\t(void)points;\n\t(void)attacker;\n\treturn;\n#endif\n\tLastAttacker = attacker;"),
):
    if source.count(anchor) != 1:
        raise SystemExit(f"Unexpected practice-mode patch target: {anchor!r}")
    source = source.replace(anchor, replacement)
agent.write_text(source)

if mode == "demo":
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
