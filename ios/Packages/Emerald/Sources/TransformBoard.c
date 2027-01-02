#include "Edition.h"
#include "GameRead.h"
#include "TransformReader.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

// Draws the ground far beyond the picture from the cartridge's own map: the live
// grid, tiles and palettes for this map, and the cartridge's data for its neighbours.
// The picture then has no edge, and everything standing across it is whole.
enum { N = TransformSpan, Sets = 6, Tiles = 1024 };
typedef struct {
    int x, z, wide, deep;
    unsigned grid, blocks[2], kinds[2], events;
    const uint8_t *tiles;
    uint8_t *own;
    uint16_t palette[256];
} Place;
// What a grouping needs from the running game, copied in one go. The rest is read from
// the cartridge itself, so the work can go on beside the game.
enum { Low = 0x02032318, Room = 0x02037340 - Low };
struct TransformGlance {
    const GameROMImage *cart;
    uint8_t work[Room], tiles[Tiles * 32];
    uint16_t palette[256];
};
static bool charset(uint8_t *tiles, uint16_t *palette) {
    unsigned offset = (gameReadRawHalf(0x0400000c) >> 2 & 3) * 0x4000;
    return gameReadCopy(GameVRAM, offset, tiles, Tiles * 32) &&
           gameReadCopy(GamePalette, 0, palette, 256 * sizeof(*palette));
}
struct TransformBoard {
    struct TransformGlance *from;
    unsigned layout;
    int left, top, count;
    Place places[Sets];
    uint16_t cell[N][N];
    uint8_t place[N][N];
    uint8_t live[Tiles * 32];
    bool ready;
};

typedef const struct TransformGlance Glance;
static unsigned byte(Glance *g, unsigned a) {
    if (a >= 0x08000000u) return gameROMImageByte(g->cart, a - 0x08000000u);
    return a - Low < Room ? g->work[a - Low] : 0;
}
static unsigned half(Glance *g, unsigned a) { return byte(g, a) | byte(g, a + 1) << 8; }
static unsigned word(Glance *g, unsigned a) { return half(g, a) | half(g, a + 2) << 16; }
static bool rom(unsigned a) { return a >= 0x08000000 && a < 0x0a000000; }

// The cartridge's own packed tiles.
static void unpack(Glance *c, unsigned from, uint8_t *to, unsigned room) {
    unsigned head = word(c, from), size = head >> 8, used = 0;
    if ((head & 255) != 0x10) return;
    if (size > room) size = room;
    from += 4;
    while (used < size) {
        unsigned flags = byte(c, from++);
        for (int i = 0; i < 8 && used < size; i++, flags <<= 1) {
            if (!(flags & 128)) { to[used++] = byte(c, from++); continue; }
            unsigned a = byte(c, from), b = byte(c, from + 1);
            from += 2;
            unsigned back = ((a & 15) << 8 | b) + 1;
            for (unsigned n = (a >> 4) + 3; n && used < size; n--, used++) to[used] = back <= used ? to[used - back] : 0;
        }
    }
}
static bool describe(Glance *c, Place *p, unsigned layout, unsigned events, int x, int z) {
    if (!rom(layout)) return false;
    p->x = x; p->z = z;
    p->wide = word(c, layout); p->deep = word(c, layout + 4);
    p->grid = word(c, layout + 12);
    p->events = events;
    if (p->wide < 1 || p->deep < 1 || p->wide > 1024 || p->deep > 1024) return false;
    for (int i = 0; i < 2; i++) {
        unsigned set = word(c, layout + 16 + 4 * i);
        if (!rom(set)) return false;
        p->blocks[i] = word(c, set + 12);
        p->kinds[i] = word(c, set + 16);
        if (!rom(p->blocks[i]) || !rom(p->kinds[i])) return false;
    }
    return true;
}
// Tiles and colours of a neighbour, which the hardware is not holding now.
static void furnish(Glance *c, struct TransformBoard *b, Place *p, unsigned layout, unsigned here) {
    p->own = calloc(Tiles, 32);
    p->tiles = p->own;
    if (!p->own) return;
    memcpy(p->palette, b->places[0].palette, sizeof(p->palette));
    for (int i = 0; i < 2; i++) {
        unsigned set = word(c, layout + 16 + 4 * i);
        if (set == word(c, here + 16 + 4 * i)) {
            memcpy(p->own + i * 512 * 32, b->live + i * 512 * 32, 512 * 32);
            continue;
        }
        unsigned tiles = word(c, set + 4), colours = word(c, set + 8);
        if (byte(c, set)) unpack(c, tiles, p->own + i * 512 * 32, 512 * 32);
        else for (int k = 0; k < 512 * 32; k++) p->own[i * 512 * 32 + k] = byte(c, tiles + k);
        for (int k = i ? 6 * 16 : 0; k < (i ? 13 * 16 : 6 * 16); k++) p->palette[k] = half(c, colours + 2 * k);
    }
}
static void releaseGlance(struct TransformGlance *g) {
    gameROMImageRelease(g->cart);
    free(g);
}
struct TransformGlance *transformGlance(void) {
    struct TransformGlance *g = malloc(sizeof(*g));
    if (!g) return NULL;
    g->cart = gameROMImageAcquire();
    if (!g->cart || !gameReadCopy(GameWorkRAM, Low & 0x3ffff, g->work, Room) ||
        !charset(g->tiles, g->palette)) {
        releaseGlance(g);
        return NULL;
    }
    return g;
}
static int liveCell(Glance *c, const Place *here, int u, int v) {
    int a = u + 7, d = v + 7;
    // The game keeps seven tiles of its neighbours in the live grid.
    if (a < 0 || d < 0 || a >= here->wide + 15 || d >= here->deep + 14 || (here->wide + 15) * (here->deep + 14) > 10240) return -1;
    return half(c, Low + 2 * (d * (here->wide + 15) + a));
}
// Another place, or a door, a tree or a boulder that is no longer what was drawn.
bool transformFresh(const struct TransformBoard *b) {
    Glance *g = b->from;
    uint8_t work[Room];
    if (!gameROMImageCurrent(g->cart) ||
        !gameReadCopy(GameWorkRAM, Low & 0x3ffff, work, Room)) return false;
    unsigned layout;
    memcpy(&layout, work + (0x02037318 - Low), 4);
    if (layout != b->layout) return false;
    const Place *here = b->places;
    int wide = here->wide + 15;
    if (wide * (here->deep + 14) > 10240) return true;
    for (int j = 0; j < N; j++) {
        int d = b->top + j + 7, from = b->left + 7 < 0 ? 0 : b->left + 7, to = b->left + 7 + N < wide ? b->left + 7 + N : wide;
        if (d < 0 || d >= here->deep + 14 || to <= from) continue;
        int at = 2 * (d * wide + from);
        // Standing on a tile or beside it changes nothing here, only another block does.
        if (memcmp(work + at, g->work + at, 2 * (to - from))) return false;
    }
    return true;
}
void transformMiddle(const struct TransformBoard *b, float *x, float *z) { *x = b->left + N / 2; *z = b->top + N / 2; }

// Takes the glance, whatever comes of it.
struct TransformBoard *transformBoard(struct TransformGlance *glance, float x, float z) {
    if (!glance) return NULL;
    Glance *c = glance;
    unsigned layout = word(c, 0x02037318), links = word(c, 0x02037324);
    struct TransformBoard *b = calloc(1, sizeof(*b));
    if (!b) { releaseGlance(glance); return NULL; }
    b->from = glance;
    b->layout = layout;
    b->left = (int)floorf(x) - N / 2;
    b->top = (int)floorf(z) - N / 2;
    if (!describe(c, b->places, layout, word(c, 0x0203731c), 0, 0)) { releaseGlance(glance); free(b); return NULL; }
    b->count = 1;
    unsigned layouts[Sets] = { layout }, joins[Sets] = { links };
    // Neighbours, and then theirs, as far as the board reaches.
    for (int p = 0; p < b->count; p++) {
        if (!rom(joins[p])) continue;
        int many = word(c, joins[p]);
        unsigned list = word(c, joins[p] + 4);
        if (many < 1 || many > 8 || !rom(list)) continue;
        for (int i = 0; i < many && b->count < Sets; i++, list += 12) {
            int way = byte(c, list), off = (int)word(c, list + 4);
            unsigned group = byte(c, list + 8), number = byte(c, list + 9);
            if (way < 1 || way > 4 || group >= 34) continue;
            unsigned header = word(c, word(c, emeraldAddress(0x08486578) + 4 * group) + 4 * number);
            if (!rom(header)) continue;
            unsigned next = word(c, header);
            Place place = {0}, *from = b->places + p;
            if (!describe(c, &place, next, word(c, header + 4), 0, 0)) continue;
            place.x = from->x + (way == 3 ? -place.wide : way == 4 ? from->wide : off);
            place.z = from->z + (way == 2 ? -place.deep : way == 1 ? from->deep : off);
            if (place.x >= b->left + N || place.z >= b->top + N ||
                place.x + place.wide <= b->left || place.z + place.deep <= b->top) continue;
            bool known = false;
            for (int k = 0; k < b->count; k++) known |= layouts[k] == next && b->places[k].x == place.x && b->places[k].z == place.z;
            if (known) continue;
            layouts[b->count] = next;
            joins[b->count] = word(c, header + 12);
            b->places[b->count++] = place;
        }
    }
    memcpy(b->live, c->tiles, sizeof(b->live));
    memcpy(b->places[0].palette, c->palette, 512);
    b->places[0].tiles = b->live;
    for (int p = 1; p < b->count; p++) furnish(c, b, b->places + p, layouts[p], layout);

    const Place *here = b->places;
    unsigned edge = word(c, layout + 8);
    for (int j = 0; j < N; j++) for (int i = 0; i < N; i++) {
        int u = b->left + i, v = b->top + j, now = liveCell(c, here, u, v);
        if (now >= 0) {
            b->cell[j][i] = now;
            if ((now & 1023) != 1023) continue;
        }
        b->cell[j][i] = 0xffff;
        for (int p = 1; p < b->count; p++) {
            const Place *q = b->places + p;
            int s = u - q->x, t = v - q->z;
            if (s < 0 || t < 0 || s >= q->wide || t >= q->deep || !rom(q->grid)) continue;
            b->cell[j][i] = half(c, q->grid + 2 * (t * q->wide + s));
            b->place[j][i] = p;
            break;
        }
        if (b->cell[j][i] == 0xffff && rom(edge))
            b->cell[j][i] = half(c, edge + 2 * ((u & 1) + 2 * (v & 1))) | 0xc00;
    }
    return b;
}
void transformBoardFree(struct TransformBoard *b) {
    if (!b) return;
    for (int p = 1; p < b->count; p++) free(b->places[p].own);
    releaseGlance(b->from);
    free(b);
}
unsigned transformCell(const struct TransformBoard *b, int i, int j, int *place) {
    *place = b->place[j][i];
    return b->cell[j][i];
}
static unsigned kind(Glance *c, const Place *p, unsigned id) {
    return half(c, p->kinds[id >= 512] + 2 * (id & 511));
}
// A room, or a cave with rock standing all round.
bool transformHollow(const struct TransformBoard *b) { int kind = byte(b->from, 0x02037318 + 23); return kind == 8 || kind == 4; }
bool transformIndoor(const struct TransformBoard *b) { return byte(b->from, 0x02037318 + 23) == 8; }
bool transformDoor(const struct TransformBoard *b, int i, int j) {
    unsigned behaviour = kind(b->from, b->places + b->place[j][i], b->cell[j][i] & 1023) & 255;
    return behaviour == 0x69 || behaviour == 0x60;
}
int transformSigns(const struct TransformBoard *b, float *out, int capacity) {
    Glance *c = b->from;
    int used = 0;
    for (int p = 0; p < b->count; p++) {
        unsigned events = b->places[p].events;
        if (!rom(events)) continue;
        unsigned count = byte(c, events + 3), list = word(c, events + 16);
        if (count > 64 || !rom(list)) continue;
        for (unsigned i = 0; i < count && used < capacity; i++, list += 12) {
            if (byte(c, list + 5) > 4) continue; // hidden items, secret bases
            out[2 * used] = b->places[p].x + (int16_t)half(c, list);
            out[2 * used++ + 1] = b->places[p].z + (int16_t)half(c, list + 2);
        }
    }
    return used;
}
static uint32_t rgba(uint16_t c) {
    unsigned r = c & 31, g = (c >> 5) & 31, b = (c >> 10) & 31;
    r = r << 3 | r >> 2; g = g << 3 | g >> 2; b = b << 3 | b >> 2;
    return b << 16 | g << 8 | r;
}
// Repaints whatever has changed since the last call: moving water, flowers, a fade.
// The top byte belongs to the caller. roof marks pixels that are drawn over people.
static bool paint(struct TransformBoard *b, uint32_t *out, uint8_t *roof, const uint8_t *now, const uint16_t *palette) {
    Glance *c = b->from;
    uint8_t moved[Tiles];
    bool all = !b->ready, any = all;
    if (memcmp(b->places[0].palette, palette, 512)) {
        memcpy(b->places[0].palette, palette, 512);
        any = all = true;
    }
    for (int t = 0; t < Tiles; t++) {
        moved[t] = memcmp(b->live + 32 * t, now + 32 * t, 32) != 0;
        if (!moved[t]) continue;
        memcpy(b->live + 32 * t, now + 32 * t, 32);
        any = true;
    }
    b->ready = true;
    if (!any) return false;
    uint32_t inks[Sets][256];
    for (int p = 0; p < b->count; p++) for (int k = 0; k < 256; k++) inks[p][k] = rgba(b->places[p].palette[k]);
    for (int j = 0; j < N; j++) for (int i = 0; i < N; i++) {
        const Place *p = b->places + b->place[j][i];
        const uint32_t *ink = inks[b->place[j][i]];
        unsigned id = b->cell[j][i] & 1023, at = p->blocks[id >= 512] + 16 * (id & 511);
        uint16_t part[8];
        bool stale = all;
        for (int k = 0; k < 8; k++) {
            part[k] = half(c, at + 2 * k);
            stale |= p == b->places && moved[part[k] & 1023];
        }
        if (!stale) continue;
        bool over = (kind(c, p, id) >> 12) != 1;
        for (int y = 0; y < 16; y++) for (int x = 0; x < 16; x++) {
            int q = (y >> 3) * 2 + (x >> 3), to = (j * 16 + y) * N * 16 + i * 16 + x;
            unsigned best = 0;
            bool high = false;
            for (int k = 4; k >= 0; k -= 4) {
                unsigned e = part[q + k];
                int u = e & 0x400 ? 7 - (x & 7) : x & 7, v = e & 0x800 ? 7 - (y & 7) : y & 7;
                unsigned two = p->tiles[(e & 1023) * 32 + v * 4 + u / 2], one = u & 1 ? two >> 4 : two & 15;
                if (!one) continue;
                best = (e >> 12) * 16 + one;
                high = k == 4 && over;
                break;
            }
            out[to] = (out[to] & 0xff000000u) | ink[best];
            roof[to] = high;
        }
    }
    return true;
}
bool transformPaint(struct TransformBoard *b, uint32_t *out, uint8_t *roof) {
    uint8_t tiles[Tiles * 32];
    uint16_t palette[256];
    return gameROMImageCurrent(b->from->cart) && charset(tiles, palette) &&
           paint(b, out, roof, tiles, palette);
}
void transformFirst(struct TransformBoard *b, uint32_t *out, uint8_t *roof) { paint(b, out, roof, b->from->tiles, b->from->palette); }
