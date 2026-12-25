/** The drawing, as in the Swift version's Shaders.metal. Lengths in pixels. `look.ts` has the numbers, `renderer.ts` the order. */
export const shaders = /* wgsl */ `
@group(0) @binding(0) var t0: texture_2d<f32>;
@group(0) @binding(1) var t1: texture_2d<f32>;
@group(0) @binding(2) var t2: texture_2d<f32>;
@group(0) @binding(3) var t3: texture_2d<f32>;
@group(0) @binding(4) var t4: texture_2d<f32>;
@group(0) @binding(8) var out: texture_storage_2d<rgba16float, write>;
@group(0) @binding(8) var fine: texture_storage_2d<rgba32float, write>;
@group(0) @binding(9) var single: texture_storage_2d<r32float, write>;
@group(0) @binding(10) var<storage, read> list: array<f32>;
@group(0) @binding(11) var even: sampler;

fn size(t: texture_2d<f32>) -> vec2i { return vec2i(textureDimensions(t)); }
fn at(t: texture_2d<f32>, p: vec2i) -> vec4f { return textureLoad(t, p, 0); }
fn luma(c: vec3f) -> f32 { return dot(c, vec3f(0.2126, 0.7152, 0.0722)); }

// ---- A layer's artwork

// A bitmap in its place, across and then down: \`list\` has each column's (row's) first pixel, and what it and those after it count.
struct Fit { taps: f32, down: f32, cut: f32, p3: f32 }   // (cut: see \`passes\`; p3: the picture is in Display P3, and becomes sRGB)
@group(0) @binding(12) var<uniform> fit: Fit;
@compute @workgroup_size(8, 8) fn place(@builtin(global_invocation_id) g: vec3u) {
  let p = vec2i(g.xy); let end = size(t0) - 1; let n = i32(fit.taps); let down = fit.down > 0; let row = select(p.x, p.y, down) * (n + 1); let first = i32(list[row]); var s = vec4f();
  for (var i = 0; i < n; i++) {
    let w = list[row + 1 + i]; if (w == 0) { continue; }
    s += w * at(t0, clamp(select(vec2i(first + i, p.y), vec2i(p.x, first + i), down), vec2i(0), end));
  }
  if (fit.cut != 2) {
    s.a = clamp(max(s.a, select(0, max(s.r, max(s.g, s.b)), fit.cut == 1)), 0, 1);
    s = vec4f(clamp(s.rgb, vec3f(0), vec3f(select(1, s.a, fit.cut == 3))), s.a);
  }
  if (fit.p3 > 0 && s.a > 0) { s = vec4f(toCoded(fromP3 * toLinear(s.rgb / s.a)) * s.a, s.a); }
  textureStore(out, p, s);
}

// Artwork cut at the edges of its page (\`frame\`) and of what is drawn (\`extent\`), and painted: a gradient from one color to another, eased,
// mixed premultiplied, in gamma-encoded values. (A layer's glass and its own fill are a rectangle around its artwork, cut out by the
// artwork: edges on that rectangle are cut twice, and so are fainter.)
struct Dress { frame: vec4f, extent: vec4f, start: vec4f, stop: vec4f, line: vec4f, painted: f32 }
@group(0) @binding(12) var<uniform> dress_: Dress;
fn cover(i: i32, a: f32, b: f32) -> f32 {
  if (i != i32(a) && i != i32(b)) { return 1; }
  let c = saturate(min(f32(i) + 1, b) - max(f32(i), a)); let k = c * c * (3 - 2 * c); return select(k, 1, k > 0.9999);
}
@compute @workgroup_size(8, 8) fn dress(@builtin(global_invocation_id) g: vec3u) {
  let u = dress_; let p = vec2i(g.xy); var a = at(t0, p);
  if (u.painted > 0) {
    let way = u.line.zw - u.line.xy; let t = saturate(dot(vec2f(p) + 0.5 - u.line.xy, way) / max(dot(way, way), 1e-9));
    a = mix(u.start, u.stop, t * t * (3 - 2 * t)) * a.a;
  }
  textureStore(out, p, a * cover(p.x, u.frame.x, u.frame.z) * cover(p.y, u.frame.y, u.frame.w) * cover(p.x, u.extent.x, u.extent.z) * cover(p.y, u.extent.y, u.extent.w));
}
// The icon's background: a straight gradient down, over everything.
struct Ground { first: vec4f, last: vec4f, top: f32, height: f32 }
@group(0) @binding(12) var<uniform> ground_: Ground;
@compute @workgroup_size(8, 8) fn ground(@builtin(global_invocation_id) g: vec3u) {
  let u = ground_; textureStore(out, g.xy, mix(u.first, u.last, saturate((f32(g.y) + 0.5 - u.top) / u.height)));
}

// ---- How far a pixel lies inside a shape, and the way out of it

// Each pixel at the outline knows where the outline runs through it.
// \`ends\`: whether the shape ends at the canvas's top, right, bottom and left, and how far beyond it; -1: it goes on there.
fn alpha(shape: texture_2d<f32>, p: vec2i, ends: vec4f) -> f32 {
  let end = size(shape) - 1;
  if ((p.y < 0 && ends[0] >= 0) || (p.x > end.x && ends[1] >= 0) || (p.y > end.y && ends[2] >= 0) || (p.x < 0 && ends[3] >= 0)) { return 0; }
  return at(shape, clamp(p, vec2i(0), end)).a;
}
// The way into the shape, and across a straight edge that way round how far the middle of a pixel is from it which it covers this much, and back.
fn uphill(v: array<f32, 9>) -> vec2f {
  let g = vec2f(v[2] + 2 * v[5] + v[8] - v[0] - 2 * v[3] - v[6], v[6] + 2 * v[7] + v[8] - v[0] - 2 * v[1] - v[2]) / 8;
  return g / max(length(g), 0.001);
}
fn away(cover: f32, g: vec2f) -> f32 {
  let n = abs(g); let most = max(n.x, n.y); let least = min(n.x, n.y); let part = min(cover, 1 - cover);
  let d = select((0.5 - part) * most, 0.5 * (most + least) - sqrt(max(2 * most * least * part, 0)), part < 0.5 * least / max(most, 0.001));
  return select(-d, d, cover >= 0.5);
}
fn covered(d: f32, g: vec2f) -> f32 {
  let n = abs(g); let most = max(n.x, n.y); let least = min(n.x, n.y); let end = 0.5 * (most + least); let e = min(abs(d), end); var part = 0.5 - e / most;
  if (e > 0.5 * (most - least)) { part = (end - e) * (end - e) / (2 * most * least); }
  return select(part, 1 - part, d >= 0);
}
// How much of a pixel the shape covers. Where a drawing puts two pieces side by side, as a line around a shape that is cut along it, the
// pixels between them come out covered less than they are. Next to the outline that would pass for the outline itself and shift it to and
// fro: there the pixel further out tells how much it should be. (Not in a bitmap, whose own soft edges look the same.)
fn mended(shape: texture_2d<f32>, p: vec2i, ends: vec4f) -> f32 {
  let here = alpha(shape, p, ends); if (here <= 0.5 || here >= 0.998) { return here; }
  var v: array<f32, 9>; for (var i = 0; i < 9; i++) { v[i] = alpha(shape, p + vec2i(i % 3, i / 3) - 1, ends); }
  let g = uphill(v); let into = select(vec2i(0, select(-1, 1, g.y > 0)), vec2i(select(-1, 1, g.x > 0), 0), abs(g.x) >= abs(g.y));
  let beyond = alpha(shape, p - into, ends);
  if (beyond <= 0.002 || alpha(shape, p - 2 * into, ends) >= 0.5 || max(alpha(shape, p + into, ends), alpha(shape, p + 2 * into, ends)) < 0.998) { return here; }
  let should = covered(away(beyond, g) + max(abs(g.x), abs(g.y)), g);
  return select(here, should, should > here + 0.03);
}
struct Edge { ends: vec4f, drawn: f32, mend: f32 }
@group(0) @binding(12) var<uniform> edge: Edge;
@compute @workgroup_size(8, 8) fn seed(@builtin(global_invocation_id) id: vec3u) {
  let ends = edge.ends; let p = vec2i(id.xy); let end = size(t0) - 1; var by = array(vec2i(1, 0), vec2i(-1, 0), vec2i(0, 1), vec2i(0, -1));
  var here = alpha(t0, p, ends); let inside = here >= 0.5; var on = false;
  for (var i = 0; i < 4; i++) { on = on || (alpha(t0, p + by[i], ends) >= 0.5) != inside; }
  if (!on) { textureStore(fine, p, vec4f(-1e6)); return; }
  // The outline runs through pixels partly covered whose neighbor lies on its other side, and between two that are all in and all out.
  var v: array<f32, 9>;
  for (var i = 0; i < 9; i++) { let q = p + vec2i(i % 3, i / 3) - 1; if (edge.mend > 0) { v[i] = mended(t0, q, ends); } else { v[i] = alpha(t0, q, ends); } }
  // On a half clear bitmap it runs where the alpha is a half, not where half of the pixel is covered: \`level\` of the way up to \`full\`.
  // (What is drawn from outlines counts as full; less than that is only thin there.)
  var full = 0.0; for (var i = 0; i < 9; i++) { full = max(full, v[i]); }
  if (full >= 0.998 || edge.drawn > 0) { full = 1; } else { for (var i = 0; i < 9; i++) { v[i] /= full; } }
  let level = 0.5 / full; here = v[4]; let partly = here > 0.002 && here < 0.998; let next = vec4f(v[5], v[3], v[7], v[1]); on = false;
  for (var i = 0; i < 4; i++) { on = on || ((next[i] >= level) != inside && (partly || next[i] <= 0.002 || next[i] >= 0.998)); }
  if (!on) { textureStore(fine, p, vec4f(-1e6)); return; }
  let g = uphill(v); var far = away(here, g) - away(level, g);
  if (here >= 0.99) { far += max(max(select(0, ends[0], p.y == 0), select(0, ends[1], p.x == end.x)), max(select(0, ends[2], p.y == end.y), select(0, ends[3], p.x == 0))); }
  textureStore(fine, p, vec4f(vec2f(p) + 0.5 - g * far, g));
}
fn apart(a: vec2f, b: vec2f) -> f32 { let d = a - b; return dot(d, d); }
struct Jump { step: f32 }
@group(0) @binding(12) var<uniform> jump_: Jump;
@compute @workgroup_size(8, 8) fn jump(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let n = size(t0); let here = vec2f(p) + 0.5; var best = at(t0, p); var d = apart(here, best.xy);
  for (var y = -1; y <= 1; y++) { for (var x = -1; x <= 1; x++) {
    let q = p + vec2i(x, y) * i32(jump_.step); if (any(q < vec2i(0)) || any(q >= n)) { continue; }
    let s = at(t0, q); let e = apart(here, s.xy); if (e < d) { d = e; best = s; }
  } }
  textureStore(fine, p, best);
}

// ---- Light

// One light's share: falls off from the edge (\`step\`: to a quarter and a clear end; one a pixel wide doesn't fall off, one of three
// all the way), and with the angle between edge and light. \`unit\`: a canvas unit in pixels.
fn lobe(depth: f32, facing: f32, reach: f32, cosSpread: f32, step: bool, bias: f32, unit: f32, rim: bool) -> f32 {
  let t = saturate(depth / reach); let r = select(1 - t, 1 - 0.75 * t * select(smoothstep(1, 3, reach * unit), 1, rim), step);
  let l = r * saturate((facing - cosSpread) / (1 - cosSpread));
  return l / ((1 - l) * (1 / bias - 2) + 1) * saturate(max(reach * unit, 1) - depth * unit + 0.5);
}
// The angle's share of two equal lights from opposite ends together. Wide ones overlap at the sides, where they join as in Screen.
fn both(to: f32, cosSpread: f32) -> f32 { return 1 - (1 - saturate((to - cosSpread) / (1 - cosSpread))) * (1 - saturate((-to - cosSpread) / (1 - cosSpread))); }

struct Around { depth: f32, outward: vec2f }
fn around(p: vec2i, field: texture_2d<f32>, a: f32) -> Around {
  // The outline is known where it crosses pixels: as short straight pieces there, else the way out would wobble.
  let f = at(field, p); var v = f.xy - (vec2f(p) + 0.5); let along = vec2f(-f.w, f.z); v -= along * clamp(dot(v, along), -0.7, 0.7);
  let d = length(v); let inside = a >= 0.5;
  return Around(select(-d, d, inside), select(vec2f(), select(-v, v, inside) / max(d, 1e-4), d > 1e-4));
}
// The way out as the light on a layer's edges takes it: where the depth falls between two points \`reach\` pixels to either side. (In
// narrow places and corners not the way to the nearest edge: the light of one side runs over into the other there.)
fn slope(p: vec2i, field: texture_2d<f32>, shape: texture_2d<f32>, reach: f32) -> vec2f {
  let end = size(shape) - 1; let whole = i32(reach); var v: vec4f; var by = array(vec2i(-1, 0), vec2i(1, 0), vec2i(0, -1), vec2i(0, 1));
  for (var i = 0; i < 4; i++) {
    let q = clamp(p + by[i] * whole, vec2i(0), end); let r = clamp(p + by[i] * (whole + 1), vec2i(0), end);
    v[i] = mix(around(q, field, at(shape, q).a).depth, around(r, field, at(shape, r).a).depth, reach - f32(whole));
  }
  let g = vec2f(v[0] - v[1], v[2] - v[3]); let l = length(g); return select(vec2f(), g / max(l, 1e-4), l > 1e-4);
}

// ---- A group

fn mixed(mode: i32, b: vec3f, s: vec3f) -> vec3f {
  switch (mode) {
    case 1: { return min(b, s); }
    case 2: { return b * s; }
    case 3: { return b + s - 1; }
    case 4: { return max(b, s); }
    case 5: { return b + s - b * s; }
    case 6: { return b + s; }
    case 7: { return select(1 - 2 * (1 - b) * (1 - s), 2 * b * s, b <= vec3f(0.5)); }
    case 8: { return select(1 - 2 * (1 - b) * (1 - s), 2 * b * s, s <= vec3f(0.5)); }
    case 9: { return (1 - 2 * s) * b * b + 2 * s * b; }
    default: { return s; }
  }
}
// A layer over the group's layers so far: their color and cover.
struct Piece { opacity: f32, mode: f32, gray: f32, masked: f32 }
fn layered(u: Piece, art: vec4f, f: vec4f) -> vec4f {
  let mode = i32(u.mode); var a = art;
  // (A bitmap filled with a color is that color, blended whole and then seen through the bitmap. It only makes a difference to
  // the modes whose result isn't in proportion to the cover.)
  let mask = select(1, a.a, u.masked > 0 && a.a > 0); a *= u.opacity / mask; if (u.gray > 0) { a = vec4f(vec3f(luma(a.rgb)), a.a); }   // (the fills and gradients are gray already)
  var c = a.rgb + (1 - a.a) * f.rgb;
  if (mode != 0 && a.a > 0.001 && f.a > 0.001) { let own = a.rgb / a.a; c += a.a * f.a * (mixed(mode, f.rgb / f.a, own) - own); }
  var cover = a.a + (1 - a.a) * f.a;
  if (mode == 3 || mode == 6) { cover = min(a.a + f.a, 1); }   // these two add their covers too
  if (mode == 3) { c = cover - (f.a - f.rgb) - (a.a - a.rgb); }
  // Soft Light keeps to sRGB where it draws; in Clear and Tinted the two that add are cut at black and white, though not in color.
  if (select(u.gray > 0 && (mode == 3 || mode == 6), a.a > 0.001, mode == 9)) { c = clamp(c, vec3f(0), vec3f(cover)); }
  return mix(f, vec4f(c, cover), mask);
}
@group(0) @binding(12) var<uniform> piece: Piece;
@compute @workgroup_size(8, 8) fn addLayer(@builtin(global_invocation_id) id: vec3u) { let p = vec2i(id.xy); textureStore(out, p, layered(piece, at(t0, p), at(t1, p))); }

// Shapes that make one piece of glass.
@compute @workgroup_size(8, 8) fn join(@builtin(global_invocation_id) id: vec3u) { let p = vec2i(id.xy); textureStore(out, p, vec4f(1 - (1 - at(t0, p).a) * (1 - at(t1, p).a))); }

// A piece of glass's own light, over that of the glass under it. marks: sharp highlight, dark edge, soft highlight, dark band
// around it (on its own as it doesn't add to the dark of the groups below).
struct Glass { light: vec2f, unit: f32, darkEdges: f32, sharp: f32, soft: f32, bright: f32, dark: f32, band: f32, spread: f32 }   // (lengths in canvas units)
@group(0) @binding(12) var<uniform> glass: Glass;
// Where a pixel lies in the glass, for its light; \`cover\`: how much of the light under it the glass hides there.
struct Edged { s: Around, cover: f32 }
fn edged(p: vec2i, field: texture_2d<f32>, shape: texture_2d<f32>, unit: f32) -> Edged {
  let a = at(shape, p).a; var s = around(p, field, a); s.outward = slope(p, field, shape, max(8 * unit, 1));   // (8 canvas units, at every size)
  // Where the edge runs along the pixels and covers less than half of them, those fade faster and the ones behind them count as nearer to it.
  let along = saturate(1 - 10 * min(abs(s.outward.x), abs(s.outward.y)));
  if (a >= 0.5 && s.depth > 0.5 && s.depth < 1) { s.depth = mix(s.depth, max(1.35 * s.depth - 0.445, 0.5), along); }
  let cover = saturate(s.depth + 0.5); return Edged(s, mix(cover, min(cover, max(1.17 * cover - 0.087, 0)), along));
}
// (\`a\`: how much of the pixel the shape covers.)
fn lit(u: Glass, s: Around, a: f32) -> vec4f {
  let d = s.depth / u.unit; let to = dot(s.outward, u.light); var side = abs(s.outward.x * u.light.y - s.outward.y * u.light.x); var outside = 0.0; var dark = 0.0;
  let sharp = u.bright * (lobe(d, to, u.sharp, 0, true, 0.5, u.unit, false) + lobe(d, -to, u.sharp, 0.5, true, 0.5, u.unit, false));
  let soft = lobe(d, to, u.soft, 0.5, false, 0.08, u.unit, false) + lobe(d, -to, u.soft, 0.5, false, 0.08, u.unit, false);
  if (u.darkEdges > 0) { dark = u.dark * lobe(d, side, u.sharp, u.spread, true, 0.2, u.unit, false); }
  else { side = (side - u.spread) / (1 - u.spread); outside = u.band * side / ((1 - side) * 3 + 1) * saturate((u.sharp + d) * u.unit + 0.5) * saturate(1.5 - s.depth) * (1 - a); }   // a band of one strength around it (not inside a half clear shape)
  return vec4f(sharp, dark, soft, outside);
}
@compute @workgroup_size(8, 8) fn addGlass(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let e = edged(p, t1, t0, glass.unit); let n = lit(glass, e.s, at(t0, p).a); let m = at(t2, p) * (1 - e.cover);
  textureStore(out, p, vec4f(n.xyz * e.cover + m.xyz, max(m.w, n.w)));   // (as strong however clear the layer or its colors are)
}

// What a piece of glass shows of the picture below: bent along the way out of the shape. rgb: times how much of the pixel counts.
struct Lens { strength: f32, reach: f32, inset: f32 }   // in pixels; inset: how far from the edge it counts, for the blur (0: everywhere)
@group(0) @binding(12) var<uniform> lens: Lens;
// Between the pixels; nothing past the canvas.
fn between(t: texture_2d<f32>, p: vec2f) -> vec4f {
  let n = vec2f(size(t)); let k = saturate(p + 0.5) * saturate(n + 0.5 - p); return textureSampleLevel(t, even, p / n, 0) * k.x * k.y;
}
fn bent(t: f32) -> f32 { return 1 - sqrt(max(1 - (1 - t) * (1 - t), 0)); }
// Depth and way out for bending, evened over the pixels around: far from the edge a small wobble would bend into jagged lines.
@compute @workgroup_size(8, 8) fn ways(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let here = around(p, t0, at(t1, p).a); var way = vec2f(); var depth = 0.0; var sum = 0.0; let n = size(t0);
  for (var y = -3; y <= 3; y++) { for (var x = -3; x <= 3; x++) {
    let q = p + vec2i(x, y); if (any(q < vec2i(0)) || any(q >= n)) { continue; }
    let s = around(q, t0, at(t1, q).a); if (s.depth * here.depth <= 0) { continue; }
    let w = exp(-0.5 * f32(x * x + y * y) / 2.25); way += w * s.outward; depth += w * (s.depth + dot(vec2f(f32(x), f32(y)), s.outward)); sum += w;
  } }
  let l = length(way);
  if (sum > 0 && l > 1e-4) { textureStore(fine, p, vec4f(depth / sum, way / l, 1)); } else { textureStore(fine, p, vec4f(here.depth, here.outward, 1)); }
}
@compute @workgroup_size(8, 8) fn look(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let u = lens; let middle = vec2f(p) + 0.5; let here = at(t0, p); let v = at(t1, p); var c = vec3f();
  if (u.strength == 0) { textureStore(out, p, here); return; }
  for (var i = 0; i < 4; i++) {
    let o = vec2f(f32(i & 1), f32(i >> 1)) * 0.5 - 0.25; let d = v.x - dot(o, v.yz); let bend = select(u.strength * bent(saturate(d / u.reach)), 0, d <= 0);
    let q = between(t0, middle + o - v.yz * bend); c += q.rgb + (1 - q.a) * here.rgb;   // past the canvas: as if not bent
  }
  textureStore(out, p, vec4f(c / 4, 1) * select(1, saturate(v.x - u.inset + 0.5), u.inset > 0));
}
// The picture below with that in place, where the glass is.
@compute @workgroup_size(8, 8) fn addLook(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let a = at(t0, p); let b = at(t2, p); textureStore(out, p, select(b, mix(b, vec4f(a.rgb / max(a.a, 1e-4), 1), at(t1, p).a), a.a > 1e-4));
}

// How deep each pixel lies in the group's topmost glass there. (y: whether there is one)
@compute @workgroup_size(8, 8) fn deepen(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let d = around(p, t0, at(t1, p).a).depth; let u = at(t2, p); textureStore(out, p, vec4f(select(max(d, u.x), d, d > -0.5 || u.y == 0), 1, 0, 0));
}
// The ring inside the edge that casts a layer's shadow, in the layer's color or black. (By the topmost glass's edge: where
// one glass lies on another of its group, the lower one casts a shadow there as well.)
struct Cast { unit: f32, opacity: f32, colored: f32, bright: f32, ring: f32 }
@group(0) @binding(12) var<uniform> cast_: Cast;
@compute @workgroup_size(8, 8) fn ring(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let u = cast_; let a = at(t0, p); let d = at(t1, p).x; let r = min(a.a, saturate(d + 0.5)) * saturate(u.ring * u.unit - d + 0.5) * u.opacity;   // (not the soft surroundings some pictures have)
  textureStore(out, p, vec4f(select(vec3f(), a.rgb / max(a.a, 0.001) * u.bright * r, u.colored > 0 && a.a > 0.001), r));
}
// By the weights in \`list\`. (\`onPlate\`: beyond the canvas lies what the groups lie on, not nothing.)
struct Blur { way: vec2f, reach: f32, down: f32, onPlate: f32 }
@group(0) @binding(12) var<uniform> blur_: Blur;
@compute @workgroup_size(8, 8) fn blur(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy) - vec2i(0, i32(blur_.down)); let end = size(t0) - 1; let r = i32(blur_.reach); let way = vec2i(blur_.way); var s = vec4f();
  for (var i = -r; i <= r; i++) {
    let q = p + way * i; let c = clamp(q, vec2i(0), end);
    if (all(q == c)) { s += at(t0, q) * list[i + r]; } else if (blur_.onPlate > 0) { s += vec4f(at(t1, c).rgb, 1) * list[i + r]; }
  }
  textureStore(out, id.xy, s);
}
@compute @workgroup_size(8, 8) fn addShadow(@builtin(global_invocation_id) id: vec3u) { let p = vec2i(id.xy); let a = at(t0, p); textureStore(out, p, a + (1 - a.a) * at(t1, p)); }

// The group onto the picture: its shadow, its fills with the group's blend mode, its highlights and dark edges.
struct Whole { opacity: f32, mode: f32, fadeTop: f32, fadeHeight: f32, over: f32, veil: f32, multiplies: f32 }
@group(0) @binding(12) var<uniform> whole: Whole;
// A color with its gray put between \`black\` and \`white\`, and a quarter more colorful.
fn vivid(c: vec3f, black: f32, white: f32) -> vec3f { let y = luma(c); return black + (white - black) * y + 1.25 * (c - y); }
fn darkened(c: vec3f, by: f32) -> vec3f { return mix(c, vivid(c, -0.15, 0.7), by); }
fn undarkened(c: vec3f, by: f32) -> vec3f { let y = luma(c); return (y + 0.15 * by) / (1 - 0.15 * by) + (c - y) / (1 + 0.25 * by); }
// The same in Clear, where the picture is a veil for whatever lies behind: how white (x), and how dark from shadows (y) and
// dark edges (z). Grays in, for all three.
fn veiled(u: Whole, below: vec4f, fills: vec4f, s: vec4f, m: vec3f, keeps: f32) -> vec4f {
  let f = vec4f(fills.rgb * u.veil, fills.a); let mode = i32(u.mode); let b = (1 - s.a) * below.x; var shade = s.a + (1 - s.a) * below.y; var c: f32; let a = f.a * keeps;
  if (mode == 6) { c = b + keeps * clamp(f.r, 0, max(1 - b, 0)); } else { c = (1 - a) * b; if (f.a >= 0.001) { c += a * mixed(mode, vec3f(b), f.rgb / f.a).x; } }
  // Darkness blends as a light would that is white where nothing is dark: the fills' is white there.
  var lit = 1 - vec3f(shade, below.z, 0);
  if (mode == 6) { lit += keeps * min(vec3f(f.a), 1 - lit); } else if (f.a >= 0.001) { lit = (1 - a) * lit + a * mixed(mode, lit, vec3f(1)); }
  shade = 1 - lit.x; let edge = max(1 - lit.y, m.y);
  c += m.x * (1 - c); c += m.z * (1 - c);
  return vec4f(c, shade, edge, 1);
}
// \`below\`: the picture, and how dark dark edges have made it (not in a veil, which keeps that itself); the same comes back.
fn grouped(u: Whole, below: vec4f, fills: vec4f, marks: vec4f, shadow: vec4f, keeps: f32) -> vec4f {
  let s = shadow * u.opacity; let m = marks * u.opacity; let mode = i32(u.mode);
  var f = vec4f(fills.rgb * (1 - u.over * (s.a - s.rgb)), fills.a) * u.opacity;   // a clear glass's shadow falls on its own group too, a little: multiplied
  if (u.veil > 0) { return veiled(u, below, f, s, vec3f(m.x, max(m.y, m.w), m.z), keeps); }
  let b = below.rgb * (1 - s.a) + select(s.rgb, below.rgb * s.rgb, u.multiplies > 0); var c: vec3f;   // (whatever the group's mode)
  if (mode == 6) { c = b + keeps * clamp(f.rgb, vec3f(0), max(1 - b, vec3f(0))); }   // (cut at white with its opacity, before the light it lets through)
  else {
    f *= keeps;
    if (mode == 0 || f.a < 0.001) { c = f.rgb + (1 - f.a) * b; } else { c = (1 - f.a) * b + f.a * mixed(mode, b, f.rgb / f.a); }
    if (mode == 9 && f.a >= 0.001) { c = saturate(c); }
  }
  c += (m.x + m.z) * (vivid(c, 0.2, 1.2) - c);
  c = darkened(c, m.y);
  // How dark edges have made it here, as far as this group's fills let it through. A band around glass doesn't add to that: the deeper of the two counts.
  var dark = 1 - (1 - below.w * (1 - f.a)) * (1 - m.y);
  if (m.w > dark) { c = darkened(undarkened(c, dark), m.w); dark = m.w; }
  return vec4f(c, dark);
}
fn faded(first: i32, y: f32) -> f32 { let x = saturate(y) * 32; let i = min(i32(x), 31); return mix(list[first + i], list[first + i + 1], x - f32(i)); }   // (\`first\`: where its 33 numbers begin)
@compute @workgroup_size(8, 8) fn addGroup(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let keeps = 1 - faded(0, (f32(p.y) + 0.5 - whole.fadeTop) / whole.fadeHeight);   // a group lets through more towards its bottom, all its layers alike
  let c = grouped(whole, vec4f(at(t0, p).rgb, at(t4, p).x), at(t1, p), at(t2, p), at(t3, p), keeps);
  textureStore(out, p, vec4f(c.rgb, 1)); textureStore(single, p, vec4f(select(c.w, 0, whole.veil > 0)));
}

// ---- The icon's own shape: its rim over everything, and the cut

struct Rim { light: vec2f, unit: f32, line: f32 }
@group(0) @binding(12) var<uniform> rim_: Rim;
fn toLinear(c: vec3f) -> vec3f { let a = abs(c); return sign(c) * select(pow((a + 0.055) / 1.055, vec3f(2.4)), a / 12.92, a <= vec3f(0.04045)); }
fn toCoded(c: vec3f) -> vec3f { let a = abs(c); return sign(c) * select(1.055 * pow(a, vec3f(1 / 2.4)) - 0.055, a * 12.92, a <= vec3f(0.0031308)); }
const toP3 = mat3x3f(0.8224620, 0.0331942, 0.0170826, 0.1775380, 0.9668058, 0.0723974, 0, 0, 0.9105200);
const fromP3 = mat3x3f(1.2249402, -0.0420570, -0.0196376, -0.2249402, 1.0420570, -0.0786360, 0, 0, 1.0982736);
// Colors end at Display P3's own limits, a little above white.
fn cut(c: vec3f) -> vec3f { return toCoded(fromP3 * toLinear(clamp(toCoded(toP3 * toLinear(c)), vec3f(0), vec3f(1.083)))); }
// How much lighter and how much darker it makes the picture, \`d\` canvas units inside.
fn rimLight(d: f32, outward: vec2f, light: vec2f, unit: f32) -> vec2f {
  let to = dot(outward, light); let side = abs(outward.x * light.y - outward.y * light.x);
  return vec2f(1.1 * (0.2 * lobe(d, both(to, -0.5), 10, 0, true, 0.5, unit, true) + 0.5 * lobe(d, to, 40, 0, false, 0.08, unit, true) + 0.25 * lobe(d, -to, 40, 0, false, 0.08, unit, true)),
               0.2 * lobe(d, side, 10, 0.5, true, 0.5, unit, true));
}
// Over that a thin line at the edge (z), as many pixels wide at every size: black on what is nearly white, white on what is nearly black.
fn rimmed(picture: vec3f, rim: vec3f, by: f32) -> vec3f {
  let c = cut(picture + by * (rim.x - rim.y)); let y = luma(c); let line = by * rim.z;
  return mix(mix(c, vec3f(0), line * 0.12 * saturate((y - 0.9) / 0.1)), vec3f(1), line * 0.15 * saturate((0.1 - y) / 0.1));
}
// The light goes by where on the icon a point lies, seen from the middle, not by which way the edge there faces.
fn fromMiddle(p: vec2i, shape: texture_2d<f32>) -> vec2f { return normalize(vec2f(p) + 0.5 - vec2f(size(shape)) / 2 + 1e-4); }
@compute @workgroup_size(8, 8) fn finish(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let a = at(t1, p).a; let s = around(p, t2, a); let r = rimLight(s.depth / rim_.unit, fromMiddle(p, t1), rim_.light, rim_.unit);
  textureStore(out, p, vec4f(rimmed(at(t0, p).rgb, vec3f(r, saturate(rim_.line - s.depth + 0.5)), 1) * a, a));
}

// ---- Clear and Tinted: the plate they lie on

// A plate of glass over a background picture: bent towards the icon's middle along the edge, then lighter or darker, and towards the tint (this in sRGB,
// though with the tint's numbers in Display P3).
struct Pane { tint: vec3f, strength: f32, reach: f32, kind: f32, tinted: f32 }   // kind: 0 Clear Light, 1 Clear Dark and Tinted Dark, 2 Tinted Light
@group(0) @binding(12) var<uniform> pane_: Pane;
@compute @workgroup_size(8, 8) fn pane(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let u = pane_; let s = around(p, t2, at(t1, p).a); var c = vec4f();
  if (s.depth <= -1) { textureStore(out, p, vec4f()); return; }
  let outward = fromMiddle(p, t1);
  for (var i = 0; i < 4; i++) {
    let o = vec2f(f32(i & 1), f32(i >> 1)) * 0.5 - 0.25;
    c += between(t0, vec2f(p) + 0.5 + o - outward * u.strength * bent(saturate(max(s.depth - dot(o, s.outward), 0) / u.reach)));
  }
  let b = c.rgb / max(c.a, 1e-4); let y = luma(b); let d = b - y; var k: vec3f;
  if (u.kind == 1) { k = 0.05 + 0.25 * y + 0.8 * d; }
  else {
    k = 0.12 + 0.88 * y + 1.2 * (1 - 0.817 * u.tinted) * d;
    if (u.kind == 2) { k = mix(k, u.tint * (0.817 + 0.183 * y) - 0.0745 * (1 - y), u.tinted); }
  }
  textureStore(out, p, vec4f(toCoded(toP3 * toLinear(k)), 1));
}

// The picture on its plate: one color, or the glass above.
struct Plate { plate: vec3f, unit: f32, tint: vec3f, screened: f32, light: vec2f, glass: f32, sharp: f32, soft: f32, dark: f32, darkReach: f32 }
@group(0) @binding(12) var<uniform> plate: Plate;
// Its rim's light, alike from both ends, and the dark one, at the sides, which takes from it.
fn rimMono(u: Plate, d: f32, outward: vec2f) -> vec2f {
  let to = dot(outward, u.light); let side = abs(outward.x * u.light.y - outward.y * u.light.x);
  return vec2f(u.sharp * lobe(d, both(to, -0.1736), 10, 0, true, 0.5, u.unit, true) + u.soft * lobe(d, abs(to), 44, 0.7071, false, 0.5, u.unit, true), u.dark * lobe(d, side, u.darkReach, 0.4226, true, 0.5, u.unit, true));
}
// The veil (\`v\`, as \`veiled\` has it) on a plate of one color, less of it where the rim is dark, then the darkness and the rim's light.
// Over glass the veil's white takes on some of the glass's color.
// (No name of a parameter may be that of a uniform: Safari takes the one for the other.)
fn veiledOn(b: vec3f, v: vec3f, rim: vec2f, onGlass: bool) -> vec3f {
  let white = select(vec3f(1.085), min(0.9 + 2 * b - 0.4 * luma(b), vec3f(1.087)), onGlass); let c = mix(b, white, max(saturate(v.x) - rim.y, 0)) - 0.3 * (v.z + v.y * (1 - v.z));
  let lit = 0.2 + 1.15 * c;   // what the rim's light turns it into, no lighter than the renderer's white
  return c + saturate(rim.x - rim.y) * (select(cut(lit), min(lit, vec3f(1.083)), onGlass) - c) - 0.3 * rim.y;
}
@compute @workgroup_size(8, 8) fn finishMono(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let u = plate; let a = at(t1, p).a; let v = at(t0, p); let g = at(t3, p); let s = around(p, t2, a); let onGlass = u.glass > 0;
  let rim = rimMono(u, s.depth / u.unit, fromMiddle(p, t1)); let b = select(u.plate, g.rgb / max(g.a, 1e-4), onGlass && g.a > 1e-4); var c: vec3f;
  // Tinted Dark: grays turned into the tint and screened onto the plate. (Over glass its light goes only so far.)
  if (u.screened > 0) { c = 1 - (1 - b) * (1 - clamp(v.rgb + rim.x - rim.y, vec3f(0), vec3f(select(4, 1.25, onGlass))) * u.tint); }
  else { c = veiledOn(b, v.rgb, select(rim, vec2f(rim.x, 0), onGlass), onGlass); }
  textureStore(out, p, vec4f(clamp(c, vec3f(0), vec3f(1.083)) * a, a));
}
// The picture alone, as an ordinary one to lie over whatever plate there is. Where it only darkens it is black, as strong as is right over
// a middle gray; the veil's white is above white.
@compute @workgroup_size(8, 8) fn finishBare(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let u = plate; let a = at(t1, p).a; let v = at(t0, p);
  if (u.screened > 0) { let c = saturate(v.rgb * u.tint); textureStore(out, p, vec4f(c, luma(c)) * a); return; }
  let r = saturate(v.x); let c = 1.087 * r - 0.3 * (v.z + v.y * (1 - v.z));
  textureStore(out, p, vec4f(vec3f(max(c, 0)), min(r + max(-c, 0) * 2, 1)) * a);
}

// ---- Onto a canvas

struct Shown { @builtin(position) at: vec4f, @location(0) uv: vec2f }
@vertex fn corner(@builtin(vertex_index) i: u32) -> Shown { let q = vec2f(f32(i & 1), f32(i >> 1)) * 2; return Shown(vec4f(q.x * 2 - 1, 1 - q.y * 2, 0, 1), q); }
struct Show { p3: f32, brightest: f32 }   // whether the picture is in Display P3 (else in sRGB); how bright it may be
@group(0) @binding(12) var<uniform> show_: Show;
@fragment fn show(v: Shown) -> @location(0) vec4f {
  let c = textureSampleLevel(t0, even, v.uv, 0); if (c.a <= 0) { return vec4f(); }
  let own = c.rgb / c.a; let k = select(toCoded(toP3 * toLinear(own)), own, show_.p3 > 0); return vec4f(clamp(k, vec3f(0), vec3f(show_.brightest)) * c.a, c.a);
}
`

/** What of it runs over a picture's pixels. */
export const kernels: readonly string[] = ['place', 'dress', 'ground', 'seed', 'jump', 'addLayer', 'join', 'addGlass', 'ways', 'look', 'addLook', 'deepen', 'ring', 'blur', 'addShadow', 'addGroup', 'finish', 'pane', 'finishMono', 'finishBare']
