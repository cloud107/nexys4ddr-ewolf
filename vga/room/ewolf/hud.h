#ifndef NEXYS_HUD_H
#define NEXYS_HUD_H
#include <stdint.h>
struct hud_picture {
    uint16_t width;
    uint8_t height, bits;
    const uint8_t *palette, *pixels;
};
extern const struct hud_picture hud_pictures[];
void nexys_draw_hud(volatile uint32_t *video, unsigned faceframe);
#endif
