/* Host-only generator: use the upstream Wolfenstein VGA DAC palette. */
#include "objs.c"

/* Six-bit VGA colors: neutral stone, blue, cyan, red, wood and skin. */
static const unsigned char selected[16] = {
    0, 29, 26, 23, 20, 15, 159, 154,
    145, 125, 45, 37, 222, 217, 210, 78
};

static int distance(unsigned a, unsigned b)
{
    int total = 0;
    for (int ch = 0; ch < 3; ++ch) {
        int delta = gamepal[3 * a + ch] - gamepal[3 * b + ch];
        total += delta * delta;
    }
    return total;
}

int main(void)
{
    puts("#include \"wl_def.h\"");
    puts("const byte pal4bit[256] = {");
    for (unsigned i = 0; i < 256; ++i) {
        unsigned best = 0;
        for (unsigned j = 1; j < 16; ++j)
            if (distance(i, selected[j]) < distance(i, selected[best]))
                best = j;
        printf("%u,%s", best, i % 16 == 15 ? "\n" : " ");
    }
    puts("};\n#ifdef HOST\nconst unsigned short nexys_color_distance[16][16] = {");
    for (unsigned i = 0; i < 16; ++i) {
        printf("{");
        for (unsigned j = 0; j < 16; ++j)
            printf("%d,", distance(selected[i], selected[j]));
        puts("},");
    }
    puts("};\n#else\nconst byte nexys_wall_colors[16] = {");
    for (unsigned i = 0; i < 16; ++i)
        printf("%u,", selected[i]);
    puts("};\nconst byte nexys_palette[16] = {");
    for (unsigned i = 0; i < 16; ++i) {
        const unsigned char *rgb = &gamepal[3 * selected[i]];
        unsigned r = (rgb[0] * 7 + 31) / 63;
        unsigned g = (rgb[1] * 7 + 31) / 63;
        unsigned b = (rgb[2] * 3 + 31) / 63;
        printf("%u,", (r << 5) | (g << 2) | b);
    }
    puts("};\nconst uint16_t nexys_palette444[16] = {");
    for (unsigned i = 0; i < 16; ++i) {
        const unsigned char *rgb = &gamepal[3 * selected[i]];
        unsigned r = (rgb[0] * 15 + 31) / 63;
        unsigned g = (rgb[1] * 15 + 31) / 63;
        unsigned b = (rgb[2] * 15 + 31) / 63;
        printf("%u,", (r << 8) | (g << 4) | b);
    }
    puts("};\n#endif");
    return 0;
}
