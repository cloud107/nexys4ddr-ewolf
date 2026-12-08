#include <stdint.h>

static volatile uint32_t *const framebuffer = (void *)0x10000000;
static volatile uint32_t *const io = (void *)0x20000000;
enum { BUTTONS, TIMER, PRESENT, SERIAL, KEYBOARD_DIAGNOSTICS };
enum { UNIT = 4096, WIDTH = 320, HEIGHT = 200 };

enum { LEVEL_COUNT = 3, ALL_TARGETS = 7 };
static const char maps[LEVEL_COUNT][8][8] = {
    {
        "11111111", "100000e1", "10020001", "100a0001",
        "10000201", "10b00001", "1000c001", "11111111"
    },
    {
        "11111111", "100a00e1", "10022001", "10000001",
        "12002001", "1000b001", "1c000001", "11111111"
    },
    {
        "11111111", "1c0000e1", "10222001", "1000a001",
        "100020b1", "10202001", "10000001", "11111111"
    }
};

typedef struct {
    unsigned level, targets, angle, flash, won;
    int x, y;
} Game;

static void begin_level(Game *game, unsigned level)
{
    *game = (Game){level, ALL_TARGETS, 0, 0, 0,
                    2 * UNIT + UNIT / 2, 3 * UNIT + UNIT / 2};
}

static const int16_t sine[32] = {
     0, 799, 1567, 2276, 2896, 3406, 3784, 4017,
     4096, 4017, 3784, 3406, 2896, 2276, 1567, 799,
     0, -799, -1567, -2276, -2896, -3406, -3784, -4017,
     -4096, -4017, -3784, -3406, -2896, -2276, -1567, -799
};

static unsigned target_bit(int tile)
{
    return tile >= 'a' && tile <= 'c' ? 1u << (tile - 'a') : 0;
}

static int tile_at(const Game *game, int x, int y)
{
    int tile = maps[game->level][y >> 12][x >> 12];
    unsigned bit = target_bit(tile);
    return bit && !(game->targets & bit) ? '0' : tile;
}

static int can_enter(const Game *game, int x, int y)
{
    int tile = tile_at(game, x, y);
    return tile == '0' || (tile == 'e' && game->targets == 0);
}

static void fire(Game *game, int dx, int dy)
{
    int x = game->x, y = game->y, tile;
    do {
        x += dx >> 5;
        y += dy >> 5;
        tile = tile_at(game, x, y);
    } while (tile == '0');
    game->targets &= ~target_bit(tile);
    game->flash = 4;
}

static void overlay(int x, int y, int width, int height, unsigned color)
{
    uint32_t packed = color * 0x01010101u;
    for (int row = y; row < y + height; ++row)
        for (int column = x; column < x + width; ++column)
            framebuffer[row * (WIDTH / 4) + column] = packed;
}

static void render(const Game *game, int dx, int dy)
{
    int px = game->x, py = game->y;
    for (int column = 0; column < WIDTH / 4; ++column) {
        int camera = (column * 68 - 2686);
        int ray_x = (dx - ((dy * camera) >> 12)) >> 5;
        int ray_y = (dy + ((dx * camera) >> 12)) >> 5;
        int x = px, y = py, distance = 0, wall;
        int previous_x;
        do {
            previous_x = x;
            x += ray_x;
            y += ray_y;
            ++distance;
            wall = tile_at(game, x, y);
        } while (wall == '0');

        int height = (80 * 32) / distance;
        int top = (HEIGHT - height) / 2;
        int bottom = top + height;
        int side = (previous_x >> 12) == (x >> 12);
        int u = (side ? x : y) & (UNIT - 1);
        int texture_step = (16 << 12) / height;
        int texture_y = top < 0 ? -top * texture_step : 0;

        unsigned target = target_bit(wall);
        unsigned exit_color = game->targets ? 0xe4 : 0x1c;
        for (int row = 0; row < HEIGHT; ++row) {
            unsigned color;
            if (row < top) {
                color = row < 55 ? 0x25 : 0x49;
            } else if (row >= bottom) {
                color = (row / 14) & 1 ? 0x29 : 0x25;
            } else {
                int v = texture_y >> 12;
                int brick_x = ((u >> 8) + ((v & 4) ? 4 : 0)) & 7;
                if (target) {
                    int horizontal = (u >> 8) - 8;
                    int vertical = v - 8;
                    int radius = horizontal * horizontal + vertical * vertical;
                    color = radius < 9 ? 0xff : radius < 25 ? 0xe0 :
                            radius < 49 ? 0xfc : 0x49;
                } else if (wall == 'e') {
                    color = v < 3 || (v > 5 && v < 10 && (u >> 8) > 5 &&
                            (u >> 8) < 11) ? exit_color : 0x25;
                } else if ((v & 3) == 0 || brick_x == 0)
                    color = 0x49;
                else if (wall == '2')
                    color = side ? 0x76 : 0x9b;
                else
                    color = side ? 0x88 : 0xcd;
                texture_y += texture_step;
            }
            framebuffer[row * (WIDTH / 4) + column] = color * 0x01010101u;
        }
    }
    unsigned reticle = game->flash ? 0xfc : 0xff;
    overlay(39, 94, 2, 12, reticle);
    overlay(38, 99, 4, 2, reticle);
    for (int marker = 0; marker < 3; ++marker)
        overlay(2 + marker * 3, 5, 2, 5, (game->targets & (1u << marker)) ? 0xe0 : 0x49);
    overlay(69, 5, game->level + 1, 5, 0xff);
    if (game->won)
        overlay(12, 20, 56, 7, 0x1c);
}

static void hex32(uint32_t value)
{
    const char digits[] = "0123456789abcdef";
    for (int shift = 28; shift >= 0; shift -= 4)
        io[SERIAL] = digits[(value >> shift) & 15];
}

int main(void)
{
    Game game;
    begin_level(&game, 0);
    unsigned frames = 0, previous_fire = 0;
    unsigned up_released = 0, switch_released = 0;
    uint32_t previous = io[TIMER];
    for (;;) {
        unsigned buttons = io[BUTTONS];
        unsigned keyboard = buttons >> 6;
        int left = ((buttons >> 2) | (keyboard >> 2)) & 1;
        int right = ((buttons >> 3) | (keyboard >> 3)) & 1;
        if ((frames & 1) == 0 && !game.won)
            game.angle = (game.angle + right - left) & 31;
        int dx = sine[(game.angle + 8) & 31], dy = sine[game.angle];
        unsigned up = (buttons >> 4) & 1;
        unsigned forward_switch = (buttons >> 5) & 1;
        up_released |= !up;
        switch_released |= !forward_switch;
        int forward = (keyboard & 1) || (up_released && up) ||
                      (switch_released && forward_switch);
        int backward = ((buttons >> 1) | (keyboard >> 1)) & 1;
        int movement = forward - backward;
        unsigned fire_button = (buttons & 1) || (keyboard & 16);
        if (fire_button && !previous_fire) {
            if (game.won)
                begin_level(&game, 0);
            else
                fire(&game, dx, dy);
        }
        previous_fire = fire_button;

        if (movement && !game.won) {
            int next_x = game.x + (dx >> 4) * movement;
            int next_y = game.y + (dy >> 4) * movement;
            if (can_enter(&game, next_x + (next_x >= game.x ? 384 : -384), game.y))
                game.x = next_x;
            if (can_enter(&game, game.x, next_y + (next_y >= game.y ? 384 : -384)))
                game.y = next_y;
            if (tile_at(&game, game.x, game.y) == 'e') {
                if (game.level + 1 == LEVEL_COUNT) {
                    game.won = 1;
                } else {
                    begin_level(&game, game.level + 1);
                }
            }
        }
        uint32_t start = io[TIMER];
        render(&game, sine[(game.angle + 8) & 31], sine[game.angle]);
        if (game.flash)
            --game.flash;
        uint32_t render_cycles = io[TIMER] - start;
        io[PRESENT] = 1;
        uint32_t now = io[TIMER];
        if ((++frames & 15) == 1) {
            hex32(render_cycles);
            io[SERIAL] = ' ';
            hex32(now - previous);
            io[SERIAL] = ' ';
            hex32(buttons);
            io[SERIAL] = ' ';
            hex32(io[KEYBOARD_DIAGNOSTICS]);
            io[SERIAL] = ' ';
            hex32((game.level + 1) << 8 | game.won << 4 | game.targets);
            io[SERIAL] = '\n';
        }
        previous = now;
    }
}
