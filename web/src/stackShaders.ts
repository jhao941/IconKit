/**
 * One of a group's layers over those before it. `inner`: 1 as another glass of the group shows it, which has bent what is seen here already; 2 the
 * same, but hiding the glass behind it. `deep`: glass that bends shows others of its group, too.
 */
const lay = (name: string, inner: 0 | 1 | 2, deep = false) => /* wgsl */ `
fn ${name}(end: Whole, first: i32, i: i32, pos: vec2f, here: vec3f, eye: Eye, r: ptr<function, Laid>) -> bool {
  let l = &sheets[i]; var o = spotOn((*l).back, pos); if (!o.hit) { return false; }
  let part = (*l).part; let q = (o.uv - part.xy) / part.zw; let past = 8 / (part.zw * (*l).n); if (any(q < -past) || any(q > 1 + past)) { return false; }${inner ? `
  o.dx *= eye.wide; o.dy *= eye.wide;` : ''}
  var on = onCanvas(o); if (on <= 0) { return false; }
  let open = 1 - view_.laid; let rims = open * view_.rims; let through = open * view_.through; let screened = view_.screened > 0;
  var brim = vec4f(); if (open > 0) { brim = textureSampleGrad(rimT, smooth_, o.uv, o.dx, o.dy); }
  if (open > 0 && eye.left > 1e-3) { on *= max(min(brim.a / eye.left, 1), eye.uncut); }
  let spot = (*l).spot; let k = spot.zw / part.zw; let t = spot.xy + q * spot.zw; let dx = o.dx * k; let dy = o.dy * k; let has = i32((*l).has); let looks = i32((*l).looks); let opacity = (*l).piece.opacity;
  // How much of the group stays, by where on its own plane a layer is seen.
  var a = textureSampleGrad(fillsT, smooth_, t, dx, dy) * on; let own = min(a.a * opacity, 1); let stays = 1 - faded(33 * i32((*l).group), (o.uv.y * (*l).n - end.fadeTop) / end.fadeHeight);
  if ((has & 1) != 0) {
    let e = textureSampleGrad(glassT, smooth_, t, dx, dy) * on; var n = vec4f(); if ((has & 4) != 0) { n = textureSampleGrad(marksT, smooth_, t, dx, dy) * on; }
    if (looks != 0 && e.y > 0.002) {
      var w = vec4f(); var still = brim.xyz; let shone = rims > 0 && any(brim.xyz != vec3f(0)) && (view_.mono == 0 || screened);
      var b: Laid; b.s = (*r).s; var shown = 0.0;   // (its group behind it, as it shows that, and how much of that counts)
      if ((looks & 2) != 0) {
        let across = (*l).across; let v = clamp(o.uv * across, vec2f(0.5), vec2f(across - 0.5)) / f32(textureDimensions(softT).x); let layer = i32((*l).layer);
        w = textureSampleLevel(softT, even, v, layer, 0);${inner < 2 ? `
        if ((looks & 4) != 0 && w.a > 1e-4) {
          // That is the glass there next to it; the layers before and after that lie where they are.
          let f = textureSampleLevel(softT, even, v, layer + 1, 0) / w.a; let m = textureSampleLevel(softT, even, v, layer + 2, 0) / w.a; var z: Laid; z.keeps = 1;
          var last = i; while (last > first && (i32(sheets[last - 1].has) & 1) == 0) { last--; }
          var start = last; while (start > first && (i32(sheets[start - 1].has) & 1) != 0) { start--; }
          for (var g = first; g < start; g++) { layHiding(end, first, g, pos, here, eye, &z); }
          z.m = m + (1 - f.a) * z.m; laidOver(&z, f + (1 - f.a) * z.f, f.a, stays);
          for (var g = last; g < i; g++) { layHiding(end, first, g, pos, here, eye, &z); }
          shown = through; b.f = z.f; b.m = z.m; b.keeps = z.keeps * z.f.a;
        }` : ''}
        if (shone) { still -= textureSampleLevel(rimT, smooth_, o.uv, log2(6 * (*l).n / across)).xyz; }   // (3 / across: how far it blurs)
      } else {
        let ways = textureSampleLevel(bendsT, even, t, 0);${inner ? `
        w.a = 1; if (shone) { still -= textureSampleLevel(rimT, even, bentTo(i, o.uv, ways), 0).xyz; }` : `${deep ? `
        let more = (looks & 4) != 0 && own * stays < 0.999; if (more) { shown = 1; b.s = vec4f(); }
        var low = vec3f(1e3); var high = vec3f(-1e3);
        // (Where nothing is bent one look will do.)
        let once = more && ways.x > (*l).reach * (*l).n + 1 && !bends(first, i, pos);` : ''}
        var count = ${deep ? 'select(4, 1, once)' : '4'};
        for (var j = 0; j < count; j++) {
          ${deep ? 'var by = vec2f(f32(j & 1), f32(j >> 1)) * 0.5 - 0.25; if (count == 1) { by = vec2f(); } else if (count == 8) { by = (vec2f(f32(j), f32((j * 5) & 7)) + 0.5) / 8 - 0.5; }' : 'let by = vec2f(f32(j & 1), f32(j >> 1)) * 0.5 - 0.25;'}
          var uv = o.uv + o.dx * by.x + o.dy * by.y; uv = bentTo(i, uv, vec4f(ways.x - dot((uv - o.uv) * (*l).n, ways.yz), ways.yzw));${deep ? `
          if (more) {
            // (Its group's layers come to be bent as they come apart.)
            let inside = saturate(min(uv, 1 - uv) * (*l).n + 0.5); let far = seenAt((*l).onto, saturate(uv)) - pos; let share = 1 / f32(count);
            let z = behind(end, first, i, true, pos, pos + far * through, far * (1 - through), here, inside.x * inside.y, once, eye);
            w += vec4f(z.seen.rgb, 1) * share; b.f += z.f * share; b.m += z.m * share; b.s += z.s * share; b.keeps += z.keeps * z.f.a * share;
            // Bent twice there may be more in a pixel than four looks tell: then it takes eight.
            let c = z.f.rgb + (1 - z.f.a) * z.seen.rgb + z.m.x - z.m.y; low = min(low, c); high = max(high, c);
            if (count == 4 && j == 3 && any(high - low > vec3f(0.1))) { count = 8; j = -1; w = vec4f(); b.f = vec4f(); b.m = vec4f(); b.s = vec4f(); b.keeps = 0; still = brim.xyz; continue; }
          } else { w += vec4f(looked((*l).onto, (*l).n, view_.size, belowT, uv, here), 1) / 4; }` : `
          w += vec4f(looked((*l).onto, (*l).n, view_.size, belowT, uv, here), 1) / 4;`}
          if (shone) { still -= textureSampleLevel(rimT, even, uv, 0).xyz / f32(count); }
        }`}
      }
      if (w.a > 1e-4) {
        var by = e.y * saturate(w.a * 2000); var seen = (*r).seen.rgb;
        ${inner ? 'if ((looks & 2) != 0) { seen = mix(seen, w.rgb / w.a, by * through); }' : 'seen = mix(seen, w.rgb / w.a, by);'}
        // (A lens shows another place there, away from the light on the edge, and a blur spreads that.)
        if (shone) { seen = rimmedToo(opacity, vec4f(seen, 1), max(still, vec3f(0)) * rims * e.y, 1).rgb; }
        (*r).seen = vec4f(seen, (*r).seen.a);
        if (shown > 0) {
          by *= shown; let stay = mix((*r).f.a * (*r).keeps, b.keeps, by);
          (*r).f = mix((*r).f, b.f, by); (*r).m = mix((*r).m, b.m, by); (*r).s = mix((*r).s, b.s, by); (*r).keeps = select(stays, stay / (*r).f.a, (*r).f.a > 1e-4);
        }
      }
    }
    // It hides the light on the glass behind it, but while they are apart no more of that than its fill does.
    let m = (*r).m * (1 - e.x * (1 - through * (1 - own * stays))); (*r).m = vec4f(n.xyz + m.xyz, max(m.w, n.w));
  }
  var h = vec4f();
  if ((has & 2) != 0) { h = textureSampleGrad(shadesT, smooth_, t, dx, dy); if ((has & 8) != 0 && view_.laid > 0) { h = mix(h, textureSampleGrad(jointT, smooth_, t, dx, dy), view_.laid); } h *= on; (*r).s = h + (1 - h.a) * (*r).s; }
  // (Apart, a glass's shadow falls on itself, not on what lies over it in its group.)
  if (end.mode == 0) { a = rimmedToo(opacity, a, brim.xyz * rims * select(1 - (*r).f.a, 1, (*l).piece.mode == 0), end.veil); }   // (what is blended shows the light below it)
  a = vec4f(a.rgb * (1 - end.over * open * end.opacity * (h.a - h.rgb)), a.a);
  laidOver(r, layered((*l).piece, a, (*r).f), own, stays);
  return true;
}
`

/** The view. `laid`: what lays the layers. */
const stack = (name: string, laid: string, deep = false) => /* wgsl */ `
// The view, from \`first\` to before \`last\` of the sheets; what is further down is in \`belowT\`. A pixel's picture is its color (in Clear and
// Tinted Light the veil) and how dark dark edges have made it.
@compute @workgroup_size(8, 8) fn ${name}(@builtin(global_invocation_id) id: vec3u) {
  ${deep ? 'let p = vec2i(id.xy) + vec2i(view_.low); if (any(vec2f(p) >= view_.high)) { return; }' : 'let p = vec2i(id.xy); if (any(vec2f(p) >= view_.size) || (all(vec2f(p) >= view_.low) && all(vec2f(p) < view_.high))) { return; }'}
  let middle = vec2f(p) + 0.5; let stop = i32(view_.last); let open = 1 - view_.laid; let mono = view_.mono > 0; let screened = view_.screened > 0;
  var c = vec4f(); var r = vec4f(); var square = 0.0; let ground = spotOn(sheets[0].back, middle);
  if (ground.hit) { square = onCanvas(ground); r = textureSampleGrad(rimT, smooth_, ground.uv, ground.dx, ground.dy); r.a *= square; }
  // What is left of the picture at the end. Whatever is cut to the icon's shape before makes up for it, so that it isn't cut twice. (Laid
  // flat nothing is: a blur finds what lies beyond the icon's corners, as in the flat icon.)
  let left = mix(1, r.a, view_.laid); let uncut = pow(view_.laid, 32); let last = r.xyz * select(0, r.a / left * view_.laid, left > 1e-3);   // (the rim that lies over everything)
  if (view_.begins > 0) {
    if (!mono) { c = vec4f(view_.stage, 0); }
    let here = max(select(0, min(r.a / left, 1), left > 1e-3), square * uncut);
    if (here > 0) {
      var b = textureSampleGrad(baseT, smooth_, ground.uv, ground.dx, ground.dy).rgb;
      if (!mono) { b = rimmed(b, r.xyz, open); } else if (screened) { b = max(b + open * (r.x - r.y), vec3f(0)); }
      c = vec4f(mix(c.rgb, b, here), c.a);
    }
  } else { c = at(belowT, p); }
  var i = max(i32(view_.first), 1); let eye = Eye(left, uncut, 1);
  while (i < stop) {
    let first = i; let g = i32(sheets[i].group); var end = groups[g]; var l: Laid; l.seen = c; l.keeps = 1; var hit = false;
    for (; i < stop && i32(sheets[i].group) == g; i++) { if (${laid}(end, first, i, middle, c.rgb, eye, &l)) { hit = true; } }
    end.over *= view_.laid;
    if (hit) { c = grouped(end, l.seen, l.f, l.m, l.s, l.keeps); }
  }
  if (view_.ends == 0) { textureStore(out, p, c); return; }
  if (left <= 0) { textureStore(out, p, vec4f(view_.stage, 1)); return; }
  var done: vec3f;
  if (mono) {
    var b = view_.stage; if (r.a > 0) { var under = view_.plate; if (!screened) { under = veiledOn(under, vec3f(), r.xy * open, false); } b = mix(b, under, r.a / left); }
    if (screened) { done = 1 - (1 - b) * (1 - clamp(c.rgb + last.x - last.y, vec3f(0), vec3f(4)) * view_.tint); } else { done = veiledOn(b, c.rgb, last.xy, false); }
    done = clamp(done, vec3f(0), vec3f(1.083));
  } else { done = rimmed(c.rgb, last, 1); }
  textureStore(out, p, vec4f(mix(view_.stage, done, left), 1));
}
`

/** The layers apart, each on a plane of its own, seen from an angle: as in the last part of the Swift version's Shaders.metal. Comes after `shaders`. */
export const stackShaders = /* wgsl */ `
@group(0) @binding(8) var bytes: texture_storage_2d<rgba8unorm, write>;
@group(0) @binding(9) var pair: texture_storage_2d<rg32float, write>;

// What the layers are made of lies in atlases, all laid out alike: each layer has a place there for its part of the canvas, \`stackPad\` pixels
// wider on every side, so that the smaller versions of the atlas mix no neighbors in.
const stackPad = 16;
struct Place { start: vec2f, to: vec2f, room: vec2f, unit: f32, joined: f32 }   // the part's top left, on the canvas and in the atlas; how much is to be done; in pixels
@group(0) @binding(12) var<uniform> place_: Place;
fn within(t: texture_2d<f32>, p: vec2i) -> vec4f { return at(t, clamp(p, vec2i(0), size(t) - 1)); }
fn outside(id: vec3u, room: vec2f) -> bool { return any(vec2f(id.xy) >= room); }   // (steps run over eight pixels at a time: the rest are a neighbor's)
@compute @workgroup_size(8, 8) fn placeFills(@builtin(global_invocation_id) id: vec3u) {
  if (outside(id, place_.room)) { return; }
  let p = vec2i(id.xy) - stackPad; textureStore(out, p + vec2i(place_.to), within(t0, p + vec2i(place_.start)));
}
// (Shadows are soft: half the size will do.)
@compute @workgroup_size(8, 8) fn placeShadow(@builtin(global_invocation_id) id: vec3u) {
  if (outside(id, place_.room)) { return; }
  let p = vec2i(id.xy) - stackPad / 2; var s = vec4f();
  for (var i = 0; i < 4; i++) { s += within(t0, 2 * p + vec2i(i & 1, i >> 1) + vec2i(place_.start)) / 4; }
  textureStore(out, p + vec2i(place_.to) / 2, s);
}
// A piece of glass: how deep each pixel lies in it and which way out it is, an angle (9: none), for its light (\`lightLayer\`); how much of
// the pixel is glass that hides the light of the glass under it, and glass that shows what is below. t0: the layer's shape, t1: that of the
// glass it is part of (\`joined\`: Combined), else the same.
@compute @workgroup_size(8, 8) fn placeGlass(@builtin(global_invocation_id) id: vec3u) {
  if (outside(id, place_.room)) { return; }
  let to = vec2i(id.xy) - stackPad; let p = clamp(to + vec2i(place_.start), vec2i(0), size(t0) - 1); let q = to + vec2i(place_.to); let a = at(t0, p).a; let e = edged(p, t2, t1, place_.unit);
  var depth = e.s.depth; var cover = e.cover;
  if (place_.joined > 0) {   // (of the dark band around it all, too, only what lies along this layer)
    cover = min(cover, a); var near = a >= 0.5; let far = i32(ceil(4 * place_.unit)) + 1;
    for (var y = -far; y <= far && !near; y++) { for (var x = -far; x <= far; x++) { near = near || within(t0, p + vec2i(x, y)).a >= 0.5; } }
    if (!near) { depth = -1000; }
  }
  textureStore(pair, q, vec4f(depth, select(9, atan2(e.s.outward.y, e.s.outward.x), any(e.s.outward != vec2f(0))), 0, 0)); textureStore(bytes, q, vec4f(cover, a, 0, 0));
}
struct Shine { light: Glass, @align(16) to: vec2f, room: vec2f }
@group(0) @binding(12) var<uniform> shine_: Shine;
@compute @workgroup_size(8, 8) fn lightLayer(@builtin(global_invocation_id) id: vec3u) {
  if (outside(id, shine_.room)) { return; }
  let q = vec2i(id.xy) - stackPad + vec2i(shine_.to); let e = at(t0, q).xy; let a = at(t1, q).xy;
  let m = lit(shine_.light, Around(e.x, select(vec2f(cos(e.y), sin(e.y)), vec2f(), e.y > 8)), a.y); textureStore(bytes, q, vec4f(m.xyz * a.x, m.w));
}
// The light on the icon's own edge: how much lighter, how much darker, the thin line; and its shape.
struct Brim { plate: Plate, @align(16) line: f32 }
@group(0) @binding(12) var<uniform> brim_: Brim;
@compute @workgroup_size(8, 8) fn lightRim(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let u = brim_.plate; let line = brim_.line; let a = at(t0, p).a; let s = around(p, t1, a); let outward = fromMiddle(p, t0); let d = s.depth / u.unit; var r: vec2f;
  if (line > 0) { r = rimLight(d, outward, u.light, u.unit); } else { r = rimMono(u, d, outward); }
  textureStore(out, p, vec4f(r, select(0, saturate(line - s.depth + 0.5), line > 0), a));
}
@compute @workgroup_size(8, 8) fn copy(@builtin(global_invocation_id) id: vec3u) { let p = vec2i(id.xy); textureStore(out, p, at(t0, p)); }
// Half as large, for the smaller versions of a texture.
fn four(p: vec2i) -> vec4f { return (within(t0, 2 * p) + within(t0, 2 * p + vec2i(1, 0)) + within(t0, 2 * p + vec2i(0, 1)) + within(t0, 2 * p + 1)) / 4; }
@compute @workgroup_size(8, 8) fn halve(@builtin(global_invocation_id) id: vec3u) { let p = vec2i(id.xy); textureStore(out, p, four(p)); }
@compute @workgroup_size(8, 8) fn halveBytes(@builtin(global_invocation_id) id: vec3u) { let p = vec2i(id.xy); textureStore(bytes, p, four(p)); }

// ---- A view

struct Sheet {
  back: mat3x3f, onto: mat3x3f,                        // a pixel of the view to a place on the canvas (0…1 each way) and the other way, homogeneous
  part: vec4f, spot: vec4f,                            // the layer's part of the canvas and its place in the atlas (0…1): top left, size
  piece: Piece,
  group: f32, has: f32, looks: f32, layer: f32,        // has: 1 glass, 2 a shadow, 4 light, 8 another shadow where the planes lie together; looks: 1 bends, 2 blurs what is below, 4 the glass behind it in its group too; layer: which of the blurred ones is its
  strength: f32, reach: f32, inset: f32, n: f32,       // of its lens, in shares of the canvas; the canvas's side in pixels
  across: f32, startX: f32, startY: f32, index: f32    // blurred: how many pixels its canvas has then, and where drawing starts there; which of the sheets it is
}
// \`laid\`: 1 where all planes lie together: the icon's rim is over everything then, as is its shape's cut; 0: each plane is cut by itself and
// has its own share of the rim, the layers' times \`rims\`. \`through\`: how much of a glass shows through another of its group then.
// \`low\`, \`high\`: the part of the view with such glass, which is drawn by itself (\`stackThrough\`), as that takes much more of the GPU.
struct View { stage: vec3f, first: f32, plate: vec3f, last: f32, tint: vec3f, begins: f32, size: vec2f, ends: f32, mono: f32, screened: f32, laid: f32, rims: f32, through: f32, low: vec2f, high: vec2f }
@group(0) @binding(12) var<uniform> sheet_: Sheet;
@group(0) @binding(18) var<uniform> view_: View;
@group(0) @binding(15) var<storage, read> sheets: array<Sheet>;
@group(0) @binding(16) var<storage, read> groups: array<Whole>;
@group(0) @binding(17) var smooth_: sampler;   // (with the smaller versions; \`even\` is without)
@group(0) @binding(0) var fillsT: texture_2d<f32>;
@group(0) @binding(1) var shadesT: texture_2d<f32>;
@group(0) @binding(2) var glassT: texture_2d<f32>;
@group(0) @binding(3) var marksT: texture_2d<f32>;
@group(0) @binding(4) var bendsT: texture_2d<f32>;
@group(0) @binding(5) var baseT: texture_2d<f32>;
@group(0) @binding(6) var rimT: texture_2d<f32>;
@group(0) @binding(7) var belowT: texture_2d<f32>;
@group(0) @binding(13) var softT: texture_2d_array<f32>;
@group(0) @binding(14) var jointT: texture_2d<f32>;

// Where a pixel of the view lies on a plane, and how far the next pixels are from there; not \`hit\`: behind the camera.
struct Spot { uv: vec2f, dx: vec2f, dy: vec2f, hit: bool }
fn spotOn(back: mat3x3f, p: vec2f) -> Spot {
  let h = back * vec3f(p, 1); if (h.z <= 1e-6) { return Spot(vec2f(), vec2f(), vec2f(), false); }
  let uv = h.xy / h.z; return Spot(uv, (back[0].xy - uv * back[0].z) / h.z, (back[1].xy - uv * back[1].z) / h.z, true);
}
fn seenAt(onto: mat3x3f, uv: vec2f) -> vec2f { let h = onto * vec3f(uv, 1); return h.xy / h.z; }
// How much of a pixel lies on the canvas.
fn onCanvas(s: Spot) -> f32 { let wide = max(abs(s.dx) + abs(s.dy), vec2f(1e-6)); let e = saturate(0.5 + min(s.uv, 1 - s.uv) / wide); return e.x * e.y; }
fn bend(depth: f32, strength: f32, reach: f32) -> f32 { return select(strength * bent(saturate(depth / reach)), 0, depth <= 0); }
// The picture below (\`t\`) at a place on a layer's plane; past the canvas as it is \`here\`.
fn looked(onto: mat3x3f, n: f32, across: vec2f, t: texture_2d<f32>, uv: vec2f, here: vec3f) -> vec3f {
  let inside = saturate(min(uv, 1 - uv) * n + 0.5); return mix(here, textureSampleLevel(t, even, seenAt(onto, uv) / across, 0).rgb, inside.x * inside.y);
}

// The picture below (t0) as a layer has it behind it, for a blur: in the layer's own plane, bent where the glass bends (t1; and then only so much as counts).
@compute @workgroup_size(8, 8) fn stackGather(@builtin(global_invocation_id) id: vec3u) {
  let u = sheet_; let across = view_.size; let p = vec2f(id.xy) + vec2f(u.startX, u.startY); var s = vec4f();
  for (var i = 0; i < 16; i++) {
    let uv = (p + (vec2f(f32(i & 3), f32(i >> 2)) + 0.5) / 4) / u.across; var counts = 1.0; var by = 0.0; var w = vec4f();
    if ((i32(u.looks) & 1) != 0) {
      let q = (uv - u.part.xy) / u.part.zw; if (any(q < vec2f(0)) || any(q > vec2f(1))) { continue; }
      w = textureSampleLevel(t1, even, u.spot.xy + q * u.spot.zw, 0); counts = saturate((w.x / u.n - u.inset) * u.n + 0.5); if (counts <= 0) { continue; }
      by = bend(w.x / u.n, u.strength, u.reach);
    }
    var c = textureSampleLevel(t0, even, seenAt(u.onto, uv) / across, 0).rgb;
    if (by != 0) { c = looked(u.onto, u.n, across, t0, uv - w.yz * by, c); }
    s += vec4f(c, 1) * counts;
  }
  textureStore(out, vec2i(p), s / 16);
}
// (\`onPlate\`: beyond the canvas lies the background, t1.)
struct Soften { way: vec2f, start: vec2f, across: f32, reach: f32, onPlate: f32 }
@group(0) @binding(12) var<uniform> soften_: Soften;
@compute @workgroup_size(8, 8) fn stackBlur(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy) + vec2i(soften_.start); let end = vec2i(i32(soften_.across) - 1); let r = i32(soften_.reach); let way = vec2i(soften_.way); var s = vec4f();
  for (var i = -r; i <= r; i++) {
    let q = p + way * i; let c = clamp(q, vec2i(0), end);
    if (all(q == c)) { s += at(t0, q) * list[i + r]; }
    else if (soften_.onPlate > 0) { s += vec4f(textureSampleLevel(t1, even, (vec2f(c) + 0.5) / soften_.across, 0).rgb, 1) * list[i + r]; }
  }
  textureStore(out, p, s);
}

// A layer's own share of the light on the icon's edge, as far as it reaches there: laid on each other, the layers and the lowest plane
// show what lies over the whole picture in the flat icon. \`a\`: the layer's fill; \`brim\`: as \`lightRim\` has it, times how much of it counts.
fn rimmedToo(opacity: f32, a: vec4f, brim: vec3f, veil: f32) -> vec4f {
  if (a.a < 1e-4 || !any(brim != vec3f(0))) { return a; }
  if (view_.mono == 0) { return vec4f(rimmed(a.rgb / a.a, brim, 1) * a.a, a.a); }
  if (view_.screened > 0) { return vec4f(max(a.rgb + a.a * (brim.x - brim.y), vec3f(0)), a.a); }
  // What \`veiledOn\` does to its white, less what the plate shows of it through that: 0.363 is 0.2 + 0.15 of white, 0.663 that and 0.3.
  let white = veil * opacity * luma(a.rgb);
  return vec4f(a.rgb * max(1 - brim.y / max(white, brim.y + 1e-4) + (0.363 * brim.x - 0.663 * brim.y) / (1.085 - luma(view_.plate)), 0), a.a);
}

// What a pixel of the view is while a group is laid there: the picture below as the group's glass shows it, the group's fills, the light on its
// glass, its shadows and how much of it all stays.
struct Laid { seen: vec4f, f: vec4f, m: vec4f, s: vec4f, keeps: f32 }
struct Eye { left: f32, uncut: f32, wide: f32 }   // \`wide\`: how many pixels of the view one step is

// Where a glass shows what lies behind a place on its plane.
fn bentTo(i: i32, uv: vec2f, ways: vec4f) -> vec2f { let l = &sheets[i]; return uv - ways.yz * bend(ways.x / (*l).n, (*l).strength, (*l).reach); }
// Fills over fills. (How much of either stays goes by what is seen of it.)
fn laidOver(o: ptr<function, Laid>, f: vec4f, own: f32, stays: f32) {
  let was = (*o).f.a; (*o).f = f; (*o).keeps = select(stays, (own * stays + (1 - own) * was * (*o).keeps) / (own + (1 - own) * was), own + was > 1e-4);
}
${lay('layHiding', 2)}${lay('layBehind', 1)}
// What a glass, sheet \`i\`, has behind it, its group's from \`first\` on too: other glass is seen at \`start\`, the picture below the group \`on\`
// from there, and both where the glass in between bends them to. (Plain layers don't bend, as in the flat icon: with \`every\` they are there, at
// \`still\`, else only the glass next to it is.) \`here\`: the picture where there is none, \`inside\` how much there is; \`soft\`:
// that picture as four looks show it.
fn behind(end: Whole, first: i32, i: i32, every: bool, still: vec2f, start: vec2f, on: vec2f, here: vec3f, inside: f32, soft: bool, eye: Eye) -> Laid {
  const most = 16; var way: array<vec2f, most>; let through = (1 - view_.laid) * view_.through; var pos = start;
  for (var k = i - 1; k >= first; k--) {
    way[min(i - 1 - k, most - 1)] = pos;
    let l = &sheets[k]; if ((i32((*l).looks) & 3) != 1) { continue; }
    let o = spotOn((*l).back, pos); if (!o.hit) { continue; }
    let q = (o.uv - (*l).part.xy) / (*l).part.zw; if (any(q < vec2f(0)) || any(q > vec2f(1))) { continue; }
    let t = (*l).spot.xy + q * (*l).spot.zw; let covers = textureSampleLevel(glassT, even, t, 0).y; if (covers < 0.002) { continue; }
    pos += through * covers * (seenAt((*l).onto, saturate(bentTo(k, o.uv, textureSampleLevel(bendsT, even, t, 0)))) - pos);
  }
  var c = vec3f();
  if (!soft) { c = textureSampleLevel(belowT, even, (pos + on) / view_.size, 0).rgb; }
  else { for (var j = 0; j < 4; j++) { c += textureSampleLevel(belowT, even, (pos + on + (vec2f(f32(j & 1), f32(j >> 1)) * 0.5 - 0.25) * eye.wide) / view_.size, 0).rgb / 4; } }
  var o: Laid; o.seen = vec4f(mix(here, c, inside), 0); o.keeps = 1;
  for (var k = first; k < i; k++) {
    if ((i32(sheets[k].has) & 1) != 0) { layBehind(end, first, k, way[min(i - 1 - k, most - 1)], here, eye, &o); }
    else if (every) { layBehind(end, first, k, still, here, eye, &o); }
    else if (k + 1 < i && (i32(sheets[k + 1].has) & 1) != 0) { o.f = vec4f(); o.m = vec4f(); o.keeps = 1; }
  }
  return o;
}

// Whether any glass before sheet \`i\` bends what is seen there.
fn bends(first: i32, i: i32, pos: vec2f) -> bool {
  for (var k = first; k < i; k++) {
    let l = &sheets[k]; if ((i32((*l).looks) & 3) != 1) { continue; }
    let o = spotOn((*l).back, pos); if (!o.hit) { continue; }
    let q = (o.uv - (*l).part.xy) / (*l).part.zw; if (any(q < vec2f(0)) || any(q > vec2f(1))) { continue; }
    let depth = textureSampleLevel(bendsT, even, (*l).spot.xy + q * (*l).spot.zw, 0).x; if (depth > -2 && depth < (*l).reach * (*l).n + 1) { return true; }
  }
  return false;
}

// The same for a glass that blurs it, in its own plane: the picture below, the fills of the group's glass and the light on that.
@group(0) @binding(19) var colorsOut: texture_storage_2d<rgba16float, write>;
@group(0) @binding(20) var lightOut: texture_storage_2d<rgba16float, write>;
@compute @workgroup_size(8, 8) fn stackGatherAll(@builtin(global_invocation_id) id: vec3u) {
  let u = sheet_; let across = view_.size; let p = vec2f(id.xy) + vec2f(u.startX, u.startY); var s = vec4f(); var f = vec4f(); var m = vec4f();
  let i = i32(u.index); var first = i; while (first > 1 && sheets[first - 1].group == u.group) { first--; }
  let middle = (p + 0.5) / u.across; let pos = seenAt(u.onto, middle); let step = 0.5 / u.across;
  let eye = Eye(1, pow(view_.laid, 32), max(length(seenAt(u.onto, middle + vec2f(step, 0)) - pos), length(seenAt(u.onto, middle + vec2f(0, step)) - pos)));
  for (var j = 0; j < 4; j++) {
    var uv = (p + (vec2f(f32(j & 1), f32(j >> 1)) + 0.5) / 2) / u.across; var counts = 1.0; var by = 0.0; var w = vec4f();
    if ((i32(u.looks) & 1) != 0) {
      let q = (uv - u.part.xy) / u.part.zw; if (any(q < vec2f(0)) || any(q > vec2f(1))) { continue; }
      w = textureSampleLevel(bendsT, even, u.spot.xy + q * u.spot.zw, 0); counts = saturate((w.x / u.n - u.inset) * u.n + 0.5); if (counts <= 0) { continue; }
      by = bend(w.x / u.n, u.strength, u.reach);
    }
    let here = textureSampleLevel(belowT, even, seenAt(u.onto, uv) / across, 0).rgb; uv -= w.yz * by; let inside = saturate(min(uv, 1 - uv) * u.n + 0.5);
    let b = behind(groups[i32(u.group)], first, i, false, vec2f(), seenAt(u.onto, saturate(uv)), vec2f(), here, select(inside.x * inside.y, 1, by == 0), true, eye);
    s += vec4f(b.seen.rgb, 1) * counts; f += b.f * counts; m += b.m * counts;
  }
  textureStore(out, vec2i(p), s / 4); textureStore(colorsOut, vec2i(p), f / 4); textureStore(lightOut, vec2i(p), m / 4);
}
${lay('lay', 0)}${lay('layDeep', 0, true)}
${stack('stack', 'lay')}
${stack('stackThrough', 'layDeep', true)}`

/** What both looks take. */
export const sharedKernels: readonly string[] = ['placeFills', 'placeShadow', 'copy', 'halve', 'halveBytes', 'stackGather', 'stackBlur']
export const stackKernels: readonly string[] = ['placeGlass', 'lightLayer', 'lightRim', 'stack']
/** Only where glass lies over glass in a group. */
export const deepKernels: readonly string[] = ['stackGatherAll', 'stackThrough']
/** The same in the look of iOS 26 (oldStackShaders.ts). */
export const oldStackKernels: readonly string[] = ['placeBaseOld', 'moreOld', 'placeGlassOld', 'lightLayerOld', 'lightRimOld', 'stackOld'], oldDeepKernels: readonly string[] = ['stackGatherAllOld']
