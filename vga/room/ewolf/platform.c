#include "wl_def.h"
#ifdef NEXYS_HUD
#include "hud.h"
#endif

static volatile uint32_t *const io = (void *)0x20000000;
static volatile uint32_t *const video = (void *)0x10000000;
enum { INPUT, CYCLES, PRESENT, SERIAL, KBD_DIAGNOSTICS, MOUSE_DELTA, STRAFE_KEYS };

unsigned nexys_read_strafe(void)
{
    return io[STRAFE_KEYS];
}

int nexys_read_mouse(void)
{
    return (int32_t)io[MOUSE_DELTA];
}
#ifndef NEXYS_DIRECT_VIEW
byte framebuffer[vpitch * vheight] __attribute__((aligned(4)));
#endif
extern const byte nexys_palette[16];

#ifdef NEXYS_FAST_CLEAR
void nexys_clear_view(unsigned ceiling, unsigned floor)
{
    typedef uint32_t packed_word __attribute__((may_alias));
    _Static_assert((vpitch * vheight / 2) % 16 == 0, "Clear requires aligned 16-byte groups");
    volatile packed_word *out = (volatile packed_word *)gfxbuf4;
    const unsigned half_words = vpitch * vheight / 8;
    for (unsigned half = 0; half < 2; ++half) {
        uint32_t fill = (uint32_t)pal4bit[half ? floor : ceiling] * 0x11111111u;
        for (unsigned i = 0; i < half_words; i += 4) {
            out[i] = fill;
            out[i + 1] = fill;
            out[i + 2] = fill;
            out[i + 3] = fill;
        }
        out += half_words;
    }
}
#endif
#ifndef NEXYS_WL1
extern const unsigned nexys_level_count;
#endif
#ifdef NEXYS_WALL_HW
static volatile uint32_t *const wall_port = (void *)0x20000100u;
void nexys_wall_column(const byte *src, unsigned count, const byte *row,
                       unsigned x, unsigned frac, unsigned step)
{
    for (unsigned i = 0; i < 16; ++i, src += 4)
        wall_port[i] = src[0] | (uint32_t)src[1] << 8 |
                       (uint32_t)src[2] << 16 | (uint32_t)src[3] << 24;
    wall_port[16] = frac;
    wall_port[17] = step;
    unsigned word = ((uintptr_t)row - 0x10000000u) / 4 + x / 8;
    wall_port[18] = word | (count << 16) | ((x & 7) << 27);
}

void nexys_wall_fence(void)
{
    (void)wall_port[18];
}
#endif
static unsigned campaign_complete;

void *memset(void *dst, int value, size_t count)
{
    byte *out = dst;
    while (count--) *out++ = value;
    return dst;
}

void *memcpy(void *dst, const void *src, size_t count)
{
    byte *out = dst;
    const byte *in = src;
    while (count--) *out++ = *in++;
    return dst;
}

int abs(int value)
{
    return value < 0 ? -value : value;
}

unsigned long long __udivdi3(unsigned long long numerator, unsigned long long denominator)
{
    if (!denominator)
        abort();
    unsigned long long remainder = 0, quotient = 0;
    for (int i = 63; i >= 0; --i) {
        remainder = (remainder << 1) | ((numerator >> i) & 1);
        if (remainder >= denominator) {
            remainder -= denominator;
            quotient |= 1ull << i;
        }
    }
    return quotient;
}

long long __divdi3(long long numerator, long long denominator)
{
    unsigned long long a = numerator, b = denominator;
    unsigned long long quotient = __udivdi3(numerator < 0 ? 0 - a : a,
                                            denominator < 0 ? 0 - b : b);
    return (numerator < 0) != (denominator < 0) ? 0 - quotient : quotient;
}

static uint32_t tick_origin, ticks;
enum { CYCLES_PER_TICK = 1428571 };

unsigned long get_TimeCount(void)
{
    uint32_t elapsed = io[CYCLES] - tick_origin;
    uint32_t elapsed_ticks = elapsed / CYCLES_PER_TICK;
    tick_origin += elapsed_ticks * CYCLES_PER_TICK;
    ticks += elapsed_ticks;
    return ticks;
}

void set_TimeCount(unsigned long value)
{
    ticks = value;
    tick_origin = io[CYCLES];
}

unsigned long sleepuntil(unsigned long deadline)
{
    unsigned long now;
    do { now = get_TimeCount(); } while (now <= deadline);
    return now;
}

time_t time(time_t *out)
{
    time_t now = io[CYCLES];
    if (out) *out = now;
    return now;
}

void VL_Startup(void) {}

void VL_WaitVBL(myint count)
{
    if (count > 0) sleepuntil(get_TimeCount() + count);
}

static void serial_puts(const char *text)
{
    while (*text) io[SERIAL] = *text++;
}

static void hex32(uint32_t value)
{
    const char digits[] = "0123456789abcdef";
    for (int shift = 28; shift >= 0; shift -= 4)
        io[SERIAL] = digits[(value >> shift) & 15];
}

#ifdef NEXYS_HOST_AUDIO
void nexys_sound(unsigned sound)
{
    const char hex[] = "0123456789abcdef";
    // A standalone ASCII record, separate from the existing frame diagnostics.
    io[SERIAL] = '!';
    io[SERIAL] = hex[(sound >> 4) & 15];
    io[SERIAL] = hex[sound & 15];
    io[SERIAL] = '\n';
}

void nexys_sound_at(unsigned sound, fixed x, fixed y)
{
    enum { range = 8 * TILEGLOBAL };
    fixed dx = x - player->x, dy = y - player->y;
    if (dx >= -range && dx <= range && dy >= -range && dy <= range)
        nexys_sound(sound);
}
#endif

#ifdef NEXYS_RENDER_PROFILE
uint32_t nexys_render_clock(void) { return io[CYCLES]; }
static uint32_t render_stages[3];
void nexys_render_profile(uint32_t clear, uint32_t walls, uint32_t sprites)
{
    render_stages[0] = clear;
    render_stages[1] = walls;
    render_stages[2] = sprites;
}
#endif

void VW_UpdateScreen(void)
{
#ifdef NEXYS_RENDER_PROFILE
    uint32_t compose_start = io[CYCLES];
#endif
    static unsigned frame_number;
    static uint32_t previous, previous_input, previous_ps2;
#ifndef NEXYS_WL1
    static unsigned previous_ammo, flash;
    if (frame_number && gamestate.ammo < previous_ammo)
        flash = 3;
    previous_ammo = gamestate.ammo;
#endif
#ifdef NEXYS_HUD
    enum { view_top = 16, screen_rows = 160 };
#else
    enum { view_top = 36, screen_rows = 200 };
#endif
#if defined(NEXYS_DIRECT_VIEW)
    _Static_assert(((vwidth >= 448 && vwidth <= 640 && vwidth % 32 == 0) || vwidth == 720) &&
                   vpitch == vwidth / 2 && vheight == vwidth / 2 &&
                   vpitch * vheight / 4 + 3200 <= (1 << (vwidth == 720 ? 16 : 15)), "Direct VGA layout mismatch");
#elif defined(NEXYS_INDEXED_VIEW)
    _Static_assert((vwidth == 320 || vwidth == 384 || vwidth == 416 || vwidth == 448) && vheight == vwidth / 2 &&
                   vpitch == vwidth / 2, "Indexed VGA layout mismatch");
    _Static_assert(sizeof(framebuffer) <= 12800 * 4 && sizeof(framebuffer) % 16 == 0,
                   "Packed viewport must fit before the HUD and support unrolled copies");
    typedef uint32_t packed_word __attribute__((may_alias));
    const packed_word *src = (const packed_word *)framebuffer;
    for (unsigned i = 0; i < sizeof(framebuffer) / 4; i += 4) {
        video[i] = src[i];
        video[i + 1] = src[i + 1];
        video[i + 2] = src[i + 2];
        video[i + 3] = src[i + 3];
    }
#elif NEXYS_VIEW_WIDTH == 320
    _Static_assert(vheight == screen_rows && vpitch == 160, "Quality viewport must fill the area above the HUD");
    uint32_t colors[256];
    for (unsigned i = 0; i < 256; ++i)
        colors[i] = (uint32_t)nexys_palette[i >> 4] | (uint32_t)nexys_palette[i & 15] << 8;
    const byte *src = framebuffer;
    for (int i = 0; i < screen_rows * 80; ++i, src += 2)
        video[i] = colors[src[0]] | colors[src[1]] << 16;
#else
    enum { view_scale = 256 / vwidth };
    for (int y = 0; y < screen_rows; ++y) {
        int source_y = (y - view_top) / view_scale;
        for (int x = 0; x < 80; ++x) {
            uint32_t packed = 0;
            if (y >= view_top && y < view_top + 128 && x >= 8 && x < 72) {
                const byte *src = framebuffer + source_y * vpitch;
#if NEXYS_VIEW_WIDTH == 256
                unsigned a = src[(x - 8) * 2], b = src[(x - 8) * 2 + 1];
                packed = (uint32_t)nexys_palette[a >> 4] |
                         (uint32_t)nexys_palette[a & 15] << 8 |
                         (uint32_t)nexys_palette[b >> 4] << 16 |
                         (uint32_t)nexys_palette[b & 15] << 24;
#else
                byte pixels = src[x - 8];
                packed = nexys_palette[pixels >> 4] * 0x0101u |
                         nexys_palette[pixels & 15] * 0x01010000u;
#endif
            }
            video[y * 80 + x] = packed;
        }
    }
#endif
#ifndef NEXYS_WL1
    // The custom demo uses a reticle instead of the original weapon sprite.
    uint32_t reticle = flash ? 0xfcfcfcfc : 0xffffffff;
    for (int y = view_top + 60; y <= view_top + 67; ++y) {
        video[y * 80 + 39] = reticle;
        video[y * 80 + 40] = reticle;
    }
    if (flash) --flash;
#endif
#ifdef NEXYS_HUD
    static const uint8_t glance[] = {0, 0, 1, 0, 0, 2};
    nexys_draw_hud(video, glance[(get_TimeCount() / 35) % 6]);
#else
    for (int x = 0; x < 25; ++x) {
        uint32_t health = x * 4 < gamestate.health ? 0x1c1c1c1c : 0x25252525;
        for (int y = 170; y < 173; ++y)
            video[y * 80 + 8 + x] = health;
    }
    for (int x = 0; x < 16; ++x) {
        uint32_t ammo = x < gamestate.ammo ? 0xfcfcfcfc : 0x25252525;
        for (int y = 170; y < 173; ++y)
            video[y * 80 + 56 + x] = ammo;
    }
    for (int marker = 0; marker <= gamestate.mapon; ++marker)
        for (int row = 26; row < 30; ++row)
            video[row * 80 + 39 + marker * 2] = 0xffffffff;
#endif
#ifndef NEXYS_INDEXED_VIEW
    if (campaign_complete)
        for (int row = 23; row < 27; ++row)
            for (int column = 24; column < 56; ++column)
                video[row * 80 + column] = 0x5d5d5d5d;
#endif

#ifdef NEXYS_RENDER_PROFILE
    uint32_t composed = io[CYCLES];
#endif
#ifdef NEXYS_INDEXED_VIEW
    io[PRESENT] = 1 | ((unsigned)(campaign_complete != 0) << 1);
#else
    io[PRESENT] = 1;
#endif
    uint32_t now = io[CYCLES];
    uint32_t input = io[INPUT], ps2 = io[KBD_DIAGNOSTICS];
    if ((frame_number++ & 31) == 1 || input != previous_input || ps2 != previous_ps2) {
        serial_puts("ewolf frame ");
        hex32(now - previous);
        io[SERIAL] = ' ';
        hex32(input);
        io[SERIAL] = ' ';
        hex32(gamestate.health);
        io[SERIAL] = ' ';
        hex32(gamestate.ammo);
        unsigned live = 0;
        for (objtype *actor = obj_next(player); actor; actor = obj_next(actor))
            live += (actor->flags & FL_SHOOTABLE) != 0;
        io[SERIAL] = ' ';
        hex32(live);
        io[SERIAL] = ' ';
        hex32(ps2);
        io[SERIAL] = ' ';
        hex32(player->angle);
        io[SERIAL] = ' ';
        hex32((gamestate.mapon + 1) | (campaign_complete << 8));
        io[SERIAL] = '\n';
    }
#ifdef NEXYS_RENDER_PROFILE
    if ((frame_number & 31) == 2) {
        serial_puts("ewolf render ");
        for (unsigned i = 0; i < 3; ++i) {
            hex32(render_stages[i]);
            io[SERIAL] = ' ';
        }
        hex32(composed - compose_start);
        io[SERIAL] = ' ';
        hex32(now - composed);
        io[SERIAL] = '\n';
    }
#endif
    previous = now;
    previous_input = input;
    previous_ps2 = ps2;
}

void INL_Update(void)
{
    static const byte scan[] = {sc_UpArrow, sc_DownArrow, sc_LeftArrow,
                                sc_RightArrow, sc_Control, sc_Space};
    unsigned raw = io[INPUT];
    unsigned buttons = (raw >> 6) & 63;
    buttons |= (raw & 1) << 4;
    for (int i = 0; i < 6; ++i) {
        unsigned bit = 1u << i;
        unsigned down = (buttons & bit) != 0;
        if (down != IN_KeyDown(scan[i]))
            keyboard_handler(scan[i], down);
    }
}

void Quit(const char *error)
{
    serial_puts("ewolf stopped: ");
    if (error) serial_puts(error);
    serial_puts("\n");
    for (;;) {}
}

void abort(void)
{
    Quit("abort");
    __builtin_unreachable();
}

int main(void)
{
#ifdef NEXYS_INDEXED_VIEW
    volatile uint32_t *const palette = (void *)0x20000040;
    for (unsigned i = 0; i < 16; ++i)
#ifdef NEXYS_QUALITY_PLUS
        {
            extern const uint16_t nexys_palette444[16];
            palette[i] = nexys_palette444[i];
        }
#else
        palette[i] = nexys_palette[i];
#endif
#endif
    serial_puts("ewolf startup\n");
    InitGame();
    for (;;) {
        NewGame(gd_medium, 0);
        campaign_complete = 0;
        while (1) {
            startgame = false;
            SetupGameLevel();
            ingame = true;
            PlayLoop();
            ingame = false;
            if (playstate != ex_completed && playstate != ex_secretlevel
#ifdef NEXYS_WL1
                && playstate != ex_victorious
#endif
            ) {
                unsigned retry = gamestate.mapon;
                NewGame(gd_medium, 0);
                gamestate.mapon = retry;
                continue;
            }
#ifdef NEXYS_WL1
            if (playstate != ex_victorious && (gamestate.mapon < 8 || gamestate.mapon == 9 ||
                                               playstate == ex_secretlevel)) {
                gamestate.mapon = gamestate.mapon == 9 ? 1 :
                    playstate == ex_secretlevel ? 9 : gamestate.mapon + 1;
                gamestate.keys = 0;
                continue;
            }
#else
            if (gamestate.mapon + 1 < nexys_level_count) {
                ++gamestate.mapon;
                gamestate.keys = 0;
                continue;
            }
#endif
            campaign_complete = 1;
            VW_UpdateScreen();
            while (io[INPUT] & ((1u << 10) | 1u)) {}
            while (!(io[INPUT] & ((1u << 10) | 1u))) {}
            break;
        }
    }
}

long labs(long value)
{
    return value < 0 ? -value : value;
}

unsigned long long __ashldi3(unsigned long long value, int shift)
{
    uint32_t hi = value >> 32, lo = value;
    if (!shift) return value;
    if (shift >= 32) return (uint64_t)(lo << (shift - 32)) << 32;
    return (uint64_t)((hi << shift) | (lo >> (32 - shift))) << 32 | (lo << shift);
}

unsigned long long __lshrdi3(unsigned long long value, int shift)
{
    uint32_t hi = value >> 32, lo = value;
    if (!shift) return value;
    if (shift >= 32) return hi >> (shift - 32);
    return (uint64_t)(hi >> shift) << 32 | ((lo >> shift) | (hi << (32 - shift)));
}
