// The drawing. Lengths in pixels. `Look` has the numbers, `IconRenderer` the order.
#include <metal_stdlib>
using namespace metal;
typedef texture2d<float, access::read> In;
typedef texture2d<float, access::write> Out;

// ---- How far a pixel lies inside a shape, and the way out of it

// Each pixel at the outline knows where the outline runs through it.
// `ends`: whether the shape ends at the canvas's top, right, bottom and left, and how far beyond it; -1: it goes on there.
static float alpha(In shape, int2 at, float4 ends) {
    int2 end = int2(shape.get_width(), shape.get_height()) - 1;
    bool out = (at.y < 0 && ends[0] >= 0) || (at.x > end.x && ends[1] >= 0) || (at.y > end.y && ends[2] >= 0) || (at.x < 0 && ends[3] >= 0);
    return out ? 0 : shape.read(uint2(clamp(at, int2(0), end))).a;
}
// The way into the shape, and across a straight edge that way round how far the middle of a pixel is from it which it covers this much, and back.
static float2 uphill(thread const float (&v)[9]) {
    float2 g = float2(v[2] + 2 * v[5] + v[8] - v[0] - 2 * v[3] - v[6], v[6] + 2 * v[7] + v[8] - v[0] - 2 * v[1] - v[2]) / 8;
    return g / max(length(g), 0.001);
}
static float away(float cover, float2 g) {
    float2 n = abs(g); float most = max(n.x, n.y), least = min(n.x, n.y), part = min(cover, 1 - cover);
    float d = part < 0.5 * least / max(most, 0.001) ? 0.5 * (most + least) - sqrt(2 * most * least * part) : (0.5 - part) * most;
    return cover >= 0.5 ? d : -d;
}
static float covered(float d, float2 g) {
    float2 n = abs(g); float most = max(n.x, n.y), least = min(n.x, n.y), end = 0.5 * (most + least), e = min(abs(d), end);
    float part = e <= 0.5 * (most - least) ? 0.5 - e / most : (end - e) * (end - e) / (2 * most * least);
    return d >= 0 ? 1 - part : part;
}
// How much of a pixel the shape covers. Where a drawing puts two pieces side by side, as a line around a shape that is cut along it, the
// pixels between them come out covered less than they are. Next to the outline that would pass for the outline itself and shift it to and
// fro: there the pixel further out tells how much it should be. (Not in a bitmap, whose own soft edges look the same.)
static float mended(In shape, int2 at, float4 ends) {
    float here = alpha(shape, at, ends); if (here <= 0.5 || here >= 0.998) return here;
    float v[9]; for (int i = 0; i < 9; i++) v[i] = alpha(shape, at + int2(i % 3, i / 3) - 1, ends);
    float2 g = uphill(v); int2 in = abs(g.x) >= abs(g.y) ? int2(g.x > 0 ? 1 : -1, 0) : int2(0, g.y > 0 ? 1 : -1);
    float out = alpha(shape, at - in, ends);
    if (out <= 0.002 || alpha(shape, at - 2 * in, ends) >= 0.5 || max(alpha(shape, at + in, ends), alpha(shape, at + 2 * in, ends)) < 0.998) return here;
    float should = covered(away(out, g) + max(abs(g.x), abs(g.y)), g);
    return should > here + 0.03 ? should : here;
}
struct Edge { float4 ends; int drawn; int mend; };
kernel void seed(uint2 p [[thread_position_in_grid]], constant Edge& u [[buffer(0)]], In shape [[texture(0)]], Out out [[texture(1)]]) {
    float4 ends = u.ends; int2 at = int2(p), end = int2(shape.get_width(), shape.get_height()) - 1; const int2 by[4] = { int2(1, 0), int2(-1, 0), int2(0, 1), int2(0, -1) };
    float here = alpha(shape, at, ends); bool in = here >= 0.5, on = false;
    for (int i = 0; i < 4; i++) on = on || (alpha(shape, at + by[i], ends) >= 0.5) != in;
    if (!on) { out.write(float4(-1e6), p); return; }
    // The outline runs through pixels partly covered whose neighbour lies on its other side, and between two that are all in and all out.
    float v[9]; for (int i = 0; i < 9; i++) { int2 q = at + int2(i % 3, i / 3) - 1; v[i] = u.mend ? mended(shape, q, ends) : alpha(shape, q, ends); }
    // On a half clear bitmap it runs where the alpha is a half, not where half of the pixel is covered: `level` of the way up to `full`.
    // (What is drawn from outlines counts as full; less than that is only thin there.)
    float full = 0; for (int i = 0; i < 9; i++) full = max(full, v[i]);
    if (full >= 0.998 || u.drawn) full = 1; else for (int i = 0; i < 9; i++) v[i] /= full;
    float level = 0.5 / full; here = v[4]; bool partly = here > 0.002 && here < 0.998; float4 next = float4(v[5], v[3], v[7], v[1]); on = false;
    for (int i = 0; i < 4; i++) on = on || ((next[i] >= level) != in && (partly || next[i] <= 0.002 || next[i] >= 0.998));
    if (!on) { out.write(float4(-1e6), p); return; }
    float2 g = uphill(v); float far = away(here, g) - away(level, g);
    if (here >= 0.99) far += max(max(at.y == 0 ? ends[0] : 0, at.x == end.x ? ends[1] : 0), max(at.y == end.y ? ends[2] : 0, at.x == 0 ? ends[3] : 0));
    out.write(float4(float2(p) + 0.5 - g * far, g), p);
}
kernel void jump(uint2 p [[thread_position_in_grid]], constant int& step [[buffer(0)]], In in [[texture(0)]], Out out [[texture(1)]]) {
    int2 size = int2(in.get_width(), in.get_height()); float2 here = float2(p) + 0.5; float4 best = in.read(p); float d = distance_squared(here, best.xy);
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        int2 q = int2(p) + int2(x, y) * step; if (any(q < 0) || any(q >= size)) continue;
        float4 s = in.read(uint2(q)); float e = distance_squared(here, s.xy); if (e < d) { d = e; best = s; }
    }
    out.write(best, p);
}

// ---- Light

struct Light { float2 toward; float unit; };
// One light's share: falls off from the edge (`step`: to a quarter and a clear end; one a pixel wide doesn't fall off, one of three
// all the way), and with the angle between edge and light. `unit`: a canvas unit in pixels.
static float lobe(float depth, float facing, float reach, float cosSpread, bool step, float bias, float unit, bool rim = false) {
    float t = saturate(depth / reach), r = step ? 1 - 0.75 * t * (rim ? 1 : smoothstep(1.0, 3.0, reach * unit)) : 1 - t;
    float l = r * saturate((facing - cosSpread) / (1 - cosSpread));
    return l / ((1 - l) * (1 / bias - 2) + 1) * saturate(max(reach * unit, 1.0) - depth * unit + 0.5);
}

// The angle's share of two equal lights from opposite ends together. Wide ones overlap at the sides, where they join as in Screen.
static float both(float to, float cosSpread) { return 1 - (1 - saturate((to - cosSpread) / (1 - cosSpread))) * (1 - saturate((-to - cosSpread) / (1 - cosSpread))); }

struct Around { float depth; float2 outward; };
static Around around(uint2 p, In field, float a) {
    // The outline is known where it crosses pixels: as short straight pieces there, else the way out would wobble.
    float4 f = field.read(p); float2 v = f.xy - (float2(p) + 0.5), along = float2(-f.w, f.z); v -= along * clamp(dot(v, along), -0.7, 0.7);
    float d = length(v); bool in = a >= 0.5;
    Around o; o.depth = in ? d : -d; o.outward = d > 1e-4 ? (in ? v : -v) / d : float2(0); return o;
}

// The way out as the light on a layer's edges takes it: where the depth falls between two points `reach` pixels to either side. (In
// narrow places and corners not the way to the nearest edge: the light of one side runs over into the other there.)
static float2 slope(uint2 p, In field, In shape, float reach) {
    int2 end = int2(shape.get_width(), shape.get_height()) - 1; int whole = int(reach); float v[4]; const int2 by[4] = { int2(-1, 0), int2(1, 0), int2(0, -1), int2(0, 1) };
    for (int i = 0; i < 4; i++) {
        uint2 q = uint2(clamp(int2(p) + by[i] * whole, int2(0), end)), r = uint2(clamp(int2(p) + by[i] * (whole + 1), int2(0), end));
        v[i] = mix(around(q, field, shape.read(q).a).depth, around(r, field, shape.read(r).a).depth, reach - whole);
    }
    float2 g = float2(v[0] - v[1], v[2] - v[3]); float l = length(g); return l > 1e-4 ? g / l : float2(0);
}

// ---- A group

static float3 mixed(int mode, float3 b, float3 s) {
    switch (mode) {
    case 1: return min(b, s);
    case 2: return b * s;
    case 3: return b + s - 1;
    case 4: return max(b, s);
    case 5: return b + s - b * s;
    case 6: return b + s;
    case 7: return select(1 - 2 * (1 - b) * (1 - s), 2 * b * s, b <= 0.5);
    case 8: return select(1 - 2 * (1 - b) * (1 - s), 2 * b * s, s <= 0.5);
    case 9: return (1 - 2 * s) * b * b + 2 * s * b;
    default: return s;
    }
}
struct Piece { float opacity; int mode; int grey; int masked; };
static float fade(constant float* f, float y) { float x = saturate(y) * 32; int i = min(int(x), 31); return mix(f[i], f[i + 1], x - i); }

// A layer over the group's layers so far: their colour and cover.
static float4 layered(Piece u, float4 a, float4 f) {
    // (A bitmap filled with a color is that color, blended whole and then seen through the bitmap. It only makes a difference to
    // the modes whose result isn't in proportion to the cover.)
    float mask = u.masked && a.a > 0 ? a.a : 1; a *= u.opacity / mask; if (u.grey) a.rgb = dot(a.rgb, float3(0.2126, 0.7152, 0.0722));   // (the fills and gradients are grey already, see Artwork)
    float3 c = a.rgb + (1 - a.a) * f.rgb;
    if (u.mode != 0 && a.a > 0.001 && f.a > 0.001) { float3 own = a.rgb / a.a; c += a.a * f.a * (mixed(u.mode, f.rgb / f.a, own) - own); }
    float cover = a.a + (1 - a.a) * f.a;
    if (u.mode == 3 || u.mode == 6) cover = min(a.a + f.a, 1.0);   // these two add their covers too
    if (u.mode == 3) c = cover - (f.a - f.rgb) - (a.a - a.rgb);
    // Soft Light keeps to sRGB where it draws; in Clear and Tinted the two that add are cut at black and white, though not in colour.
    if (u.mode == 9 ? a.a > 0.001 : u.grey && (u.mode == 3 || u.mode == 6)) c = clamp(c, 0.0, cover);
    return mix(f, float4(c, cover), mask);
}
kernel void addLayer(uint2 p [[thread_position_in_grid]], constant Piece& u [[buffer(0)]], In art [[texture(0)]], In fills [[texture(1)]], Out out [[texture(2)]]) {
    out.write(layered(u, art.read(p), fills.read(p)), p);
}

// Shapes that make one piece of glass.
kernel void join(uint2 p [[thread_position_in_grid]], In one [[texture(0)]], In all [[texture(1)]], Out out [[texture(2)]]) {
    out.write(float4(1 - (1 - one.read(p).a) * (1 - all.read(p).a)), p);
}

// A piece of glass's own light, over that of the glass under it. marks: sharp highlight, dark edge, soft highlight, dark band
// around it (on its own as it doesn't add to the dark of the groups below).
struct Glass { int darkEdges; float unit; float2 light; float sharp; float soft; float bright; float dark; float band; float spread; };   // (lengths in canvas units)
// Where a pixel lies in the glass, for its light; `cover`: how much of the light under it the glass hides there.
static Around edged(uint2 p, In field, In shape, float unit, thread float& cover) {
    float a = shape.read(p).a; Around s = around(p, field, a); s.outward = slope(p, field, shape, max(8 * unit, 1.0));   // (8 canvas units, at every size)
    // Where the edge runs along the pixels and covers less than half of them, those fade faster and the ones behind them count as nearer to it.
    float along = saturate(1 - 10 * min(abs(s.outward.x), abs(s.outward.y)));
    if (a >= 0.5 && s.depth > 0.5 && s.depth < 1) s.depth = mix(s.depth, max(1.35 * s.depth - 0.445, 0.5), along);
    cover = saturate(s.depth + 0.5); cover = mix(cover, min(cover, max(1.17 * cover - 0.087, 0.0)), along);
    return s;
}
// (`a`: how much of the pixel the shape covers.)
static float4 lit(Glass u, Around s, float a) {
    float d = s.depth / u.unit, to = dot(s.outward, u.light), side = abs(s.outward.x * u.light.y - s.outward.y * u.light.x), outside = 0;
    float sharp = u.bright * (lobe(d, to, u.sharp, 0, true, 0.5, u.unit) + lobe(d, -to, u.sharp, 0.5, true, 0.5, u.unit)), soft = lobe(d, to, u.soft, 0.5, false, 0.08, u.unit) + lobe(d, -to, u.soft, 0.5, false, 0.08, u.unit), dark = 0;
    if (u.darkEdges) dark = u.dark * lobe(d, side, u.sharp, u.spread, true, 0.2, u.unit);
    else side = (side - u.spread) / (1 - u.spread), outside = u.band * side / ((1 - side) * 3 + 1) * saturate((u.sharp + d) * u.unit + 0.5) * saturate(1.5 - s.depth) * (1 - a);   // a band of one strength around it (not inside a half clear shape)
    return float4(sharp, dark, soft, outside);
}
kernel void addGlass(uint2 p [[thread_position_in_grid]], constant Glass& u [[buffer(0)]], In shape [[texture(0)]], In field [[texture(1)]], In marks [[texture(2)]], Out out [[texture(3)]]) {
    float cover; Around s = edged(p, field, shape, u.unit, cover); float4 m = marks.read(p), n = lit(u, s, shape.read(p).a);
    m *= 1 - cover; out.write(float4(n.xyz * cover + m.xyz, max(m.w, n.w)), p);   // (as strong however clear the layer or its colours are)
}

// What a piece of glass shows of the picture below: bent along the way out of the shape. rgb: times how much of the pixel counts.
struct Lens { float strength; float reach; float inset; };   // in pixels; inset: how far from the edge it counts, for the blur (0: everywhere)
typedef texture2d<float, access::sample> Tex;
constexpr sampler smooth(coord::pixel, address::clamp_to_zero, filter::linear);
// Depth and way out for bending, evened over the pixels around: far from the edge a small wobble would bend into jagged lines.
kernel void ways(uint2 p [[thread_position_in_grid]], In field [[texture(0)]], In shape [[texture(1)]], Out out [[texture(2)]]) {
    Around here = around(p, field, shape.read(p).a); float2 way = 0; float depth = 0, sum = 0; int2 size = int2(field.get_width(), field.get_height());
    for (int y = -3; y <= 3; y++) for (int x = -3; x <= 3; x++) {
        int2 q = int2(p) + int2(x, y); if (any(q < 0) || any(q >= size)) continue;
        Around s = around(uint2(q), field, shape.read(uint2(q)).a); if (s.depth * here.depth <= 0) continue;
        float w = exp(-0.5 * float(x * x + y * y) / 2.25); way += w * s.outward; depth += w * (s.depth + dot(float2(x, y), s.outward)); sum += w;
    }
    float l = length(way);
    out.write(sum > 0 && l > 1e-4 ? float4(depth / sum, way / l, 1) : float4(here.depth, here.outward, 1), p);
}
kernel void look(uint2 p [[thread_position_in_grid]], constant Lens& u [[buffer(0)]], Tex below [[texture(0)]], In ways [[texture(1)]], Out out [[texture(2)]]) {
    float2 at = float2(p) + 0.5; float4 here = below.read(p);
    if (u.strength == 0) { out.write(here, p); return; }
    float4 v = ways.read(p); Around s; s.depth = v.x; s.outward = v.yz; float3 c = 0;
    for (int i = 0; i < 4; i++) {
        float2 o = float2(i & 1, i >> 1) * 0.5 - 0.25; float d = s.depth - dot(o, s.outward), t = saturate(d / u.reach);
        float bend = d <= 0 ? 0 : u.strength * (1 - sqrt(max(1 - (1 - t) * (1 - t), 0.0)));
        float4 q = below.sample(smooth, at + o - s.outward * bend); c += q.rgb + (1 - q.a) * here.rgb;   // past the canvas: as if not bent
    }
    float counts = u.inset > 0 ? saturate(s.depth - u.inset + 0.5) : 1;
    out.write(float4(c / 4, 1) * counts, p);
}
// The picture below with that in place, where the glass is.
kernel void addLook(uint2 p [[thread_position_in_grid]], In shown [[texture(0)]], In shape [[texture(1)]], In seen [[texture(2)]], Out out [[texture(3)]]) {
    float4 a = shown.read(p), b = seen.read(p); out.write(a.a > 1e-4 ? mix(b, float4(a.rgb / a.a, 1), shape.read(p).a) : b, p);
}

// How deep each pixel lies in the group's topmost glass there.
kernel void deepen(uint2 p [[thread_position_in_grid]], In field [[texture(0)]], In shape [[texture(1)]], In under [[texture(2)]], Out out [[texture(3)]]) {
    float d = around(p, field, shape.read(p).a).depth; float4 u = under.read(p); out.write(float4(d > -0.5 || u.y == 0 ? d : max(d, u.x), 1, 0, 0), p);   // (y: whether there is one)
}

// The ring inside the edge that casts a layer's shadow, in the layer's colour or black. (By the topmost glass's edge: where
// one glass lies on another of its group, the lower one casts a shadow there as well.)
struct Cast { float unit; float opacity; int colour; float bright; float ring; };
kernel void ring(uint2 p [[thread_position_in_grid]], constant Cast& u [[buffer(0)]], In art [[texture(0)]], In deep [[texture(1)]], Out out [[texture(2)]]) {
    float4 a = art.read(p); float d = deep.read(p).x, r = min(a.a, saturate(d + 0.5)) * saturate(u.ring * u.unit - d + 0.5) * u.opacity;   // (not the soft surroundings some pictures have)
    out.write(float4(u.colour && a.a > 0.001 ? a.rgb / a.a * u.bright * r : float3(0), r), p);
}
// (`onPlate`: beyond the canvas lies what the groups lie on, not nothing.)
struct Blur { int2 way; int reach; int shift; int onPlate; };
kernel void blur(uint2 p [[thread_position_in_grid]], constant Blur& u [[buffer(0)]], constant float* k [[buffer(1)]], In in [[texture(0)]], In plate [[texture(1)]], Out out [[texture(2)]]) {
    int2 end = int2(in.get_width(), in.get_height()) - 1; float4 s = 0;
    for (int i = -u.reach; i <= u.reach; i++) {
        int2 q = int2(p) + u.way * (i - u.shift), c = clamp(q, int2(0), end);
        if (all(q == c)) s += in.read(uint2(q)) * k[i + u.reach]; else if (u.onPlate) s += float4(plate.read(uint2(c)).rgb, 1) * k[i + u.reach];
    }
    out.write(s, p);
}
kernel void addShadow(uint2 p [[thread_position_in_grid]], In one [[texture(0)]], In all [[texture(1)]], Out out [[texture(2)]]) {
    float4 a = one.read(p); out.write(a + (1 - a.a) * all.read(p), p);
}

// The group onto the picture: its shadow, its fills with the group's blend mode, its highlights and dark edges.
struct Whole { float opacity; int mode; float fadeTop; float fadeHeight; float over; float veil; int multiplies; };
// A colour with its grey put between `black` and `white`, and a quarter more colourful.
static float3 vivid(float3 c, float black, float white) { float y = dot(c, float3(0.2126, 0.7152, 0.0722)); return black + (white - black) * y + 1.25 * (c - y); }
static float3 darkened(float3 c, float by) { return mix(c, vivid(c, -0.15, 0.7), by); }
static float3 undarkened(float3 c, float by) { float y = dot(c, float3(0.2126, 0.7152, 0.0722)); return (y + 0.15 * by) / (1 - 0.15 * by) + (c - y) / (1 + 0.25 * by); }
// The same in Clear, where the picture is a veil for whatever lies behind: how white (x), and how dark from shadows (y) and
// dark edges (z). Greys in, for all three.
static float4 veiled(Whole u, float4 below, float4 f, float4 s, float3 m, float keeps) {
    f.rgb *= u.veil;
    float b = (1 - s.a) * below.x, shade = s.a + (1 - s.a) * below.y, edge = below.z, c;
    if (u.mode == 6) c = b + keeps * clamp(f.r, 0.0, max(1 - b, 0.0));
    else c = (1 - f.a * keeps) * b + (f.a < 0.001 ? 0 : f.a * keeps * mixed(u.mode, float3(b), f.rgb / f.a).x);
    // Darkness blends as a light would that is white where nothing is dark: the fills' is white there.
    float a = f.a * keeps; float3 lit = 1 - float3(shade, edge, 0);
    if (u.mode == 6) lit += keeps * min(f.a, 1 - lit); else if (f.a >= 0.001) lit = (1 - a) * lit + a * mixed(u.mode, lit, float3(1));
    shade = 1 - lit.x; edge = max(1 - lit.y, m.y);
    c += m.x * (1 - c); c += m.z * (1 - c);
    return float4(c, shade, edge, 1);
}
// `below`: the picture, and how dark dark edges have made it (not in a veil, which keeps that itself); the same comes back.
static float4 grouped(Whole u, float4 below, float4 f, float4 m, float4 s, float keeps) {
    s *= u.opacity; m *= u.opacity;
    f.rgb *= 1 - u.over * (s.a - s.rgb);   // a clear glass's shadow falls on its own group too, a little: multiplied
    f *= u.opacity;
    if (u.veil > 0) return veiled(u, below, f, s, float3(m.x, max(m.y, m.w), m.z), keeps);
    float3 b = below.rgb, c; b = b * (1 - s.a) + (u.multiplies ? b * s.rgb : s.rgb);   // (whatever the group's mode)
    if (u.mode == 6) c = b + keeps * clamp(f.rgb, 0.0, max(1 - b, 0.0));   // (cut at white with its opacity, before the light it lets through)
    else {
        f *= keeps;
        if (u.mode == 0 || f.a < 0.001) c = f.rgb + (1 - f.a) * b;
        else c = (1 - f.a) * b + f.a * mixed(u.mode, b, f.rgb / f.a);
        if (u.mode == 9 && f.a >= 0.001) c = saturate(c);
    }
    c += (m.x + m.z) * (vivid(c, 0.2, 1.2) - c);
    c = darkened(c, m.y);
    // How dark edges have made it here, as far as this group's fills let it through. A band around glass doesn't add to that: the deeper of the two counts.
    float dark = 1 - (1 - below.w * (1 - f.a)) * (1 - m.y);
    if (m.w > dark) { c = darkened(undarkened(c, dark), m.w); dark = m.w; }
    return float4(c, dark);
}
kernel void addGroup(uint2 p [[thread_position_in_grid]], constant Whole& u [[buffer(0)]], constant float* clear [[buffer(1)]], In below [[texture(0)]], In fills [[texture(1)]], In marks [[texture(2)]], In shadow [[texture(3)]], In darkBelow [[texture(4)]], Out out [[texture(5)]], Out darkOut [[texture(6)]]) {
    float keeps = 1 - fade(clear, (float(p.y) + 0.5 - u.fadeTop) / u.fadeHeight);   // a group lets through more towards its bottom, all its layers alike
    float4 c = grouped(u, float4(below.read(p).rgb, darkBelow.read(p).x), fills.read(p), marks.read(p), shadow.read(p), keeps);
    out.write(float4(c.rgb, 1), p); if (u.veil <= 0) darkOut.write(float4(c.w), p);
}

// ---- The icon's own shape: its rim over everything, and the cut

struct Rim { float unit; float2 light; float line; };
static float3 toLinear(float3 c) { float3 a = abs(c); return sign(c) * select(pow((a + 0.055) / 1.055, 2.4), a / 12.92, a <= 0.04045); }
static float3 toCoded(float3 c) { float3 a = abs(c); return sign(c) * select(1.055 * pow(a, 1 / 2.4) - 0.055, a * 12.92, a <= 0.0031308); }
constant float3x3 toP3 = float3x3(float3(0.8224620, 0.0331942, 0.0170826), float3(0.1775380, 0.9668058, 0.0723974), float3(0, 0, 0.9105200));
constant float3x3 back = float3x3(float3(1.2249402, -0.0420570, -0.0196376), float3(-0.2249402, 1.0420570, -0.0786360), float3(0, 0, 1.0982736));
// Colours end at Display P3's own limits, a little above white.
static float3 cut(float3 c) {
    return toCoded(back * toLinear(clamp(toCoded(toP3 * toLinear(c)), 0.0, 1.083)));
}
// How much lighter and how much darker it makes the picture, `d` canvas units inside.
static float2 rimLight(float d, float2 outward, float2 light, float unit) {
    float to = dot(outward, light), side = abs(outward.x * light.y - outward.y * light.x);
    return float2(1.1 * (0.2 * lobe(d, both(to, -0.5), 10, 0, true, 0.5, unit, true) + 0.5 * lobe(d, to, 40, 0, false, 0.08, unit, true) + 0.25 * lobe(d, -to, 40, 0, false, 0.08, unit, true)),
                  0.2 * lobe(d, side, 10, 0.5, true, 0.5, unit, true));
}
// Over that a thin line at the edge (z), as many pixels wide at every size: black on what is nearly white, white on what is nearly black.
static float3 rimmed(float3 c, float3 rim, float by) {
    c += by * rim.x; c = cut(c - by * rim.y);
    float y = dot(c, float3(0.2126, 0.7152, 0.0722)), line = by * rim.z;
    c = mix(c, float3(0), line * 0.12 * saturate((y - 0.9) / 0.1)); return mix(c, float3(1), line * 0.15 * saturate((0.1 - y) / 0.1));
}
kernel void finish(uint2 p [[thread_position_in_grid]], constant Rim& u [[buffer(0)]], In picture [[texture(0)]], In shape [[texture(1)]], In field [[texture(2)]], Out out [[texture(3)]]) {
    float a = shape.read(p).a; float3 c = picture.read(p).rgb; Around s = around(p, field, a);
    // Its light goes by where on the icon a point lies, seen from the middle, not by which way the edge there faces.
    float2 outward = normalize(float2(p) + 0.5 - float2(shape.get_width(), shape.get_height()) / 2 + 1e-4);
    c = rimmed(c, float3(rimLight(s.depth / u.unit, outward, u.light, u.unit), saturate(u.line - s.depth + 0.5)), 1);
    out.write(float4(c * a, a), p);
}

// ---- Clear and Tinted: the plate they lie on

static float luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }
// A plate of glass over a background picture: bent towards the icon's middle along the edge, then lighter or darker, and towards the tint (this in sRGB,
// though with the tint's numbers in Display P3).
struct Pane { float strength; float reach; int kind; float tinted; float3 tint; };   // kind: 0 Clear Light, 1 Clear Dark and Tinted Dark, 2 Tinted Light
kernel void pane(uint2 p [[thread_position_in_grid]], constant Pane& u [[buffer(0)]], Tex behind [[texture(0)]], In shape [[texture(1)]], In field [[texture(2)]], Out out [[texture(3)]]) {
    float a = shape.read(p).a; Around s = around(p, field, a); float4 c = 0;
    if (s.depth <= -1) { out.write(float4(0), p); return; }
    float2 outward = normalize(float2(p) + 0.5 - float2(shape.get_width(), shape.get_height()) / 2 + 1e-4);
    for (int i = 0; i < 4; i++) {
        float2 o = float2(i & 1, i >> 1) * 0.5 - 0.25; float t = saturate(max(s.depth - dot(o, s.outward), 0.0) / u.reach);
        c += behind.sample(smooth, float2(p) + 0.5 + o - outward * u.strength * (1 - sqrt(max(1 - (1 - t) * (1 - t), 0.0))));
    }
    c.rgb /= max(c.a, 1e-4); float y = luma(c.rgb); float3 d = c.rgb - y;
    if (u.kind == 1) c.rgb = 0.05 + 0.25 * y + 0.8 * d;
    else {
        c.rgb = 0.12 + 0.88 * y + 1.2 * (1 - 0.817 * u.tinted) * d;
        if (u.kind == 2) c.rgb = mix(c.rgb, u.tint * (0.817 + 0.183 * y) - 0.0745 * (1 - y), u.tinted);
    }
    out.write(float4(toCoded(toP3 * toLinear(c.rgb)), 1), p);
}

// What of a photo (in Display P3) lies behind the icon, in extended sRGB. Beyond its end the photo goes on as it is there.
constexpr sampler onwards(coord::pixel, address::clamp_to_edge, filter::linear);
struct Window { float2 from; float2 step; };
kernel void window(uint2 p [[thread_position_in_grid]], constant Window& u [[buffer(0)]], Tex photo [[texture(0)]], Out out [[texture(1)]]) {
    out.write(float4(toCoded(back * toLinear(photo.sample(onwards, u.from + (float2(p) + 0.5) * u.step).rgb)), 1), p);
}

// The picture on its plate: one colour, or the glass above.
struct Plate { float unit; int screened; float2 light; float3 plate; float3 tint; int glass; float sharp; float soft; float dark; float darkReach; };
// Its rim's light, alike from both ends, and the dark one, at the sides, which takes from it.
static float2 rimMono(Plate u, float d, float2 outward) {
    float to = dot(outward, u.light), side = abs(outward.x * u.light.y - outward.y * u.light.x);
    float sharp = lobe(d, both(to, -0.1736), 10, 0, true, 0.5, u.unit, true), soft = lobe(d, abs(to), 44, 0.7071, false, 0.5, u.unit, true);
    return float2(u.sharp * sharp + u.soft * soft, u.dark * lobe(d, side, u.darkReach, 0.4226, true, 0.5, u.unit, true));
}
// The veil (`v`, as `veiled` has it) on a plate of one colour, less of it where the rim is dark, then the darkness and the rim's light.
// Over glass the veil's white takes on some of the glass's colour.
static float3 veiledOn(float3 b, float3 v, float2 rim, bool glass) {
    float3 c = mix(b, glass ? min(0.9 + 2 * b - 0.4 * luma(b), 1.087) : 1.085, max(saturate(v.x) - rim.y, 0.0)) - 0.3 * (v.z + v.y * (1 - v.z));
    float3 lit = 0.2 + 1.15 * c;   // what the rim's light turns it into, no lighter than the renderer's white
    return c + saturate(rim.x - rim.y) * ((glass ? min(lit, 1.083) : cut(lit)) - c) - 0.3 * rim.y;
}
kernel void finishMono(uint2 p [[thread_position_in_grid]], constant Plate& u [[buffer(0)]], In picture [[texture(0)]], In shape [[texture(1)]], In field [[texture(2)]], In pane [[texture(3)]], Out out [[texture(4)]]) {
    float a = shape.read(p).a; float4 v = picture.read(p), g = pane.read(p); Around s = around(p, field, a);
    float2 outward = normalize(float2(p) + 0.5 - float2(shape.get_width(), shape.get_height()) / 2 + 1e-4);
    float2 rim = rimMono(u, s.depth / u.unit, outward); float3 b = u.glass && g.a > 1e-4 ? g.rgb / g.a : u.plate, c;
    // Tinted Dark: greys turned into the tint and screened onto the plate. (Over glass its light goes only so far.)
    if (u.screened) c = 1 - (1 - b) * (1 - clamp(v.rgb + rim.x - rim.y, 0.0, u.glass ? 1.25 : 4.0) * u.tint);
    else c = veiledOn(b, v.rgb, u.glass ? float2(rim.x, 0) : rim, u.glass);
    out.write(float4(clamp(c, 0.0, 1.083) * a, a), p);
}

// The icon with the thin dark line around it, which is strongest where the edge runs along the light and gone where it faces it. `icon` and
// `field` begin `pad` pixels further in than `out`.
struct Line { Window window; float2 light; float wide; float strength; int pad; float k[7]; };
kernel void lineAround(uint2 p [[thread_position_in_grid]], constant Line& u [[buffer(0)]], In icon [[texture(0)]], In field [[texture(1)]], Tex photo [[texture(2)]], Out out [[texture(3)]]) {
    int2 end = int2(icon.get_width(), icon.get_height()) - 1, q = int2(p) - u.pad; float2 at = float2(q) + 0.5;
    float4 c = all(q >= 0) && all(q <= end) ? icon.read(uint2(q)) : float4(0);
    // The outline is known on the icon's canvas only: first from the nearest pixel there, then from where that says the edge is.
    float4 f = field.read(uint2(clamp(q, int2(0), end)));
    f = field.read(uint2(clamp(int2(at + f.zw * dot(f.xy - at, f.zw)), int2(0), end)));
    float cover = saturate(saturate(u.wide - dot(f.xy - at, f.zw) + 0.5) - c.a), along = dot(f.zw, u.light), a = cover * (1 - along * along) * u.strength;
    if (a <= 0) { out.write(c, p); return; }
    float3 b = photo.sample(onwards, u.window.from + at * u.window.step).rgb; float y = luma(b);
    float3 line = max(u.k[0] * b + u.k[1] * y + u.k[2], 0.0) * clamp(u.k[3] * b + u.k[4] * y + u.k[5], 0.0, u.k[6]);
    out.write(c + float4(line * a, a), p);
}

// The second of two finished pictures takes the place of the first by `share`. Premultiplied, so what lies behind them shows through by as
// much as through one and the other alone.
kernel void crossfade(uint2 p [[thread_position_in_grid]], constant float& share [[buffer(0)]], Tex first [[texture(0)]], Tex second [[texture(1)]], Out out [[texture(2)]]) {
    constexpr sampler whole(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 at = (float2(p) + 0.5) / float2(out.get_width(), out.get_height());
    out.write(mix(first.sample(whole, at), second.sample(whole, at), share), p);
}

// The picture alone, as an ordinary one to lie over whatever plate there is. Where it only darkens it is black, as strong as is right over
// a middle grey; the veil's white is above white.
kernel void finishBare(uint2 p [[thread_position_in_grid]], constant Plate& u [[buffer(0)]], In picture [[texture(0)]], In shape [[texture(1)]], Out out [[texture(2)]]) {
    float a = shape.read(p).a; float4 v = picture.read(p);
    if (u.screened) { float3 c = clamp(v.rgb * u.tint, 0.0, 1.0); out.write(float4(c, luma(c)) * a, p); return; }
    float r = saturate(v.x), c = 1.087 * r - 0.3 * (v.z + v.y * (1 - v.z));
    out.write(float4(float3(max(c, 0.0)), min(r + max(-c, 0.0) * 2, 1.0)) * a, p);
}

// ---- Generation 26, which has these steps of its own (the others it shares). Here light is added to what it falls on and shadows are taken
// away from it; nothing cuts how bright that gets.

// A band of light that begins a little inside the edge of glass, stronger the more the edge faces the light but never gone, and a faint glow
// from the edge on.
struct GlassOld { float unit; float bright; float2 light; float from; float to; float glow; float facing; float fall; };   // (lengths in canvas units)
static float2 litOld(GlassOld u, Around s) {   // (the glow only as far as the glass covers the pixel)
    float d = s.depth / u.unit, band = saturate(min(s.depth + 0.5, u.to * u.unit) - max(s.depth - 0.5, u.from * u.unit));   // (how much of the pixel it takes)
    float sharp = u.bright * band * (1 - u.fall * saturate((d - u.from) / (u.to - u.from))) * (u.glow + u.facing * saturate((dot(s.outward, u.light) + 0.3) / 1.3)), glow = 0.03 * exp(-d * d / 3698);
    return float2(sharp, glow);
}
kernel void addGlassOld(uint2 p [[thread_position_in_grid]], constant GlassOld& u [[buffer(0)]], In shape [[texture(0)]], In field [[texture(1)]], In marks [[texture(2)]], Out out [[texture(3)]]) {
    float cover; Around s = edged(p, field, shape, u.unit, cover); float4 m = marks.read(p); float2 l = litOld(u, s);
    out.write(float4(l.x + l.y * cover + m.x * (1 - cover), 0, 0, 0), p);
}

// What casts a group's shadow: all that its layers cover, as clear as it is.
kernel void castOld(uint2 p [[thread_position_in_grid]], constant Cast& u [[buffer(0)]], In art [[texture(0)]], Out out [[texture(1)]]) {
    float4 a = art.read(p);
    out.write(float4(u.colour && a.a > 0.001 ? saturate(a.rgb / a.a) * a.a : float3(0), a.a) * u.opacity, p);
}

// How much a group lets through, `y` of the way from its glass's top to its bottom: more the further down, but near an edge less by where that
// is and by how clear the glass is. `depth`: how deep inside the glass, in shares of how far that reaches; below 0: what of the group is no
// glass at all (`y` hardly matters there).
static float clearOld(float t, float y, float depth) {
    y = saturate(y); float top = t * (0.565 - 0.1 * t * t);
    return smoothstep(0.0, 1.0, depth < 0 ? sqrt(mix(top * top, 0.0686, y)) : mix(mix(0.785 * t, 0.38 + 0.02 * t, y), t * y, saturate(depth)));
}
// The group onto the picture. `clear`: how clear its glass is, and how far its edge reaches in.
kernel void addGroupOld(uint2 p [[thread_position_in_grid]], constant Whole& u [[buffer(0)]], constant float* clear [[buffer(1)]], In below [[texture(0)]], In fills [[texture(1)]], In marks [[texture(2)]], In shadow [[texture(3)]], In deep [[texture(4)]], Out out [[texture(5)]]) {
    float keeps = clear[0] > 0 ? 1 - clearOld(clear[0], (float(p.y) + 0.5 - u.fadeTop) / u.fadeHeight, deep.read(p).x / clear[1]) : 1;
    float4 s = shadow.read(p) * u.opacity, f = fills.read(p) * u.opacity * keeps; float3 b = below.read(p).rgb - (s.a - s.rgb), c;
    if (u.mode == 0 || u.mode == 6 || f.a < 0.001) c = f.rgb + (u.mode == 6 ? 1 : 1 - f.a) * b;
    else c = (1 - f.a) * b + f.a * mixed(u.mode, b, f.rgb / f.a);
    if (u.mode == 9 && f.a >= 0.001) c = saturate(c);
    out.write(float4(c + marks.read(p).x * u.opacity, 1), p);
}

// What a group leaves of the thin line around the icon.
kernel void coverOld(uint2 p [[thread_position_in_grid]], constant Whole& u [[buffer(0)]], In line [[texture(0)]], In fills [[texture(1)]], Out out [[texture(2)]]) {
    out.write(line.read(p) * (1 - fills.read(p).a * u.opacity), p);
}

// The rim of the icon's own shape: some light all around, and white over it where it faces the light and, less, where it faces away.
// `rim`: how far it reaches in, and how strong these three are.
static float3 rimmedOld(float3 c, float d, uint2 p, In shape, float2 light, float unit, constant float* rim) {
    float2 outward = normalize(float2(p) + 0.5 - float2(shape.get_width(), shape.get_height()) / 2 + 1e-4);   // (seen from the middle)
    float to = dot(outward, light), in = saturate(1 - d / unit / rim[0]);
    c += in * (rim[1] + (rim[2] * saturate((to - 0.2) / 0.8) + rim[3] * saturate((-to - 0.4) / 0.6)) * (1.043 - c));
    return toCoded(back * toLinear(max(toCoded(toP3 * toLinear(c)), 0.0)));   // (no colour but Display P3's)
}
kernel void finishOld(uint2 p [[thread_position_in_grid]], constant Rim& u [[buffer(0)]], constant float* rim [[buffer(1)]], In picture [[texture(0)]], In shape [[texture(1)]], In field [[texture(2)]], In line [[texture(3)]], Out out [[texture(4)]]) {
    float a = shape.read(p).a; float4 l = line.read(p);   // (that line lies over everything)
    out.write(float4((rimmedOld(picture.read(p).rgb, around(p, field, a).depth, p, shape, u.light, u.unit, rim) * (1 - l.a) + l.rgb) * a, a), p);
}

// The glass below its icons on the Home Screen, over a background picture. (Icon Composer's is the one of generation 27, `pane`.) It bends far along
// the edge, straight in, though at the corners as if they were rounder. All in sRGB.
struct PaneOld { float strength; float reach; float corner; int kind; float3 tint; };   // (lengths in pixels) kind: 0 Clear Light, 1 Clear Dark, 2 Tinted Light, 3 Tinted Dark
kernel void paneOld(uint2 p [[thread_position_in_grid]], constant PaneOld& u [[buffer(0)]], Tex behind [[texture(0)]], In shape [[texture(1)]], In field [[texture(2)]], Out out [[texture(3)]]) {
    float a = shape.read(p).a; Around s = around(p, field, a); float4 c = 0;
    if (s.depth <= -1) { out.write(float4(0), p); return; }
    float2 middle = float2(shape.get_width(), shape.get_height()) / 2, from = float2(p) + 0.5 - middle;
    float2 outward = all(from == 0) ? float2(0) : normalize(sign(from) * max(abs(from) - middle + u.corner, 0.0) + 1e-4 * from);   // (nowhere from the very middle)
    for (int i = 0; i < 4; i++) {
        float2 o = float2(i & 1, i >> 1) * 0.5 - 0.25; float t = saturate(max(s.depth - dot(o, s.outward), 0.0) / u.reach);
        c += behind.sample(smooth, clamp(float2(p) + 0.5 + o - outward * u.strength * (1 - sqrt(max(1 - (1 - t) * (1 - t), 0.0))), 0.5, 2 * middle - 0.5));   // (a small icon bends it beyond its far side)
    }
    float4 here = behind.sample(smooth, float2(p) + 0.5);   // (the outermost pixels are half what lies right behind them)
    c.rgb = mix(c.rgb / max(c.a, 1e-4), here.rgb / max(here.a, 1e-4), 0.5 * saturate((3.5 - s.depth) / 2)); float y = luma(c.rgb); float3 d = c.rgb - y, t = u.tint;
    if (u.kind & 1) {   // (dark; the tint is lit by how light that is)
        c.rgb = 0.048 + 0.243 * y + 0.778 * d;
        if (u.kind == 3) c.rgb = t * (0.0485 + 0.9515 * luma(saturate(c.rgb)));
    } else {
        c.rgb = 0.117 + 0.66 * y + 1.164 * d;
        if (u.kind == 2) {   // what the glass makes white, times the tint; a pale tint keeps more of its colour where that is dark
            float3 g = clamp(c.rgb, -0.13, 0.87), white = 0.265 * g + 1.09 * luma(g) - 0.084; float most = max3(t.r, t.g, t.b), mid = (most + min3(t.r, t.g, t.b)) / 2;
            c.rgb = t * white + 0.9 * max(2 * mid - 1, 0.0) / max(1 - mid, 1e-3) * (t - mid) * (1 - white);
        }
    }
    out.write(float4(toCoded(back * toLinear(saturate(toCoded(toP3 * toLinear(c.rgb))))), 1), p);   // (no colour but Display P3's)
}

// Clear and Tinted: the picture is greys, from the plate's colour (0) to white (1); in Tinted Dark that times the tint, or over glass from it to
// the tint. There the rim is part of the picture. All in extended sRGB, but on Icon Composer's glass (`glass` 1; 2: the Home Screen's) in Display P3, which
// is what lies on either is written in.
kernel void finishMonoOld(uint2 p [[thread_position_in_grid]], constant Plate& u [[buffer(0)]], constant float* rim [[buffer(1)]], In picture [[texture(0)]], In shape [[texture(1)]], In field [[texture(2)]], In pane [[texture(3)]], Out out [[texture(4)]]) {
    float a = shape.read(p).a, d = around(p, field, a).depth; float4 g = pane.read(p); float3 v = picture.read(p).rgb, c;
    if (u.glass) {
        float3 b = g.rgb / max(g.a, 1e-4), lit = rimmedOld(v * (u.screened ? u.tint : float3(1)), d, p, shape, u.light, u.unit, rim);
        c = b * (1 - lit) + lit; if (u.glass == 2) c = toCoded(toP3 * toLinear(c));   // (each colour lets through what it doesn't fill)
    } else c = rimmedOld((u.plate + (1 - u.plate) * v) * (u.screened ? u.tint : float3(1)), d, p, shape, u.light, u.unit, rim);
    out.write(float4(c * a, a), p);
}
kernel void finishBareOld(uint2 p [[thread_position_in_grid]], constant Plate& u [[buffer(0)]], In picture [[texture(0)]], In shape [[texture(1)]], Out out [[texture(2)]]) {
    float3 v = max(picture.read(p).rgb, 0.0); float most = 1;
    if (u.screened) { most = max(max3(u.tint.r, u.tint.g, u.tint.b), 1e-3); v *= most * toCoded(toP3 * toLinear(u.tint / most)); }   // (written in Display P3)
    out.write(float4(v, min(picture.read(p).r * most, 1.0)) * shape.read(p).a, p);
}

// ---- The layers apart, each on a plane of its own, seen from an angle (`IconStack`)

// What the layers are made of lies in atlases, all laid out alike: each layer has a place there for its part of the canvas, `stackPad` pixels
// wider on every side, so that the smaller versions of the atlas mix no neighbours in.
constant int stackPad = 16;
struct Place { int2 from; int2 at; };   // the part's top left, on the canvas and in the atlas, in pixels
static uint2 on(int2 p, In t) { return uint2(clamp(p, int2(0), int2(t.get_width(), t.get_height()) - 1)); }
kernel void placeFills(uint2 g [[thread_position_in_grid]], constant Place& u [[buffer(0)]], In art [[texture(0)]], Out fills [[texture(1)]]) {
    int2 p = int2(g) - stackPad; fills.write(art.read(on(p + u.from, art)), uint2(p + u.at));
}
// (Shadows are soft: half the size will do.)
kernel void placeShadow(uint2 g [[thread_position_in_grid]], constant Place& u [[buffer(0)]], In shadow [[texture(0)]], Out shades [[texture(1)]]) {
    int2 p = int2(g) - stackPad / 2; float4 s = 0;
    for (int i = 0; i < 4; i++) s += shadow.read(on(2 * p + int2(i & 1, i >> 1) + u.from, shadow)) / 4;
    shades.write(s, uint2(p + u.at / 2));
}
// A piece of glass: how deep each pixel lies in it and which way out it is, an angle (9: none), for its light (`lightLayer`); how much of
// the pixel is glass that hides the light of the glass under it, and glass that shows what is below. `whole`: the glass the layer's is part of
// (Combined), else the same as `layer`.
struct Depth { Place place; float unit; int joined; };
kernel void placeGlass(uint2 g [[thread_position_in_grid]], constant Depth& u [[buffer(0)]], In layer [[texture(0)]], In whole [[texture(1)]], In field [[texture(2)]], Out edges [[texture(3)]], Out glass [[texture(4)]]) {
    int2 at = int2(g) - stackPad; uint2 p = on(at + u.place.from, layer), q = uint2(at + u.place.at); float a = layer.read(p).a, cover; Around s = edged(p, field, whole, u.unit, cover);
    if (u.joined) {   // (of the dark band around it all, too, only what lies along this layer)
        cover = min(cover, a); bool near = a >= 0.5; int far = int(ceil(4 * u.unit)) + 1;
        for (int y = -far; y <= far && !near; y++) for (int x = -far; x <= far; x++) near = near || layer.read(on(int2(p) + int2(x, y), layer)).a >= 0.5;
        if (!near) s.depth = -1000;
    }
    edges.write(float4(s.depth, any(s.outward != 0) ? atan2(s.outward.y, s.outward.x) : 9, 0, 0), q); glass.write(float4(cover, a, 0, 0), q);
}
kernel void placeWays(uint2 g [[thread_position_in_grid]], constant Place& u [[buffer(0)]], In ways [[texture(0)]], Out bends [[texture(1)]]) {
    int2 p = int2(g) - stackPad; bends.write(ways.read(on(p + u.from, ways)), uint2(p + u.at));
}
struct Shine { Glass glass; Place place; };
kernel void lightLayer(uint2 g [[thread_position_in_grid]], constant Shine& u [[buffer(0)]], In edges [[texture(0)]], In glass [[texture(1)]], Out marks [[texture(2)]]) {
    uint2 q = uint2(int2(g) - stackPad + u.place.at); float2 e = edges.read(q).xy, a = glass.read(q).xy; Around s; s.depth = e.x; s.outward = e.y > 8 ? float2(0) : float2(cos(e.y), sin(e.y));
    float4 m = lit(u.glass, s, a.y); marks.write(float4(m.xyz * a.x, m.w), q);
}
// The light on the icon's own edge: how much lighter, how much darker, the thin line; and its shape.
kernel void lightRim(uint2 p [[thread_position_in_grid]], constant Plate& u [[buffer(0)]], constant float* line [[buffer(1)]], In shape [[texture(0)]], In field [[texture(1)]], Out out [[texture(2)]]) {
    float a = shape.read(p).a; Around s = around(p, field, a); float2 outward = normalize(float2(p) + 0.5 - float2(shape.get_width(), shape.get_height()) / 2 + 1e-4);
    float2 r = line[0] > 0 ? rimLight(s.depth / u.unit, outward, u.light, u.unit) : rimMono(u, s.depth / u.unit, outward);
    out.write(float4(r, line[0] > 0 ? saturate(line[0] - s.depth + 0.5) : 0, a), p);
}
kernel void copy(uint2 p [[thread_position_in_grid]], In from [[texture(0)]], Out to [[texture(1)]]) { to.write(from.read(p), p); }

struct Sheet {
    float3x3 from, to;      // a pixel of the view to a place on the canvas (0…1 each way) and back, homogeneous
    float4 part, place;     // the layer's part of the canvas and its place in the atlas (0…1): top left, size
    Piece piece;
    int group, has, looks, soft;               // has: 1 glass, 2 a shadow, 4 light, 8 another shadow where the planes lie together; looks: 1 bends, 2 blurs what is below, 4 the glass behind it in its group too; soft: which of the blurred ones is its
    float strength, reach, inset, n;           // of its lens, in shares of the canvas; the canvas's side in pixels
    float fine, startX, startY, spare;         // blurred: how many pixels its canvas has then, and where drawing starts there
};
// `flat`: 1 where all planes lie together: the icon's rim is over everything then, as is its shape's cut; 0: each plane is
// cut by itself and has its own share of the rim, the layers' times `rims`. `through`: how much of a glass shows through another of its group then.
// `low`, `high`: the part of the view with such glass, which is drawn by itself (`deep`), as that takes much more of the GPU.
struct View { int first, last, begins, ends, mono, screened; float2 size; float3 stage, plate, tint; float flat, rims, through; int2 low, high; };
typedef texture2d_array<float> Many;
constexpr sampler even(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear, max_anisotropy(4));
constexpr sampler plain(coord::normalized, address::clamp_to_edge, filter::linear);

// Where a pixel of the view lies on a plane, and how far the next pixels are from there; false: behind the camera.
struct Spot { float2 uv, dx, dy; };
static bool spot(float3x3 from, float2 at, thread Spot& s) {
    float3 h = from * float3(at, 1); if (h.z <= 1e-6) return false;
    s.uv = h.xy / h.z; s.dx = (from[0].xy - s.uv * from[0].z) / h.z; s.dy = (from[1].xy - s.uv * from[1].z) / h.z; return true;
}
static float2 seenAt(float3x3 to, float2 uv) { float3 h = to * float3(uv, 1); return h.xy / h.z; }
// How much of a pixel lies on the canvas.
static float onCanvas(Spot s) { float2 wide = max(abs(s.dx) + abs(s.dy), 1e-6), e = saturate(0.5 + min(s.uv, 1 - s.uv) / wide); return e.x * e.y; }
static float bend(float depth, float strength, float reach) { float t = saturate(depth / reach); return depth <= 0 ? 0 : strength * (1 - sqrt(max(1 - (1 - t) * (1 - t), 0.0))); }
// The picture below at a place on a layer's plane; past the canvas as it is `here`.
static float3 looked(constant Sheet& u, float2 size, Tex below, float2 uv, float3 here) {
    float2 in = saturate(min(uv, 1 - uv) * u.n + 0.5); return mix(here, below.sample(plain, seenAt(u.to, uv) / size).rgb, in.x * in.y);
}

// The picture below as a layer has it behind it, for a blur: in the layer's own plane, bent where the glass bends (and then only so much as counts).
kernel void stackGather(uint2 p [[thread_position_in_grid]], constant Sheet& u [[buffer(0)]], constant View& v [[buffer(1)]], Tex below [[texture(0)]], Tex bends [[texture(1)]], Out out [[texture(2)]]) {
    p += uint2(u.startX, u.startY); float4 s = 0;
    for (int i = 0; i < 16; i++) {
        float2 uv = (float2(p) + (float2(i & 3, i >> 2) + 0.5) / 4) / u.fine; float counts = 1, by = 0; float4 w = 0;
        if (u.looks & 1) {
            float2 q = (uv - u.part.xy) / u.part.zw; if (any(q < 0) || any(q > 1)) continue;
            w = bends.sample(plain, u.place.xy + q * u.place.zw); counts = saturate((w.x / u.n - u.inset) * u.n + 0.5); if (counts <= 0) continue;
            by = bend(w.x / u.n, u.strength, u.reach);
        }
        float3 here = below.sample(plain, seenAt(u.to, uv) / v.size).rgb;
        s += float4(by == 0 ? here : looked(u, v.size, below, uv - w.yz * by, here), 1) * counts;
    }
    out.write(s / 16, p);
}
// (`onPlate`: beyond the canvas lies the background.)
struct Soften { int2 way; int2 start; int size; int reach; int slice; int onPlate; };
kernel void stackBlur(uint2 p [[thread_position_in_grid]], constant Soften& u [[buffer(0)]], constant float* k [[buffer(1)]], In in [[texture(0)]], Tex base [[texture(1)]], Out out [[texture(2)]], texture2d_array<float, access::write> done [[texture(3)]]) {
    int2 end = u.size - 1; float4 s = 0; p += uint2(u.start);
    for (int i = -u.reach; i <= u.reach; i++) {
        int2 q = int2(p) + u.way * i, c = clamp(q, int2(0), end);
        if (all(q == c)) s += in.read(uint2(q)) * k[i + u.reach]; else if (u.onPlate) s += float4(base.sample(plain, (float2(c) + 0.5) / float2(end + 1)).rgb, 1) * k[i + u.reach];
    }
    if (u.slice < 0) out.write(s, p); else done.write(s, p, uint(u.slice));
}

// A layer's own share of the light on the icon's edge, as far as it reaches there: laid on each other, the layers and the lowest plane
// show what lies over the whole picture in the flat icon. `a`: the layer's fill; `rim`: as `lightRim` has it, times how much of it counts.
static float4 rimmedToo(constant View& v, constant Piece& u, float4 a, float3 rim, float veil) {
    if (a.a < 1e-4 || !any(rim != 0)) return a;
    if (!v.mono) return float4(rimmed(a.rgb / a.a, rim, 1) * a.a, a.a);
    if (v.screened) return float4(max(a.rgb + a.a * (rim.x - rim.y), 0.0), a.a);
    // What `veiledOn` does to its white, less what the plate shows of it through that: 0.363 is 0.2 + 0.15 of white, 0.663 that and 0.3.
    float white = veil * u.opacity * luma(a.rgb);
    return float4(a.rgb * max(1 - rim.y / max(white, rim.y + 1e-4) + (0.363 * rim.x - 0.663 * rim.y) / (1.085 - luma(v.plate)), 0.0), a.a);
}

// What the view is put together from, and a pixel of it while a group is laid there: the picture below as the group's glass shows it, the group's
// fills, the light on its glass, its shadows and how much of it all stays.
struct Parts { Tex fills, shades, glass, marks, bends, rim, below; Many soft; Tex joint; constant Sheet* sheets; constant float* clear; };
struct Laid { float4 seen, f, m, s; float keeps; };
struct Eye { float in, uncut, wide; };   // `wide`: how many pixels of the view one step is
static Laid behind(constant View& v, constant Whole& whole, thread const Parts& t, Eye eye, int first, int i, bool every, float2 still, float2 at, float2 on, float3 here, float inside, bool soft);
static bool bends(thread const Parts& t, int first, int i, float2 at);

// Where a glass shows what lies behind a place on its plane.
static float2 bent(constant Sheet& l, float2 uv, float4 ways) { return uv - ways.yz * bend(ways.x / l.n, l.strength, l.reach); }

// Fills over fills. (How much of either stays goes by what is seen of it.)
static void cover(thread Laid& r, float4 f, float own, float stays) {
    float was = r.f.a; r.f = f; r.keeps = own + was > 1e-4 ? (own * stays + (1 - own) * was * r.keeps) / (own + (1 - own) * was) : stays;
}

// One of a group's layers over those before it. `inner`: 1 as another glass of the group shows it, which has bent what is seen here already;
// 2 the same, but hiding the glass behind it.
template <int inner, bool deep> static bool lay(constant View& v, constant Whole& whole, thread const Parts& t, Eye eye, int first, int i, float2 at, float3 here, thread Laid& r) {
    constant Sheet& l = t.sheets[i]; Spot o; if (!spot(l.from, at, o)) return false;
    float2 q = (o.uv - l.part.xy) / l.part.zw, past = 8 / (l.part.zw * l.n); if (any(q < -past) || any(q > 1 + past)) return false;
    if (inner) { o.dx *= eye.wide; o.dy *= eye.wide; }
    float on = onCanvas(o), open = 1 - v.flat, rims = open * v.rims, through = open * v.through; if (on <= 0) return false;
    float4 edge = 0; if (open > 0) edge = t.rim.sample(even, o.uv, gradient2d(o.dx, o.dy));
    if (open > 0 && eye.in > 1e-3) on *= max(min(edge.a / eye.in, 1.0), eye.uncut);
    float2 k = l.place.zw / l.part.zw, c = l.place.xy + q * l.place.zw; gradient2d d(o.dx * k, o.dy * k);
    // How much of the group stays, by where on its own plane a layer is seen.
    float4 a = t.fills.sample(even, c, d) * on; float own = min(a.a * l.piece.opacity, 1.0), stays = 1 - fade(t.clear + 33 * l.group, (o.uv.y * l.n - whole.fadeTop) / whole.fadeHeight);
    if (l.has & 1) {
        float4 e = t.glass.sample(even, c, d) * on, n = l.has & 4 ? t.marks.sample(even, c, d) * on : 0;
        if (l.looks && e.y > 0.002) {
            float4 w = 0; float3 still = edge.xyz; bool lit = rims > 0 && any(edge.xyz != 0) && (!v.mono || v.screened);
            Laid b; b.f = 0; b.m = 0; b.s = r.s; b.keeps = 0; float shown = 0;   // (its group behind it, as it shows that, and how much of that counts)
            if (l.looks & 2) {
                float2 q = clamp(o.uv * l.fine, 0.5, l.fine - 0.5) / float(t.soft.get_width());
                w = t.soft.sample(plain, q, l.soft);
                if (inner < 2 && l.looks & 4 && w.a > 1e-4) {
                    // That is the glass there next to it; the layers before and after that lie where they are.
                    float4 f = t.soft.sample(plain, q, l.soft + 1) / w.a, m = t.soft.sample(plain, q, l.soft + 2) / w.a; Laid s; s.f = 0; s.m = 0; s.s = 0; s.seen = 0; s.keeps = 1;
                    int end = i; while (end > first && !(t.sheets[end - 1].has & 1)) end--;
                    int start = end; while (start > first && t.sheets[start - 1].has & 1) start--;
                    for (int k = first; k < start; k++) lay<2, false>(v, whole, t, eye, first, k, at, here, s);
                    s.m = m + (1 - f.a) * s.m; cover(s, f + (1 - f.a) * s.f, f.a, stays);
                    for (int k = end; k < i; k++) lay<2, false>(v, whole, t, eye, first, k, at, here, s);
                    shown = through; b.f = s.f; b.m = s.m; b.keeps = s.keeps * s.f.a;
                }
                if (lit) still -= t.rim.sample(even, o.uv, level(log2(6 * l.n / l.fine))).xyz;   // (3 / fine: how far it blurs)
            }
            else if (inner) { w.a = 1; if (lit) still -= t.rim.sample(plain, bent(l, o.uv, t.bends.sample(plain, c))).xyz; }
            else {
                float4 ways = t.bends.sample(plain, c); bool more = deep && l.looks & 4 && own * stays < 0.999; if (more) { shown = 1; b.s = 0; }
                // (Where nothing is bent one look will do.)
                bool once = more && ways.x > l.reach * l.n + 1 && !bends(t, first, i, at);
                float3 low = 1e3, high = -1e3;
                for (int j = 0, n = once ? 1 : 4; j < n; j++) {
                    float2 by = once ? float2(0) : n == 4 ? float2(j & 1, j >> 1) * 0.5 - 0.25 : (float2(j, j * 5 & 7) + 0.5) / 8 - 0.5, uv = o.uv + o.dx * by.x + o.dy * by.y;
                    uv = bent(l, uv, float4(ways.x - dot((uv - o.uv) * l.n, ways.yz), ways.yzw));
                    if (more) {
                        // (Its group's layers come to be bent as they come apart.)
                        float2 in = saturate(min(uv, 1 - uv) * l.n + 0.5), far = seenAt(l.to, saturate(uv)) - at;
                        Laid s = behind(v, whole, t, eye, first, i, true, at, at + far * through, far * (1 - through), here, in.x * in.y, once);
                        w += float4(s.seen.rgb, 1) / n; b.f += s.f / n; b.m += s.m / n; b.s += s.s / n; b.keeps += s.keeps * s.f.a / n;
                        // Bent twice there may be more in a pixel than four looks tell: then it takes eight.
                        float3 c = s.f.rgb + (1 - s.f.a) * s.seen.rgb + s.m.x - s.m.y; low = min(low, c); high = max(high, c);
                        if (n == 4 && j == 3 && any(high - low > 0.1)) { n = 8; j = -1; w = 0; b.f = 0; b.m = 0; b.s = 0; b.keeps = 0; still = edge.xyz; continue; }
                    } else w += float4(looked(l, v.size, t.below, uv, here), 1) / n;
                    if (lit) still -= t.rim.sample(plain, uv).xyz / n;
                }
            }
            if (w.a > 1e-4) {
                float by = e.y * saturate(w.a * 2000);
                if (!inner || l.looks & 2) r.seen.rgb = mix(r.seen.rgb, w.rgb / w.a, inner ? by * through : by);
                // (A lens shows another place there, away from the light on the edge, and a blur spreads that.)
                if (lit) r.seen.rgb = rimmedToo(v, l.piece, float4(r.seen.rgb, 1), max(still, 0.0) * rims * e.y, 1).rgb;
                if (shown > 0) {
                    by *= shown; float stay = mix(r.f.a * r.keeps, b.keeps, by);
                    r.f = mix(r.f, b.f, by); r.m = mix(r.m, b.m, by); r.s = mix(r.s, b.s, by); r.keeps = r.f.a > 1e-4 ? stay / r.f.a : stays;
                }
            }
        }
        // It hides the light on the glass behind it, but while they are apart no more of that than its fill does.
        r.m *= 1 - e.x * (1 - through * (1 - own * stays)); r.m = float4(n.xyz + r.m.xyz, max(r.m.w, n.w));
    }
    float4 h = 0; if (l.has & 2) { h = t.shades.sample(even, c, d); if (l.has & 8 && v.flat > 0) h = mix(h, t.joint.sample(even, c, d), v.flat); h *= on; r.s = h + (1 - h.a) * r.s; }
    // (Apart, a glass's shadow falls on itself, not on what lies over it in its group.)
    if (whole.mode == 0) a = rimmedToo(v, l.piece, a, edge.xyz * rims * (l.piece.mode == 0 ? 1 : 1 - r.f.a), whole.veil);   // (what is blended shows the light below it)
    a.rgb *= 1 - whole.over * open * whole.opacity * (h.a - h.rgb);
    cover(r, layered(l.piece, a, r.f), own, stays);
    return true;
}

// What a glass, sheet `i`, has behind it, its group's from `first` on too: other glass is seen at `at`, the picture below the group `on` from
// there, and both where the glass in between bends them to. (Plain layers don't bend, as in the flat icon: with `every` they are there, at `still`,
// else only the glass next to it is.) `here`: the picture where there is none, `inside` how much there is; `soft`: that picture as
// four looks show it.
static Laid behind(constant View& v, constant Whole& whole, thread const Parts& t, Eye eye, int first, int i, bool every, float2 still, float2 at, float2 on, float3 here, float inside, bool soft) {
    const int most = 16; float2 way[most]; float through = (1 - v.flat) * v.through;
    for (int k = i - 1; k >= first; k--) {
        way[min(i - 1 - k, most - 1)] = at;
        constant Sheet& l = t.sheets[k]; Spot o; if ((l.looks & 3) != 1 || !spot(l.from, at, o)) continue;
        float2 q = (o.uv - l.part.xy) / l.part.zw; if (any(q < 0) || any(q > 1)) continue;
        float2 c = l.place.xy + q * l.place.zw; float is = t.glass.sample(plain, c).y; if (is < 0.002) continue;
        at += through * is * (seenAt(l.to, saturate(bent(l, o.uv, t.bends.sample(plain, c)))) - at);
    }
    float3 c = 0; if (!soft) c = t.below.sample(plain, (at + on) / v.size).rgb;
    else for (int j = 0; j < 4; j++) c += t.below.sample(plain, (at + on + (float2(j & 1, j >> 1) * 0.5 - 0.25) * eye.wide) / v.size).rgb / 4;
    Laid r; r.seen = float4(mix(here, c, inside), 0); r.f = 0; r.m = 0; r.s = 0; r.keeps = 1;
    for (int k = first; k < i; k++) {
        if (t.sheets[k].has & 1) lay<1, false>(v, whole, t, eye, first, k, way[min(i - 1 - k, most - 1)], here, r);
        else if (every) lay<1, false>(v, whole, t, eye, first, k, still, here, r);
        else if (k + 1 < i && t.sheets[k + 1].has & 1) { r.f = 0; r.m = 0; r.keeps = 1; }
    }
    return r;
}

// Whether any glass before sheet `i` bends what is seen there.
static bool bends(thread const Parts& t, int first, int i, float2 at) {
    for (int k = first; k < i; k++) {
        constant Sheet& l = t.sheets[k]; Spot o; if ((l.looks & 3) != 1 || !spot(l.from, at, o)) continue;
        float2 q = (o.uv - l.part.xy) / l.part.zw; if (any(q < 0) || any(q > 1)) continue;
        float depth = t.bends.sample(plain, l.place.xy + q * l.place.zw).x; if (depth > -2 && depth < l.reach * l.n + 1) return true;
    }
    return false;
}

// The same for a glass that blurs it, in its own plane: the picture below, the fills of the group's glass and the light on that.
struct Which { int first, i; };
kernel void stackGatherAll(uint2 p [[thread_position_in_grid]], constant Sheet& u [[buffer(0)]], constant View& v [[buffer(1)]], constant Sheet* sheets [[buffer(2)]], constant Whole& whole [[buffer(3)]], constant float* clear [[buffer(4)]], constant Which& n [[buffer(5)]],
    Tex fills [[texture(0)]], Tex shades [[texture(1)]], Tex glass [[texture(2)]], Tex marks [[texture(3)]], Tex bends [[texture(4)]], Tex rim [[texture(5)]], Tex below [[texture(6)]], Many soft [[texture(7)]], Tex joint [[texture(8)]], Out seen [[texture(9)]], Out colors [[texture(10)]], Out light [[texture(11)]]) {
    Parts t = { fills, shades, glass, marks, bends, rim, below, soft, joint, sheets, clear };
    p += uint2(u.startX, u.startY); float4 s = 0, f = 0, m = 0;
    float2 mid = (float2(p) + 0.5) / u.fine, at = seenAt(u.to, mid), step = float2(0.5 / u.fine, 0);
    Eye eye = { 1, pow(v.flat, 32), max(length(seenAt(u.to, mid + step.xy) - at), length(seenAt(u.to, mid + step.yx) - at)) };
    for (int i = 0; i < 4; i++) {
        float2 uv = (float2(p) + (float2(i & 1, i >> 1) + 0.5) / 2) / u.fine; float counts = 1, by = 0; float4 w = 0;
        if (u.looks & 1) {
            float2 q = (uv - u.part.xy) / u.part.zw; if (any(q < 0) || any(q > 1)) continue;
            w = bends.sample(plain, u.place.xy + q * u.place.zw); counts = saturate((w.x / u.n - u.inset) * u.n + 0.5); if (counts <= 0) continue;
            by = bend(w.x / u.n, u.strength, u.reach);
        }
        float3 here = below.sample(plain, seenAt(u.to, uv) / v.size).rgb; uv -= w.yz * by; float2 in = saturate(min(uv, 1 - uv) * u.n + 0.5);
        Laid b = behind(v, whole, t, eye, n.first, n.i, false, 0, seenAt(u.to, saturate(uv)), 0, here, by == 0 ? 1 : in.x * in.y, true);
        s += float4(b.seen.rgb, 1) * counts; f += b.f * counts; m += b.m * counts;
    }
    seen.write(s / 4, p); colors.write(f / 4, p); light.write(m / 4, p);
}

// The view, from `first` to before `last` of the sheets; what is further down is in `below`. A pixel's picture is its colour (in Clear and Tinted
// Light the veil) and how dark dark edges have made it.
template <bool deep> [[kernel]] void stack(uint2 p [[thread_position_in_grid]], constant View& v [[buffer(0)]], constant Sheet* sheets [[buffer(1)]], constant Whole* groups [[buffer(2)]], constant float* clear [[buffer(3)]],
    Tex fills [[texture(0)]], Tex shades [[texture(1)]], Tex glass [[texture(2)]], Tex marks [[texture(3)]], Tex bends [[texture(4)]], Tex base [[texture(5)]], Tex rim [[texture(6)]], Tex below [[texture(7)]], Many soft [[texture(8)]], Tex joint [[texture(9)]], Out out [[texture(10)]]) {
    if (deep) p += uint2(v.low); else if (all(int2(p) >= v.low) && all(int2(p) < v.high)) return;
    float2 at = float2(p) + 0.5; float4 c, r = 0; Spot o; float open = 1 - v.flat;
    float square = 0; if (spot(sheets[0].from, at, o)) { square = onCanvas(o); r = rim.sample(even, o.uv, gradient2d(o.dx, o.dy)); r.a *= square; }
    // What is left of the picture at the end. Whatever is cut to the icon's shape before makes up for it, so that it isn't cut twice. (Laid
    // flat nothing is: a blur finds what lies beyond the icon's corners, as in the flat icon.)
    float in = mix(1, r.a, v.flat), uncut = pow(v.flat, 32); float3 last = r.xyz * (in > 1e-3 ? r.a / in * v.flat : 0);   // (the rim that lies over everything)
    if (v.begins) {
        c = v.mono ? float4(0) : float4(v.stage, 0);
        float here = max(in > 1e-3 ? min(r.a / in, 1.0) : 0, square * uncut);
        if (here > 0) {
            float4 b = base.sample(even, o.uv, gradient2d(o.dx, o.dy));
            if (!v.mono) b.rgb = rimmed(b.rgb, r.xyz, open); else if (v.screened) b.rgb = max(b.rgb + open * (r.x - r.y), 0.0);
            c.rgb = mix(c.rgb, b.rgb, here);
        }
    } else c = below.read(p);
    Parts t = { fills, shades, glass, marks, bends, rim, below, soft, joint, sheets, clear }; Eye eye = { in, uncut, 1 };
    for (int i = max(v.first, 1); i < v.last;) {
        int g = sheets[i].group, first = i; Whole whole = groups[g]; Laid l; l.seen = c; l.f = 0; l.m = 0; l.s = 0; l.keeps = 1; bool hit = false;
        for (; i < v.last && sheets[i].group == g; i++) hit = lay<0, deep>(v, groups[g], t, eye, first, i, at, c.rgb, l) || hit;
        whole.over *= v.flat;
        if (hit) c = grouped(whole, l.seen, l.f, l.m, l.s, l.keeps);
    }
    if (!v.ends) { out.write(c, p); return; }
    if (in <= 0) { out.write(float4(v.stage, 1), p); return; }
    if (v.mono) {
        float3 b = v.stage; if (r.a > 0) b = mix(b, v.screened ? v.plate : veiledOn(v.plate, float3(0), r.xy * open, false), r.a / in);
        c.rgb = v.screened ? 1 - (1 - b) * (1 - clamp(c.rgb + last.x - last.y, 0.0, 4.0) * v.tint) : veiledOn(b, c.rgb, last.xy, false);
        c.rgb = clamp(c.rgb, 0.0, 1.083);
    } else c.rgb = rimmed(c.rgb, last, 1);
    out.write(float4(mix(v.stage, c.rgb, in), 1), p);
}
typedef decltype(stack<false>) stacks;
template [[host_name("stack")]] kernel stacks stack<false>;
template [[host_name("stackThrough")]] kernel stacks stack<true>;   // for glass that bends others of its group

// ---- The same in the look of generation 26. Its glass bends nothing, its light is one number, and a group's shadow lies under all of it.
//
// A pixel's picture is its colour here, and how much is left of the thin line around the icon. In Clear and Tinted it is instead how far it is from
// what the plate has (0) to white (1), the light of the layers' own rims (white, whatever the tint) and how much of the plate these hide.

// The background with the thin line around the icon beside it (as `lightRimOld` has it).
kernel void placeBaseOld(uint2 p [[thread_position_in_grid]], constant int& mono [[buffer(0)]], In ground [[texture(0)]], In line [[texture(1)]], Out base [[texture(2)]]) {
    float4 g = ground.read(p), l = line.read(p); base.write(float4(mono ? float3(g.r, 0, 0) : g.rgb, l.r > 0 ? -l.a : l.a), p);
}
// What a layer adds to the shadow of the layers before it.
kernel void moreOld(uint2 p [[thread_position_in_grid]], In with [[texture(0)]], In without [[texture(1)]], Out out [[texture(2)]]) { out.write(with.read(p) - without.read(p), p); }
// `glass`: as `placeGlass` has it, how deep a pixel lies in it, in shares of how far its edge lets less through (`reach`), and whether that counts
// (`deepen`).
struct DepthOld { Place place; float unit; float reach; };
kernel void placeGlassOld(uint2 g [[thread_position_in_grid]], constant DepthOld& u [[buffer(0)]], In shape [[texture(0)]], In field [[texture(1)]], Out edges [[texture(2)]], Out glass [[texture(3)]]) {
    int2 at = int2(g) - stackPad; uint2 p = on(at + u.place.from, shape), q = uint2(at + u.place.at); float a = shape.read(p).a, cover, deep = around(p, field, a).depth; Around s = edged(p, field, shape, u.unit, cover);
    edges.write(float4(clamp(s.depth, -4096.0, 4096.0), any(s.outward != 0) ? atan2(s.outward.y, s.outward.x) : 9, 0, 0), q);
    glass.write(float4(cover, a, saturate(deep / (u.reach * u.unit)), deep > -0.5 ? 1 : 0), q);
}
struct ShineOld { GlassOld glass; Place place; };
kernel void lightLayerOld(uint2 g [[thread_position_in_grid]], constant ShineOld& u [[buffer(0)]], In edges [[texture(0)]], In glass [[texture(1)]], Out marks [[texture(2)]]) {
    uint2 q = uint2(int2(g) - stackPad + u.place.at); float2 e = edges.read(q).xy; Around s; s.depth = e.x; s.outward = e.y > 8 ? float2(0) : float2(cos(e.y), sin(e.y));
    float2 l = litOld(u.glass, s); marks.write(float4(l.x + l.y * glass.read(q).x), q);
}
// The rim (`rimmedOld`): the light it adds and how much it takes of what it falls on; the thin line, black, or white below 0; and the icon's shape.
kernel void lightRimOld(uint2 p [[thread_position_in_grid]], constant Rim& u [[buffer(0)]], constant float* rim [[buffer(1)]], In shape [[texture(0)]], In field [[texture(1)]], In base [[texture(2)]], Out out [[texture(3)]]) {
    float a = shape.read(p).a, to = dot(normalize(float2(p) + 0.5 - float2(shape.get_width(), shape.get_height()) / 2 + 1e-4), u.light), in = saturate(1 - around(p, field, a).depth / u.unit / rim[0]);
    float hides = in * (rim[2] * saturate((to - 0.2) / 0.8) + rim[3] * saturate((-to - 0.4) / 0.6));
    out.write(float4(in * rim[1] + 1.043 * hides, hides, base.read(p).a, a), p);
}

// That rim on something that covers `a` of the pixel.
static float3 rimmedOn(bool mono, float3 c, float2 rim, float a) { c *= 1 - rim.y; return c + a * (mono ? float3(0, rim.x, rim.y) : float3(rim.x)); }
static float3 linedOld(float3 c, float line) { return c * (1 - abs(line)) + max(-line, 0.0); }

// A pixel of the view while a group is laid there. `keeps`: how much of the group stays by what is seen of it; `y`, `deep`: where in the group's
// glass that is, for how much stays in the flat icon, where all of it goes by its topmost glass.
struct LaidOld { float3 seen; float4 f, s; float m, keeps, y, deep; };
static void overOld(thread LaidOld& r, float4 f, float own, float stays) {
    float was = r.f.a; r.f = f; r.keeps = own + was > 1e-4 ? (own * stays + (1 - own) * was * r.keeps) / (own + (1 - own) * was) : stays;
}
static float staysOld(constant float* clear, float y, float deep) { return clear[0] > 0 ? 1 - clearOld(clear[0], y, deep) : 1; }

// `lay` for this look.
template <int inner> static bool layOld(constant View& v, constant Whole& whole, thread const Parts& t, Eye eye, int first, int i, float2 at, thread LaidOld& r) {
    constant Sheet& l = t.sheets[i]; Spot o; if (!spot(l.from, at, o)) return false;
    float2 q = (o.uv - l.part.xy) / l.part.zw, past = 8 / (l.part.zw * l.n); if (any(q < -past) || any(q > 1 + past)) return false;
    if (inner) { o.dx *= eye.wide; o.dy *= eye.wide; }
    float on = onCanvas(o), open = 1 - v.flat, rims = open * v.rims, through = open * v.through; if (on <= 0) return false;
    float4 edge = 0; if (open > 0) edge = t.rim.sample(even, o.uv, gradient2d(o.dx, o.dy));
    if (open > 0 && eye.in > 1e-3) on *= max(min(edge.a / eye.in, 1.0), eye.uncut);
    float2 k = l.place.zw / l.part.zw, c = l.place.xy + q * l.place.zw; gradient2d d(o.dx * k, o.dy * k);
    float4 a = t.fills.sample(even, c, d) * on; float own = min(a.a * l.piece.opacity, 1.0), deep = -1; constant float* clear = t.clear + 33 * l.group;
    r.y = (o.uv.y * l.n - whole.fadeTop) / whole.fadeHeight;
    float4 g = 0; if (l.has & 1) { g = t.glass.sample(even, c, d); if (g.y >= 0.5) deep = g.z; if (g.w >= 0.5) r.deep = deep; }
    float stays = staysOld(clear, r.y, deep);
    if (l.has & 1) {
        float cover = g.x * on, is = g.y * on, n = l.has & 4 ? t.marks.sample(even, c, d).x * on : 0;
        if (l.looks & 2 && is > 0.002) {
            float2 q = clamp(o.uv * l.fine, 0.5, l.fine - 0.5) / float(t.soft.get_width()); float4 w = t.soft.sample(plain, q, l.soft);
            if (w.a > 1e-4) {
                r.seen = mix(r.seen, w.rgb / w.a, inner ? is * through : is);
                // (A blur spreads the light on the edge of what is behind it.)
                if (rims > 0 && any(edge.xy != 0)) r.seen = rimmedOn(v.mono, r.seen, max(edge.xy - t.rim.sample(even, o.uv, level(log2(6 * l.n / l.fine))).xy, 0.0) * rims * is, 1);
                if (inner < 2 && l.looks & 4) {   // the glass of its group behind it, as it shows that
                    float4 f = t.soft.sample(plain, q, l.soft + 1) / w.a; float m = t.soft.sample(plain, q, l.soft + 2).x / w.a; LaidOld s; s.seen = 0; s.f = 0; s.s = 0; s.m = 0; s.keeps = 1; s.y = 0; s.deep = -1;
                    int end = i; while (end > first && !(t.sheets[end - 1].has & 1)) end--;
                    int start = end; while (start > first && t.sheets[start - 1].has & 1) start--;
                    for (int k = first; k < start; k++) layOld<2>(v, whole, t, eye, first, k, at, s);
                    s.m = m + (1 - f.a) * s.m; overOld(s, f + (1 - f.a) * s.f, f.a, stays);
                    for (int k = end; k < i; k++) layOld<2>(v, whole, t, eye, first, k, at, s);
                    float by = is * through, stay = mix(r.f.a * r.keeps, s.f.a * s.keeps, by);
                    r.f = mix(r.f, s.f, by); r.m = mix(r.m, s.m, by); r.keeps = r.f.a > 1e-4 ? stay / r.f.a : stays;
                }
            }
        }
        // It hides the light on the glass behind it, but while they are apart no more of that than its fill does.
        r.m = n + r.m * (1 - cover * (1 - through * (1 - own * stays)));
    }
    // (Where the planes lie together a layer has the part of the group's shadow that those below it don't cast, else a whole one.)
    if (l.has & 2) { float4 h = t.shades.sample(even, c, d); if (l.has & 8 && v.flat > 0) h = mix(h, t.joint.sample(even, c, d), v.flat); h *= on; r.s = h + (1 - open * h.a) * r.s; }
    float2 rim = whole.mode == 0 ? edge.xy * rims * (l.piece.mode == 0 ? 1 : 1 - r.f.a) : 0;   // (what is blended shows the light below it)
    if (!v.mono) { a.rgb = rimmedOn(false, a.rgb, rim, a.a); overOld(r, layered(l.piece, a, r.f), own, stays); return true; }
    float4 f = layered(l.piece, float4(a.rgb * (1 - rim.y), a.a), float4(r.f.xxx, r.f.a));
    f.yz = own * rim + (1 - own) * r.f.yz; overOld(r, f, own, stays); return true;
}

// `addGroupOld` for this. `clear[2]`: whether the group hides the thin line around the icon.
static float4 groupedOld(constant View& v, constant Whole& u, constant float* clear, float line, LaidOld l) {
    float keeps = mix(l.keeps, staysOld(clear, l.y, l.deep), v.flat); float4 f = l.f * u.opacity, s = l.s * u.opacity; line *= 1 - clear[2] * f.a; f *= keeps;
    float3 only = v.mono ? float3(1, 0, 0) : float3(1), b = l.seen - (s.a - s.rgb) * only, c;
    if (u.mode == 0 || u.mode == 6 || f.a < 0.001) c = f.rgb + (u.mode == 6 ? 1 : 1 - f.a) * b;
    else { c = (1 - f.a) * b + f.a * mixed(u.mode, b, f.rgb / f.a); if (v.mono) c.yz = (1 - f.a) * b.yz + f.yz; }
    if (u.mode == 9 && f.a >= 0.001) c = saturate(c);
    return float4(c + l.m * u.opacity * only, line);
}

// `stackGatherAll` for this look.
kernel void stackGatherAllOld(uint2 p [[thread_position_in_grid]], constant Sheet& u [[buffer(0)]], constant View& v [[buffer(1)]], constant Sheet* sheets [[buffer(2)]], constant Whole& whole [[buffer(3)]], constant float* clear [[buffer(4)]], constant Which& n [[buffer(5)]],
    Tex fills [[texture(0)]], Tex shades [[texture(1)]], Tex glass [[texture(2)]], Tex marks [[texture(3)]], Tex bends [[texture(4)]], Tex rim [[texture(5)]], Tex below [[texture(6)]], Many soft [[texture(7)]], Tex joint [[texture(8)]], Out seen [[texture(9)]], Out colors [[texture(10)]], Out light [[texture(11)]]) {
    Parts t = { fills, shades, glass, marks, bends, rim, below, soft, joint, sheets, clear };
    p += uint2(u.startX, u.startY); float3 s = 0; float4 f = 0; float m = 0;
    float2 mid = (float2(p) + 0.5) / u.fine, at = seenAt(u.to, mid), step = float2(0.5 / u.fine, 0);
    Eye eye = { 1, pow(v.flat, 32), max(length(seenAt(u.to, mid + step.xy) - at), length(seenAt(u.to, mid + step.yx) - at)) };
    for (int i = 0; i < 4; i++) {
        at = seenAt(u.to, (float2(p) + (float2(i & 1, i >> 1) + 0.5) / 2) / u.fine); LaidOld r; r.seen = 0; r.f = 0; r.s = 0; r.m = 0; r.keeps = 1; r.y = 0; r.deep = -1;
        for (int j = 0; j < 4; j++) r.seen += below.sample(plain, (at + (float2(j & 1, j >> 1) * 0.5 - 0.25) * eye.wide) / v.size).rgb / 4;
        for (int k = n.first; k < n.i; k++) {   // (only the glass next to it: the layers before and after that lie where they are)
            if (sheets[k].has & 1) layOld<1>(v, whole, t, eye, n.first, k, at, r);
            else if (k + 1 < n.i && sheets[k + 1].has & 1) { r.f = 0; r.m = 0; r.keeps = 1; }
        }
        s += r.seen; f += r.f; m += r.m;
    }
    seen.write(float4(s / 4, 1), p); colors.write(f / 4, p); light.write(float4(m / 4, 0, 0, 0), p);
}

// `stack` for this look.
kernel void stackOld(uint2 p [[thread_position_in_grid]], constant View& v [[buffer(0)]], constant Sheet* sheets [[buffer(1)]], constant Whole* groups [[buffer(2)]], constant float* clear [[buffer(3)]],
    Tex fills [[texture(0)]], Tex shades [[texture(1)]], Tex glass [[texture(2)]], Tex marks [[texture(3)]], Tex bends [[texture(4)]], Tex base [[texture(5)]], Tex rim [[texture(6)]], Tex below [[texture(7)]], Many soft [[texture(8)]], Tex joint [[texture(9)]], Out out [[texture(10)]]) {
    float2 at = float2(p) + 0.5; float4 c, r = 0; Spot o; float open = 1 - v.flat;
    float square = 0; if (spot(sheets[0].from, at, o)) { square = onCanvas(o); r = rim.sample(even, o.uv, gradient2d(o.dx, o.dy)); r.a *= square; }
    float in = mix(1, r.a, v.flat), uncut = pow(v.flat, 32); float3 last = r.xyz * (in > 1e-3 ? r.a / in * v.flat : 0);   // (as in `stack`)
    if (v.begins) {
        c = float4(v.mono ? float3(0) : v.stage, 1); float here = max(in > 1e-3 ? min(r.a / in, 1.0) : 0, square * uncut);
        if (here > 0) {
            float3 b = rimmedOn(v.mono, base.sample(even, o.uv, gradient2d(o.dx, o.dy)).rgb, r.xy * open, 1);
            c.rgb = mix(c.rgb, v.mono ? b : linedOld(b, r.z * open), here);
        }
    } else c = below.read(p);
    Parts t = { fills, shades, glass, marks, bends, rim, below, soft, joint, sheets, clear }; Eye eye = { in, uncut, 1 };
    for (int i = max(v.first, 1); i < v.last;) {
        int g = sheets[i].group, first = i; LaidOld l; l.seen = c.rgb; l.f = 0; l.s = 0; l.m = 0; l.keeps = 1; l.y = 0; l.deep = -1; bool hit = false;
        for (; i < v.last && sheets[i].group == g; i++) hit = layOld<0>(v, groups[g], t, eye, first, i, at, l) || hit;
        if (hit) c = groupedOld(v, groups[g], clear + 33 * g, c.w, l);
    }
    if (!v.ends) { out.write(c, p); return; }
    if (in <= 0) { out.write(float4(v.stage, 1), p); return; }
    if (v.mono) {
        // On the plate it goes from that to the tint, and further. Beside it the stage takes the plate's place, and shadows darken that.
        float3 b = v.plate * v.tint, on = b + (v.tint - b) * c.x, off = v.stage * (1 + min(c.x, 0.0)) + (v.tint - v.stage) * saturate(c.x) + v.tint * max(c.x - 1, 0.0);
        c.rgb = mix(off - c.z * v.stage, on - c.z * b, r.a / in) + c.y;
    }
    c.rgb = toCoded(back * toLinear(max(toCoded(toP3 * toLinear(rimmedOn(false, c.rgb, last.xy, 1))), 0.0)));   // (as in `rimmedOld`)
    out.write(float4(mix(v.stage, v.mono ? c.rgb : linedOld(c.rgb, last.z * c.w), in), 1), p);
}
