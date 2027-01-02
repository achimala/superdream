#include "Edition.h"
#include "GameRead.h"
#include "TransformReader.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

extern const uint32_t *gameVideo(void);

enum { Pixels = TransformWidth * TransformHeight, Loose = 254, Gauge = 255 };
typedef struct { int priority, size, hofs, vofs; bool deep, on; unsigned chars, map; } Layer;
typedef struct { unsigned tile, palette; float x, y; } Claim;

static const uint8_t sizes[3][4][2] = {
    {{8,8},{16,16},{32,32},{64,64}}, {{16,8},{32,8},{32,16},{64,32}}, {{8,16},{8,32},{16,32},{32,64}},
};
static uint32_t rgba(uint16_t c) {
    unsigned r = c & 31, g = (c >> 5) & 31, b = (c >> 10) & 31;
    r = r << 3 | r >> 2; g = g << 3 | g >> 2; b = b << 3 | b >> 2;
    return 0xff000000u | b << 16 | g << 8 | r;
}
static Layer layer(const uint16_t *io, int i) {
    unsigned c = io[4 + i];
    return (Layer){ c & 3, c >> 14, io[8 + 2*i] & 511, io[9 + 2*i] & 511, c & 128,
                    io[0] & (256 << i), (c >> 2 & 3) * 0x4000, (c >> 8 & 31) * 0x800 };
}
// Palette index of a text background, or 0 where it is clear.
static unsigned texel(const uint8_t *vram, const Layer *l, int x, int y) {
    x = (x + l->hofs) & (l->size & 1 ? 511 : 255);
    y = (y + l->vofs) & (l->size & 2 ? 511 : 255);
    unsigned page = (x >> 8) + (y >> 8) * (l->size == 3 ? 2 : 1);
    unsigned at = (l->map + page * 0x800 + ((y >> 3 & 31) * 32 + (x >> 3 & 31)) * 2) & 0xffff;
    unsigned e = vram[at] | vram[at + 1] << 8;
    int u = x & 7, v = y & 7;
    if (e & 0x400) u = 7 - u;
    if (e & 0x800) v = 7 - v;
    if (l->deep) return vram[(l->chars + (e & 1023) * 64 + v * 8 + u) & 0xffff];
    unsigned b = vram[(l->chars + (e & 1023) * 32 + v * 4 + u / 2) & 0xffff];
    b = u & 1 ? b >> 4 : b & 15;
    return b ? (e >> 12) * 16 + b : 0;
}

static bool peel(TransformPicture *out, const Claim *claims, bool battle,
                 uint32_t *ground, uint32_t *cast, uint32_t *sign) {
    uint16_t io[16];
    for (unsigned i = 0; i < 16; i++) io[i] = gameReadRawHalf(0x04000000 + i*2);
    // The field and battle both run in text mode.
    if ((io[0] & 7) || (io[0] & 128)) return false;
    static uint8_t vram[96 * 1024];
    uint16_t oam[512], palette[256];
    if (!gameReadCopy(GameVRAM, 0, vram, sizeof(vram)) ||
        !gameReadCopy(GameOAM, 0, oam, sizeof(oam)) ||
        !gameReadCopy(GamePalette, 0, palette, sizeof(palette))) return false;
    static uint8_t owner[Pixels], rank[Pixels];
    memset(owner, 0, sizeof(owner));
    memset(rank, 4, sizeof(rank));
    for (int i = 0; i < out->count; i++) {
        out->cards[i].left = out->cards[i].top = 1000;
        out->cards[i].right = out->cards[i].bottom = -1000;
    }
    const uint8_t *tiles = vram + 0x10000;
    if (io[0] & 0x1000) for (int i = 0; i < 128; i++) {
        unsigned a = oam[4*i], b = oam[4*i+1], c = oam[4*i+2];
        bool affine = a & 256, twice = affine && (a & 512);
        unsigned mode = a >> 10 & 3, shape = a >> 14;
        if ((!affine && (a & 512)) || mode == 2 || shape == 3) continue;
        int w = sizes[shape][b >> 14][0], h = sizes[shape][b >> 14][1];
        int bw = w << twice, bh = h << twice;
        int ox = b & 511, oy = a & 255;
        if (ox >= 240) ox -= 512;
        if (oy >= 160) oy -= 256;
        unsigned tile = c & 1023, bank = c >> 12, priority = c >> 10 & 3;
        uint8_t mine = battle ? Gauge : Loose;
        float mx = ox + bw * .5f, my = oy + bh * .5f, nearest = 1e6;
        if (mode == 0) for (int k = 0; k < out->count; k++) {
            float dx = fabsf(mx - claims[k].x), dy = fabsf(my - claims[k].y);
            if (claims[k].palette != bank || tile < claims[k].tile || tile >= claims[k].tile + 128 ||
                dx > 40 || dy > 56 || dx + dy >= nearest) continue;
            nearest = dx + dy;
            mine = k + 1;
        }
        int pa = 256, pb = 0, pc = 0, pd = 256;
        if (affine) {
            const uint16_t *m = oam + (b >> 9 & 31) * 16;
            pa = (int16_t)m[3]; pb = (int16_t)m[7]; pc = (int16_t)m[11]; pd = (int16_t)m[15];
        }
        for (int y = oy < 0 ? -oy : 0; y < bh && oy + y < TransformHeight; y++)
            for (int x = ox < 0 ? -ox : 0; x < bw && ox + x < TransformWidth; x++) {
                int at = (oy + y) * TransformWidth + ox + x;
                if (rank[at] <= priority) continue;
                int u = x, v = y;
                if (affine) {
                    int dx = x - bw / 2, dy = y - bh / 2;
                    u = ((pa * dx + pb * dy) >> 8) + w / 2;
                    v = ((pc * dx + pd * dy) >> 8) + h / 2;
                    if (u < 0 || v < 0 || u >= w || v >= h) continue;
                } else {
                    if (b & 0x1000) u = w - 1 - u;
                    if (b & 0x2000) v = h - 1 - v;
                }
                bool deep = a & 0x2000;
                unsigned stride = io[0] & 64 ? (w / 8) << deep : 32;
                unsigned p = (tile + (v / 8) * stride + ((u / 8) << deep)) * 32;
                p += deep ? (v & 7) * 8 + (u & 7) : (v & 7) * 4 + (u & 7) / 2;
                unsigned ink = tiles[p & 0x7fff];
                if (!deep) ink = u & 1 ? ink >> 4 : ink & 15;
                if (!ink) continue;
                rank[at] = priority;
                owner[at] = mine;
            }
    }
    Layer layers[4];
    for (int i = 0; i < 4; i++) layers[i] = layer(io, i);
    memcpy(ground, gameVideo(), Pixels * 4);
    memset(cast, 0, Pixels * 4);
    memset(sign, 0, Pixels * 4);
    for (int y = 0, at = 0; y < TransformHeight; y++) for (int x = 0; x < TransformWidth; x++, at++) {
        bool window = layers[0].on && layers[0].priority <= rank[at] && texel(vram, &layers[0], x, y);
        unsigned who = owner[at];
        if (!window && (who == 0 || who == Loose)) continue;
        // Find what the background holds underneath, back to front in priority.
        unsigned ink = 0;
        int best = 4;
        for (int i = 1; i < 4; i++) {
            if (!layers[i].on || layers[i].priority >= best) continue;
            unsigned c = texel(vram, &layers[i], x, y);
            if (c) { ink = c; best = layers[i].priority; }
        }
        // A treetop or bridge drawn above the sprite keeps the pixel.
        if (!window && best < rank[at]) continue;
        uint32_t shown = ground[at];
        ground[at] = rgba(palette[ink]);
        if (window || who == Gauge) { sign[at] = shown | 0xff000000u; continue; }
        cast[at] = (shown & 0xffffff) | who << 24;
        TransformCard *card = out->cards + who - 1;
        card->left = fminf(card->left, x);
        card->right = fmaxf(card->right, x + 1);
        card->top = fminf(card->top, y);
        card->bottom = fmaxf(card->bottom, y + 1);
    }
    // Nothing is drawn behind the battle's command window. Carry the ground on.
    if (battle) {
        uint32_t *last = ground + 111 * TransformWidth, common = last[0];
        for (int x = 0, most = 0; x < TransformWidth; x += 4) {
            int same = 0;
            for (int i = 0; i < TransformWidth; i++) same += last[i] == last[x];
            if (same > most) { most = same; common = last[x]; }
        }
        for (int at = 112 * TransformWidth; at < Pixels; at++) if (sign[at]) ground[at] = common;
    }
    return true;
}

static float settle(float near, int scroll) {
    float part = (scroll & 15) / 16.f;
    return roundf(near - part) + part;
}

bool transformSpot(float *x, float *z) {
    const GameReadPort *reader = gameReadFrame();
    if (!reader || reader->word(0x030022c4) != emeraldAddress(0x08085e5d)) return false;
    unsigned save = reader->word(0x03005d8c);
    if (save < 0x02000000 || save >= 0x02040000) return false;
    *x = (int16_t)reader->half(save);
    *z = (int16_t)reader->half(save + 2);
    return true;
}
bool transformField(TransformPicture *out, uint32_t *ground, uint32_t *cast, uint32_t *sign) {
    const GameReadPort *reader = gameReadFrame();
    if (!reader || reader->word(0x030022c4) != emeraldAddress(0x08085e5d)) return false;
    unsigned save = reader->word(0x03005d8c);
    if (save < 0x02000000 || save >= 0x02040000) return false;
    float px = (int16_t)reader->half(save), pz = (int16_t)reader->half(save + 2);
    Claim claims[TransformCards];
    memset(out, 0, sizeof(*out));
    for (unsigned i = 0; i < 16; i++) {
        unsigned o = 0x02037350 + 36*i, slot = reader->byte(o + 4);
        if (!(reader->byte(o) & 1) || slot >= 64) continue;
        unsigned s = 0x02020630 + 68*slot;
        if ((reader->byte(o + 1) & 32) || (reader->byte(s + 62) & 4)) continue;
        int x = (int16_t)reader->half(o + 16) - 7, z = (int16_t)reader->half(o + 18) - 7;
        int dx = x + 7 - (int16_t)reader->half(o + 20), dz = z + 7 - (int16_t)reader->half(o + 22);
        float t = 1;
        if (abs(dx) + abs(dz) == 1)
            t = ((((int16_t)reader->half(s + 32) - 8) * dx + (int16_t)reader->half(s + 34) * dz) & 15) / 16.f;
        TransformCard *card = out->cards + out->count;
        card->id = reader->byte(o + 8);
        card->x = x - dx * (1 - t);
        card->z = z - dz * (1 - t);
        unsigned c = reader->half(s + 4);
        claims[out->count++] = (Claim){ c & 1023, c >> 12, 0, 0 };
        if (card->id == 255 && fabsf(card->x - px) < 1.6f && fabsf(card->z - pz) < 1.6f) {
            px = card->x;
            pz = card->z;
        }
    }
    // The finished picture knows its own scroll. Take the fraction from there.
    out->x = settle(px, gameReadRawHalf(0x04000014));
    out->z = settle(pz, gameReadRawHalf(0x04000016) - 8);
    for (int i = 0; i < out->count; i++) {
        claims[i].x = 120 + 16 * (out->cards[i].x - out->x);
        claims[i].y = 72 + 16 * (out->cards[i].z - out->z);
    }
    return peel(out, claims, false, ground, cast, sign);
}

// Every row of a battle backdrop is one colour from side to side, apart from the
// two platforms. Whatever differs belongs to the nearer of them.
static void discs(const TransformPicture *p, uint32_t *ground, uint32_t *bare, int disc[8]) {
    enum { W = TransformWidth, H = 112 };
    for (int i = 0; i < 8; i++) disc[i] = i % 4 < 2 ? 1000 : -1000;
    for (int y = 0; y < TransformHeight; y++) {
        uint32_t *row = ground + y * W, plain = row[0];
        for (int x = 0, most = 0; x < W; x += 6) {
            int same = 0;
            for (int i = 0; i < W; i += 2) same += (row[i] ^ row[x]) << 8 == 0;
            if (same > most) { most = same; plain = row[x]; }
        }
        for (int x = 0; x < W; x++) {
            bare[y * W + x] = plain | 0xff000000u;
            row[x] &= 0xffffff;
            if (y >= H || row[x] == (plain & 0xffffff)) continue;
            for (int k = 0; k < p->count && k < 2; k++) {
                const TransformCard *c = p->cards + k;
                if (c->right <= c->left || y < c->bottom - 26 || y > c->bottom + 22 ||
                    fabsf(x - (c->left + c->right) / 2) > 72) continue;
                int *d = disc + 4 * k;
                row[x] |= (uint32_t)(k + 1) << 24;
                if (x < d[0]) d[0] = x;
                if (y < d[1]) d[1] = y;
                if (x + 1 > d[2]) d[2] = x + 1;
                if (y + 1 > d[3]) d[3] = y + 1;
                break;
            }
        }
    }
}

bool transformBattle(TransformPicture *out, uint32_t *ground, uint32_t *cast, uint32_t *sign,
                     uint32_t *bare, int disc[8]) {
    const GameReadPort *reader = gameReadFrame();
    if (!reader || reader->word(0x030022c4) != emeraldAddress(0x08038421)) return false;
    Claim claims[TransformCards];
    memset(out, 0, sizeof(*out));
    unsigned count = reader->byte(0x0202406c);
    for (unsigned i = 0; i < count && i < 4; i++) {
        unsigned slot = reader->byte(0x020241e4 + i);
        if (slot >= 64) continue;
        unsigned s = 0x02020630 + 68*slot;
        if (!(reader->byte(s + 62) & 1)) continue;
        unsigned c = reader->half(s + 4);
        TransformCard *card = out->cards + out->count;
        card->id = i;
        card->x = (int16_t)reader->half(s + 32) + (int16_t)reader->half(s + 36);
        card->z = (int16_t)reader->half(s + 34) + (int16_t)reader->half(s + 38);
        claims[out->count++] = (Claim){ c & 1023, c >> 12, card->x, card->z };
    }
    if (!peel(out, claims, true, ground, cast, sign)) return false;
    discs(out, ground, bare, disc);
    return true;
}
