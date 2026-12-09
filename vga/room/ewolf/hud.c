#include "wl_def.h"
#include "hud.h"

/* Pictures are stored as STATUSBARPIC followed by chunks 103–142. */
static void picture(volatile uint32_t *video, unsigned x, unsigned y, unsigned chunk)
{
    const struct hud_picture *p = &hud_pictures[chunk == 98 ? 0 : chunk - 102];
    unsigned bits = p->bits, mask = (1u << bits) - 1;
    const uint8_t *src = p->pixels;
#ifdef NEXYS_DIRECT_VIEW
    video += vpitch * vheight / 4 + (y - 160) * 80 + x / 4;
#else
    video += y * 80 + x / 4;
#endif
    for (unsigned row = 0; row < p->height; ++row) {
        for (unsigned col = 0; col < p->width / 4; col += 2) {
            uint32_t low = 0, high = 0;
            for (unsigned i = 0; i < bits; ++i) {
                if (i < 3) low |= (uint32_t)*src++ << (i * 8);
                else high |= (uint32_t)*src++ << ((i - 3) * 8);
            }
            high = (low >> (4 * bits)) | (high << (24 - 4 * bits));
            for (unsigned group = 0; group < 2; ++group) {
                uint32_t indices = group ? high : low, word = 0;
                for (unsigned i = 0; i < 4; ++i) {
                    word |= (uint32_t)p->palette[indices & mask] << (i * 8);
                    indices >>= bits;
                }
                video[col + group] = word;
            }
        }
        video += 80;
    }
}

static void number(volatile uint32_t *video, unsigned x, unsigned slots, unsigned value)
{
    do {
        --slots;
        picture(video, x + slots * 8, 176, N_0PIC + value % 10);
        value /= 10;
    } while (slots && value);
    while (slots) picture(video, x + --slots * 8, 176, N_BLANKPIC);
}

void nexys_draw_hud(volatile uint32_t *video, unsigned faceframe)
{
    int health = gamestate.health;
    unsigned face = health <= 0 ? FACE8APIC :
        FACE1APIC + 3 * ((100 - (health > 100 ? 100 : health)) / 16) + faceframe;
#ifdef NEXYS_QUALITY_PLUS
    // Calls alternate between physical back buffers after each completed swap.
    static struct {
        unsigned fields[8];
        unsigned valid;
    } cache[2];
    static unsigned back;
    unsigned fields[] = {gamestate.mapon, gamestate.score, gamestate.lives,
                         health, gamestate.ammo, gamestate.keys & 3, gamestate.weapon, face};
    unsigned changed = !cache[back].valid;
    for (unsigned i = 0; i < 8; ++i) {
        changed |= cache[back].fields[i] != fields[i];
        cache[back].fields[i] = fields[i];
    }
    cache[back].valid = 1;
    back ^= 1;
    if (!changed) return;
#endif
    picture(video, 0, 160, STATUSBARPIC);
    number(video, 16, 2, gamestate.mapon + 1);
    number(video, 48, 6, gamestate.score);
    number(video, 112, 1, gamestate.lives < 0 ? 0 : gamestate.lives);
    picture(video, 136, 164, face);
    number(video, 168, 3, health < 0 ? 0 : health);
    number(video, 216, 2, gamestate.ammo);
    picture(video, 240, 164, gamestate.keys & 1 ? GOLDKEYPIC : NOKEYPIC);
    picture(video, 240, 180, gamestate.keys & 2 ? SILVERKEYPIC : NOKEYPIC);
    if ((unsigned)gamestate.weapon < 4)
        picture(video, 256, 168, KNIFEPIC + gamestate.weapon);
}
