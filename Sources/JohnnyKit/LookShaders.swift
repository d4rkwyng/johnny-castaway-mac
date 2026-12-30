//
//  Johnny Castaway — the shaders behind the looks, for PictureScreen.
//
//  They are compiled when a look is first used: the Command Line Tools, which
//  are enough to build the Mac app, have no Metal compiler.
//

enum LookShaders {
    static let source = """
#include <metal_stdlib>
using namespace metal;

// Every pass draws one triangle over its whole target. Positions are pixels.
vertex float4 cover(uint number [[vertex_id]]) {
    float2 corner = float2(number == 1 ? 3.0f : -1.0f, number == 2 ? 3.0f : -1.0f);
    return float4(corner.x, corner.y, 0, 1);
}

static int2 inside(texture2d<float> source, int2 place) {
    return clamp(place, int2(0), int2(source.get_width() - 1, source.get_height() - 1));
}

static float4 at(texture2d<float> source, int2 place, int x, int y) {
    int2 spot = place;
    spot.x += x;
    spot.y += y;
    return source.read(uint2(inside(source, spot)));
}

// MARK: MMPX, doubles the size
// Copyright 2020 Morgan McGuire & Mara Gagiu, MIT license.

static bool same(float4 a, float4 b) { return all(a == b); }
static float weight(float4 color) { return color.r + color.g + color.b; }

fragment float4 mmpx(float4 position [[position]], texture2d<float> source [[texture(0)]]) {
    int2 target = int2(position.xy);
    int2 p = target / 2;
    bool isRight = (target.x & 1) != 0, isLow = (target.y & 1) != 0;
#define T(x, y) at(source, p, x, y)
    float4 A = T(-1, -1), B = T(0, -1), C = T(1, -1);
    float4 D = T(-1, 0), E = T(0, 0), F = T(1, 0);
    float4 G = T(-1, 1), H = T(0, 1), I = T(1, 1);
    if (same(A, E) && same(B, E) && same(C, E) && same(D, E) && same(F, E) && same(G, E) && same(H, E) && same(I, E))
        return E;
    float4 J = E, K = E, L = E, M = E;
    float4 P = T(0, -2), S = T(0, 2), Q = T(-2, 0), R = T(2, 0);
    float Bl = weight(B), Dl = weight(D), El = weight(E), Fl = weight(F), Hl = weight(H);
    bool AE = same(A, E), CE = same(C, E), GE = same(G, E), IE = same(I, E);
    bool BE = same(B, E), DE = same(D, E), FE = same(F, E), HE = same(H, E);
    bool PE = same(P, E), QE = same(Q, E), RE = same(R, E), SE = same(S, E);
    bool DB = same(D, B), DH = same(D, H), DF = same(D, F), BF = same(B, F), BH = same(B, H), HF = same(H, F);

    // Diagonals
    if (DB && !DH && !DF && (El >= Dl || AE) && (AE || CE || GE) && (El < Dl || !same(A, D) || !PE || !QE)) J = D;
    if (BF && !DB && !BH && (El >= Bl || CE) && (AE || CE || IE) && (El < Bl || !same(C, B) || !PE || !RE)) K = B;
    if (DH && !HF && !BH && (El >= Hl || GE) && (AE || GE || IE) && (El < Hl || !same(G, H) || !SE || !QE)) L = H;
    if (HF && !BF && !DF && (El >= Fl || IE) && (CE || GE || IE) && (El < Fl || !same(I, H) || !RE || !SE)) M = F;

    // Where lines meet
    if (!FE && CE && IE && DE && QE && BF && HF && !same(F, T(3, 0))) { K = F; M = F; }
    if (!DE && AE && GE && FE && RE && DB && DH && !same(D, T(-3, 0))) { J = D; L = D; }
    if (!HE && GE && IE && BE && PE && DH && HF && !same(H, T(0, 3))) { L = H; M = H; }
    if (!BE && AE && CE && HE && SE && DB && BF && !same(B, T(0, -3))) { J = B; K = B; }
    if (Bl < El && GE && HE && IE && SE && !AE && !DE && !CE && !FE) { J = B; K = B; }
    if (Hl < El && AE && BE && CE && PE && !DE && !GE && !IE && !FE) { L = H; M = H; }
    if (Fl < El && AE && DE && GE && QE && !BE && !CE && !IE && !HE) { K = F; M = F; }
    if (Dl < El && CE && FE && IE && RE && !BE && !AE && !GE && !HE) { J = D; L = D; }

    // Slopes of one in two
    if (!BH) {
        if (!same(H, A) && !HE && !same(H, C)) {
            if (same(H, G) && HF && same(H, R) && !DH && !same(H, T(2, -1))) L = M;
            if (same(H, I) && DH && same(H, Q) && !HF && !same(H, T(-2, -1))) M = L;
        }
        if (!same(B, I) && !same(B, G) && !BE) {
            if (same(B, A) && BF && same(B, R) && !DB && !same(B, T(2, 1))) J = K;
            if (same(B, C) && DB && same(B, Q) && !BF && !same(B, T(-2, 1))) K = J;
        }
    }
    if (!DF) {
        if (!same(D, I) && !DE && !same(D, C)) {
            if (same(D, A) && DH && same(D, S) && !DB && !same(D, T(1, 2))) J = L;
            if (same(D, G) && DB && same(D, P) && !DH && !same(D, T(1, -2))) L = J;
        }
        if (!FE && !same(F, A) && !same(F, G)) {
            if (same(F, C) && HF && same(F, S) && !BF && !same(F, T(-1, 2))) K = M;
            if (same(F, I) && BF && same(F, P) && !HF && !same(F, T(-1, -2))) M = K;
        }
    }
#undef T
    return isLow ? (isRight ? M : L) : (isRight ? K : J);
}

// MARK: ScaleFX, triples the size
// Copyright (c) 2016 Sp00kyFox, MIT license.

// http://www.compuphase.com/cmetric.htm
static float difference(float4 a, float4 b) {
    float r = 0.5f * (a.r + b.r);
    float4 d = a - b;
    return sqrt((2 + r) * d.r * d.r + 4 * d.g * d.g + (3 - r) * d.b * d.b) / 3;
}

/// Differences to the pixels at the upper left, above, at the upper right and
/// on the right.
fragment float4 scalefx_metric(float4 position [[position]], texture2d<float> source [[texture(0)]]) {
    int2 p = int2(position.xy);
    float4 E = at(source, p, 0, 0);
    return float4(
        difference(E, at(source, p, -1, -1)), difference(E, at(source, p, 0, -1)),
        difference(E, at(source, p, 1, -1)), difference(E, at(source, p, 1, 0)));
}

static float strength(float d, float2 a, float2 b) {
    float diff = a.x - a.y;
    float one = max(0.5f - d, 0.0f) / 0.5f;
    float two = clamp((1 - d) + (min(a.x, b.x) + a.x > min(a.y, b.y) + a.y ? diff : -diff), 0.0f, 1.0f);
    return one * two * a.x * a.y;
}

/// How much each corner asks to be cut: upper left, upper right, lower right,
/// lower left.
fragment float4 scalefx_strength(float4 position [[position]], texture2d<float> metric [[texture(0)]]) {
    int2 p = int2(position.xy);
#define T(x, y) at(metric, p, x, y)
    float4 A = T(-1, -1), B = T(0, -1), D = T(-1, 0), E = T(0, 0), F = T(1, 0);
    float4 G = T(-1, 1), H = T(0, 1), I = T(1, 1);
    return float4(
        strength(D.z, float2(D.w, E.y), float2(A.w, D.y)), strength(F.x, float2(E.w, E.y), float2(B.w, F.y)),
        strength(H.z, float2(E.w, H.y), float2(H.w, I.y)), strength(H.x, float2(D.w, H.y), float2(G.w, G.y)));
#undef T
}

/// Of the four corners that meet at a point, the ones that win.
static float4 junction(float4 s, float4 a, float4 b, float4 c, float4 d, thread float4 &strengths) {
    strengths = s;
    float4 m = 2 * float4(a.y, b.y, c.y, d.y) - float4(a.x, b.x, c.x, d.x) - float4(a.z, b.z, c.z, d.z);
    float4 r;
    for (int i = 0; i < 4; i++) {
        float next = m[(i + 1) & 3], last = m[(i + 3) & 3], across = m[(i + 2) & 3];
        r[i] = m[i] >= 0 && ((next <= 0 && last <= 0) || m[i] + across >= next + last) ? 1 : 0;
    }
    return r;
}

static float cut(float4 j, float4 s, int own) {
    // own: the corner of this pixel at the junction.
    int next = (own + 1) & 3, across = (own + 2) & 3, last = (own + 3) & 3;
    if (j[own] > 0) return 1;
    return j[next] <= 0 && j[last] <= 0 && s[own] > 0 && (j[across] > 0 || s[across] + s[own] >= s[next] + s[last]) ? 1 : 0;
}

static bool isClear(float2 corner, float2 a, float2 b) {
    return corner.x >= max(min(a.x, a.y), min(b.x, b.y)) && corner.y >= max(min(a.x, b.y), min(b.x, a.y));
}

/// 16 answers in one number: which corners are cut, which have a level edge,
/// which an upright one, and which lie more level than upright.
fragment float4 scalefx_edges(
    float4 position [[position]], texture2d<float> strengths [[texture(0)]], texture2d<float> metric [[texture(1)]]
) {
    int2 p = int2(position.xy);
#define T(x, y) at(metric, p, x, y)
    float4 A = T(-1, -1), B = T(0, -1), D = T(-1, 0), E = T(0, 0), F = T(1, 0);
    float4 G = T(-1, 1), H = T(0, 1), I = T(1, 1);
#undef T
#define T(x, y) at(strengths, p, x, y)
    float4 As = T(-1, -1), Bs = T(0, -1), Cs = T(1, -1), Ds = T(-1, 0), Es = T(0, 0), Fs = T(1, 0);
    float4 Gs = T(-1, 1), Hs = T(0, 1), Is = T(1, 1);
#undef T
    float4 sx, sy, sz, sw;
    float4 jx = junction(float4(As.z, Bs.w, Es.x, Ds.y), As.yzwx, Bs.zwxy, Es.wxyz, Ds.xyzw, sx);
    float4 jy = junction(float4(Bs.z, Cs.w, Fs.x, Es.y), Bs.yzwx, Cs.zwxy, Fs.wxyz, Es.xyzw, sy);
    float4 jz = junction(float4(Es.z, Fs.w, Is.x, Hs.y), Es.yzwx, Fs.zwxy, Is.wxyz, Hs.xyzw, sz);
    float4 jw = junction(float4(Ds.z, Es.w, Hs.x, Gs.y), Ds.yzwx, Es.zwxy, Hs.wxyz, Gs.xyzw, sw);

    float4 r = float4(cut(jx, sx, 2), cut(jy, sy, 3), cut(jz, sz, 0), cut(jw, sw, 1));
    float4 sure = float4(jx.z, jy.w, jz.x, jw.y);
    float4 h = float4(min(D.w, A.w), min(E.w, B.w), min(E.w, H.w), min(D.w, G.w));
    float4 v = float4(min(E.y, D.y), min(E.y, F.y), min(H.y, I.y), min(H.y, G.y));
    float4 h2 = float4(D.w, E.w, E.w, D.w), v2 = float4(E.y, E.y, H.y, H.y);
    bool clear[4] = {
        isClear(float2(D.z, E.x), float2(D.w, E.y), float2(A.w, D.y)),
        isClear(float2(F.x, E.z), float2(E.w, E.y), float2(B.w, F.y)),
        isClear(float2(H.z, I.x), float2(E.w, H.y), float2(H.w, I.y)),
        isClear(float2(H.x, G.z), float2(D.w, H.y), float2(G.w, G.y)),
    };
    uint bits = 0;
    for (int i = 0; i < 4; i++) {
        // Single pixels and the ends of lines
        bool isCut = r[i] > 0 && (sure[i] > 0 || !(r[(i + 3) & 3] > 0 && r[(i + 1) & 3] > 0));
        if (isCut) bits |= 1u << i;
        if (h[i] < v[i] && clear[i]) bits |= 16u << i;
        if (h[i] > v[i] && clear[i]) bits |= 256u << i;
        if (h[i] + h2[i] > v[i] + v2[i]) bits |= 4096u << i;
    }
    return float4(float(bits & 255) / 255, float(bits >> 8) / 255, 0, 1);
}

struct Edges {
    uint bits;
    bool c(int i) const { return (bits >> i & 1) != 0; }
    bool h(int i) const { return (bits >> (4 + i) & 1) != 0; }
    bool v(int i) const { return (bits >> (8 + i) & 1) != 0; }
    bool o(int i) const { return (bits >> (12 + i) & 1) != 0; }
};

static Edges edgesAt(texture2d<float> edges, int2 p, int x, int y) {
    float4 raw = at(edges, p, x, y);
    Edges e;
    e.bits = uint(raw.r * 255 + 0.5f) | uint(raw.g * 255 + 0.5f) << 8;
    return e;
}

/// Each pixel becomes three by three, and those take their color from it or
/// from one of the eight around it that are up to two steps away.
fragment float4 scalefx(
    float4 position [[position]], texture2d<float> edges [[texture(0)]], texture2d<float> source [[texture(1)]]
) {
    int2 target = int2(position.xy);
    int2 p = target / 3;
    int fx = target.x - p.x * 3, fy = target.y - p.y * 3;
#define T(x, y) edgesAt(edges, p, x, y)
    Edges E = T(0, 0);
    if ((fx == 1 && fy == 1)) return at(source, p, 0, 0);
    Edges D = T(-1, 0), D0 = T(-2, 0), D1 = T(-3, 0), F = T(1, 0), F0 = T(2, 0), F1 = T(3, 0);
    Edges B = T(0, -1), B0 = T(0, -2), B1 = T(0, -3), H = T(0, 1), H0 = T(0, 2), H1 = T(0, 3);
#undef T
    const int x = 0, y = 1, z = 2, w = 3;

    bool l1x = E.c(x), l1y = E.c(y), l1z = E.c(z), l1w = E.c(w);

    bool l2xx = E.c(x) && E.h(y) && D.c(z), l2xy = E.c(y) && E.h(x) && F.c(w);
    bool l2yx = E.c(y) && E.v(z) && B.c(w), l2yy = E.c(z) && E.v(y) && H.c(x);
    bool l2zx = E.c(w) && E.h(z) && D.c(y), l2zy = E.c(z) && E.h(w) && F.c(x);
    bool l2wx = E.c(x) && E.v(w) && B.c(z), l2wy = E.c(w) && E.v(x) && H.c(y);

    bool l3xx = l2xy && D.h(y) && D.h(x) && F.h(z), l3xy = l2wy && B.v(w) && B.v(x) && H.v(z);
    bool l3yx = l2xx && F.h(x) && F.h(y) && D.h(w), l3yy = l2yy && B.v(z) && B.v(y) && H.v(w);
    bool l3zx = l2zx && F.h(w) && F.h(z) && D.h(x), l3zy = l2yx && H.v(y) && H.v(z) && B.v(x);
    bool l3wx = l2zy && D.h(z) && D.h(w) && F.h(y), l3wy = l2wx && H.v(x) && H.v(w) && B.v(y);

    bool l4xx = D.c(x) && D.h(y) && E.h(x) && E.h(y) && F.h(x) && F.h(y) && D0.c(z) && D0.h(w);
    bool l4xy = B.c(x) && B.v(w) && E.v(x) && E.v(w) && H.v(x) && H.v(w) && B0.c(z) && B0.v(y);
    bool l4yx = F.c(y) && F.h(x) && E.h(y) && E.h(x) && D.h(y) && D.h(x) && F0.c(w) && F0.h(z);
    bool l4yy = B.c(y) && B.v(z) && E.v(y) && E.v(z) && H.v(y) && H.v(z) && B0.c(w) && B0.v(x);
    bool l4zx = F.c(z) && F.h(w) && E.h(z) && E.h(w) && D.h(z) && D.h(w) && F0.c(x) && F0.h(y);
    bool l4zy = H.c(z) && H.v(y) && E.v(z) && E.v(y) && B.v(z) && B.v(y) && H0.c(x) && H0.v(w);
    bool l4wx = D.c(w) && D.h(z) && E.h(w) && E.h(z) && F.h(w) && F.h(z) && D0.c(y) && D0.h(x);
    bool l4wy = H.c(w) && H.v(x) && E.v(w) && E.v(x) && B.v(w) && B.v(x) && H0.c(y) && H0.v(z);

    bool l5xx = l4xx && F0.h(x) && F0.h(y) && D1.h(z) && D1.h(w), l5xy = l4yx && D0.h(y) && D0.h(x) && F1.h(w) && F1.h(z);
    bool l5yx = l4yy && H0.v(y) && H0.v(z) && B1.v(w) && B1.v(x), l5yy = l4zy && B0.v(z) && B0.v(y) && H1.v(x) && H1.v(w);
    bool l5zx = l4wx && F0.h(w) && F0.h(z) && D1.h(y) && D1.h(x), l5zy = l4zx && D0.h(z) && D0.h(w) && F1.h(x) && F1.h(y);
    bool l5wx = l4xy && H0.v(x) && H0.v(w) && B1.v(z) && B1.v(y), l5wy = l4wy && B0.v(w) && B0.v(x) && H1.v(y) && H1.v(z);

    bool l6xx = l5xy && D1.h(y) && D1.h(x), l6xy = l5wy && B1.v(w) && B1.v(x);
    bool l6yx = l5xx && F1.h(x) && F1.h(y), l6yy = l5yy && B1.v(z) && B1.v(y);
    bool l6zx = l5zx && F1.h(w) && F1.h(z), l6zy = l5yx && H1.v(y) && H1.v(z);
    bool l6wx = l5zy && D1.h(z) && D1.h(w), l6wy = l5wx && H1.v(x) && H1.v(w);

    // 0 stays, 1 and 2 are on the left, 3 and 4 on the right, 5 and 6 above, 7 and 8 below.
    int from = 0;
    // A star or a drop of water has all its corners cut, and would nearly vanish.
    bool isDot = l1x && l1y && l1z && l1w;
    if (isDot && (fx == 1 || fy == 1)) return at(source, p, 0, 0);
    if (fy == 0 && fx == 0) {
        from = ((l1x && E.o(x)) || (l3xx && E.o(y)) || (l4xx && D.o(x)) || (l6xx && F.o(y))) ? 5
            : (l1x || (l3xy && !E.o(w)) || (l4xy && !B.o(x)) || (l6xy && !H.o(w))) ? 1
            : l3xx ? 3 : l3xy ? 7 : l4xx ? 2 : l4xy ? 6 : l6xx ? 4 : l6xy ? 8 : 0;
    } else if (fy == 0 && fx == 2) {
        from = ((l1y && E.o(y)) || (l3yx && E.o(x)) || (l4yx && F.o(y)) || (l6yx && D.o(x))) ? 5
            : (l1y || (l3yy && !E.o(z)) || (l4yy && !B.o(y)) || (l6yy && !H.o(z))) ? 3
            : l3yx ? 1 : l3yy ? 7 : l4yx ? 4 : l4yy ? 6 : l6yx ? 2 : l6yy ? 8 : 0;
    } else if (fy == 2 && fx == 2) {
        from = ((l1z && E.o(z)) || (l3zx && E.o(w)) || (l4zx && F.o(z)) || (l6zx && D.o(w))) ? 7
            : (l1z || (l3zy && !E.o(y)) || (l4zy && !H.o(z)) || (l6zy && !B.o(y))) ? 3
            : l3zx ? 1 : l3zy ? 5 : l4zx ? 4 : l4zy ? 8 : l6zx ? 2 : l6zy ? 6 : 0;
    } else if (fy == 2 && fx == 0) {
        from = ((l1w && E.o(w)) || (l3wx && E.o(z)) || (l4wx && D.o(w)) || (l6wx && F.o(z))) ? 7
            : (l1w || (l3wy && !E.o(x)) || (l4wy && !H.o(w)) || (l6wy && !B.o(x))) ? 1
            : l3wx ? 3 : l3wy ? 5 : l4wx ? 2 : l4wy ? 8 : l6wx ? 4 : l6wy ? 6 : 0;
    } else if (fy == 0) {
        from = ((l2xx && E.o(x)) || (l2xy && E.o(y)) || (l5xx && D.o(x)) || (l5xy && F.o(y))) ? 5
            : l2xx ? 1 : l2xy ? 3 : l5xx ? 2 : l5xy ? 4
            : (E.c(x) && D.c(z) && E.c(y) && F.c(w)) ? (E.o(x) ? (E.o(y) ? 5 : 3) : 1) : 0;
    } else if (fx == 2) {
        from = ((l2yx && !E.o(y)) || (l2yy && !E.o(z)) || (l5yx && !B.o(y)) || (l5yy && !H.o(z))) ? 3
            : l2yx ? 5 : l2yy ? 7 : l5yx ? 6 : l5yy ? 8
            : (E.c(y) && B.c(w) && E.c(z) && H.c(x)) ? (!E.o(y) ? (!E.o(z) ? 3 : 7) : 5) : 0;
    } else if (fy == 2) {
        from = ((l2zx && E.o(w)) || (l2zy && E.o(z)) || (l5zx && D.o(w)) || (l5zy && F.o(z))) ? 7
            : l2zx ? 1 : l2zy ? 3 : l5zx ? 2 : l5zy ? 4
            : (E.c(z) && F.c(x) && E.c(w) && D.c(y)) ? (E.o(z) ? (E.o(w) ? 7 : 1) : 3) : 0;
    } else {
        from = ((l2wx && !E.o(x)) || (l2wy && !E.o(w)) || (l5wx && !B.o(x)) || (l5wy && !H.o(w))) ? 1
            : l2wx ? 5 : l2wy ? 7 : l5wx ? 6 : l5wy ? 8
            : (E.c(w) && H.c(y) && E.c(x) && B.c(z)) ? (!E.o(w) ? (!E.o(x) ? 1 : 5) : 7) : 0;
    }
    int away = (from & 1) != 0 ? 1 : 2;
    if (from == 0) return at(source, p, 0, 0);
    if (from <= 2) return at(source, p, -away, 0);
    if (from <= 4) return at(source, p, away, 0);
    return from <= 6 ? at(source, p, 0, -away) : at(source, p, 0, away);
}

// MARK: Onto the screen

struct Screen {
    /// Where the picture is, in pixels: left, top, width, height.
    float4 frame;
};

/// The average color of the area that a pixel covers, so that edges stay
/// sharp at any size without some pixels looking wider than others.
fragment float4 present(
    float4 position [[position]], constant Screen &screen [[buffer(0)]], texture2d<float> picture [[texture(0)]],
    sampler smooth [[sampler(0)]]
) {
    float2 size = float2(float(picture.get_width()), float(picture.get_height()));
    float2 step = size / screen.frame.zw;
    float2 center = (position.xy - screen.frame.xy) * step;
    // Two samples each way. Each is exact for up to one pixel of the picture.
    float2 reach = step * 0.5f;
    float4 sum = float4(0, 0, 0, 0);
    for (int i = 0; i < 4; i++) {
        float2 middle = center + reach * float2((i & 1) != 0 ? 0.5f : -0.5f, (i & 2) != 0 ? 0.5f : -0.5f);
        float2 edge = floor(middle + 0.5f);
        float2 share = clamp((middle - edge) / max(reach, 0.0001f), -0.5f, 0.5f);
        sum += picture.sample(smooth, (edge + share) / size);
    }
    return sum * 0.25f;
}

/// A quarter of the size, for the glow.
fragment float4 shrink(float4 position [[position]], texture2d<float> picture [[texture(0)]], sampler smooth [[sampler(0)]]) {
    float2 size = float2(float(picture.get_width()), float(picture.get_height()));
    float4 sum = float4(0, 0, 0, 0);
    for (int i = 0; i < 4; i++) {
        float2 spot = position.xy * 4 + float2((i & 1) != 0 ? 1.0f : -1.0f, (i & 2) != 0 ? 1.0f : -1.0f);
        sum += picture.sample(smooth, spot / size);
    }
    return sum * 0.25f;
}

static float4 blur(float4 position, texture2d<float> picture, int x, int y) {
    int2 p = int2(position.xy);
    float4 sum = at(picture, p, 0, 0);
    float total = 1;
    for (int i = 1; i <= 6; i++) {
        float share = exp(-float(i * i) / 12);
        sum += (at(picture, p, i * x, i * y) + at(picture, p, -i * x, -i * y)) * share;
        total += 2 * share;
    }
    return sum / total;
}
fragment float4 blur_across(float4 position [[position]], texture2d<float> picture [[texture(0)]]) {
    return blur(position, picture, 1, 0);
}
fragment float4 blur_down(float4 position [[position]], texture2d<float> picture [[texture(0)]]) {
    return blur(position, picture, 0, 1);
}

/// A monitor of 1992: each line is a soft beam, its light spills into the
/// surroundings, and the colors come from thin red, green and blue stripes.
/// All parts leave the average brightness as it is.
fragment float4 monitor(
    float4 position [[position]], constant Screen &screen [[buffer(0)]], texture2d<float> picture [[texture(0)]],
    texture2d<float> glow [[texture(1)]], sampler smooth [[sampler(0)]]
) {
    float2 size = float2(float(picture.get_width()), float(picture.get_height()));
    float2 place = (position.xy - screen.frame.xy) / screen.frame.zw;
    float2 spot = place * size;
    float pixels = screen.frame.w / size.y; // per line
    float soft = 0.29f / (pixels * pixels); // what a pixel averages anyway
    int2 p = int2(floor(spot));
    float4 sum = float4(0, 0, 0, 0);
    for (int y = -1; y <= 1; y++) {
        float4 line = float4(0, 0, 0, 0);
        float total = 0;
        for (int x = -2; x <= 2; x++) {
            float away = float(p.x + x) + 0.5f - spot.x;
            float share = exp(-away * away / (2 * 0.26f));
            line += at(picture, p, x, y) * share;
            total += share;
        }
        line = line / total;
        // Bright beams are wider.
        float4 width = 0.05f + 0.06f * sqrt(line) + soft * 0.3f;
        float away = float(p.y + y) + 0.5f - spot.y;
        sum += line * exp(-away * away / (2 * width)) / sqrt(6.2832f * width);
    }
    float4 color = mix(sum, glow.sample(smooth, place), 0.07f);
    // The stripes need about three pixels of the screen per line to be seen as such.
    float strength = 0.22f * clamp(pixels - 1.5f, 0.0f, 1.0f);
    int stripe = int(position.x) % 3;
    color *= float4(stripe == 0 ? 1 + 2 * strength : 1 - strength, stripe == 1 ? 1 + 2 * strength : 1 - strength,
        stripe == 2 ? 1 + 2 * strength : 1 - strength, 1);
    // Darker towards the corners
    float2 out = place * 2 - 1;
    color *= 1.06f - 0.2f * dot(out * out, out * out) * 0.5f;
    color.a = 1;
    return color;
}
"""
}
