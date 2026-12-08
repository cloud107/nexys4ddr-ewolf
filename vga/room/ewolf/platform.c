#include "wl_def.h"

static volatile uint32_t *const io = (void *)0x20000000;
static volatile uint32_t *const video = (void *)0x10000000;
enum { INPUT, CYCLES, PRESENT, SERIAL, KBD_DIAGNOSTICS };
byte framebuffer[128 * 64 / 2];
extern const byte nexys_palette[16];
extern const unsigned nexys_level_count;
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

void VW_UpdateScreen(void)
{
    static unsigned frame_number, previous_ammo, flash;
    static uint32_t previous, previous_input, previous_ps2;
    if (frame_number && gamestate.ammo < previous_ammo)
        flash = 3;
    previous_ammo = gamestate.ammo;
    for (int y = 0; y < 200; ++y) {
        int source_y = (y - 36) / 2;
        for (int x = 0; x < 80; ++x) {
            uint32_t packed = 0;
            if (y >= 36 && y < 164 && x >= 8 && x < 72) {
                byte pixels = framebuffer[source_y * 64 + x - 8];
                packed = nexys_palette[pixels >> 4] * 0x0101u |
                         nexys_palette[pixels & 15] * 0x01010000u;
            }
            video[y * 80 + x] = packed;
        }
    }
    uint32_t reticle = flash ? 0xfcfcfcfc : 0xffffffff;
    for (int y = 96; y <= 103; ++y) {
        video[y * 80 + 39] = reticle;
        video[y * 80 + 40] = reticle;
    }
    if (flash) --flash;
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
    if (campaign_complete)
        for (int row = 23; row < 27; ++row)
            for (int column = 24; column < 56; ++column)
                video[row * 80 + column] = 0x5d5d5d5d;

    io[PRESENT] = 1;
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
            if (playstate != ex_completed && playstate != ex_secretlevel) {
                unsigned retry = gamestate.mapon;
                NewGame(gd_medium, 0);
                gamestate.mapon = retry;
                continue;
            }
            if (gamestate.mapon + 1 < nexys_level_count) {
                ++gamestate.mapon;
                gamestate.keys = 0;
                continue;
            }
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
