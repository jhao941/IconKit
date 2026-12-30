/**
 * The steps only the look of iOS 26 takes for a flat icon, as in the Swift version's Shaders.metal. They come after `shaders`, whose steps they share.
 * Here light is added to what it falls on and shadows are taken away from it; nothing cuts how bright that gets.
 */
export const oldShaders = /* wgsl */ `
// A band of light that begins a little inside the edge of glass, stronger the more the edge faces the light but never gone, and a faint glow
// from the edge on.
struct GlassOld { light: vec2f, unit: f32, start: f32, stop: f32, glow: f32, facing: f32, fall: f32 }   // (lengths in canvas units)
@group(0) @binding(12) var<uniform> glassOld: GlassOld;
fn litOld(u: GlassOld, s: Around) -> vec2f {   // (the glow only as far as the glass covers the pixel)
  let d = s.depth / u.unit; let band = saturate(min(s.depth + 0.5, u.stop * u.unit) - max(s.depth - 0.5, u.start * u.unit));   // (how much of the pixel it takes)
  return vec2f(band * (1 - u.fall * saturate((d - u.start) / (u.stop - u.start))) * (u.glow + u.facing * saturate((dot(s.outward, u.light) + 0.3) / 1.3)), 0.03 * exp(-min(d * d / 3698, 80)));
}
@compute @workgroup_size(8, 8) fn addGlassOld(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let e = edged(p, t1, t0, glassOld.unit); let l = litOld(glassOld, e.s); textureStore(out, p, vec4f(l.x + l.y * e.cover + at(t2, p).x * (1 - e.cover), 0, 0, 0));
}

// What casts a group's shadow: all that its layers cover, as clear as it is.
@compute @workgroup_size(8, 8) fn castOld(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let a = at(t0, p); textureStore(out, p, vec4f(select(vec3f(), saturate(a.rgb / max(a.a, 0.001)) * a.a, cast_.colored > 0 && a.a > 0.001), a.a) * cast_.opacity);
}

// How much a group lets through, \`y\` of the way from its glass's top to its bottom: more the further down, but near an edge less by where that
// is and by how clear the glass is. \`depth\`: how deep inside the glass, in shares of how far that reaches; below 0: what of the group is no
// glass at all (\`y\` hardly matters there).
fn clearOld(t: f32, y: f32, depth: f32) -> f32 {
  let down = saturate(y); let top = t * (0.565 - 0.1 * t * t);
  return smoothstep(0, 1, select(mix(mix(0.785 * t, 0.38 + 0.02 * t, down), t * down, saturate(depth)), sqrt(mix(top * top, 0.0686, down)), depth < 0));
}
// The group onto the picture. \`list\`: how clear its glass is, and how far its edge reaches in; t4: how deep in the glass.
@compute @workgroup_size(8, 8) fn addGroupOld(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let u = whole; let mode = i32(u.mode); var keeps = 1.0; if (list[0] > 0) { keeps = 1 - clearOld(list[0], (f32(p.y) + 0.5 - u.fadeTop) / u.fadeHeight, at(t4, p).x / list[1]); }
  let s = at(t3, p) * u.opacity; let f = at(t1, p) * u.opacity * keeps; let b = at(t0, p).rgb - (s.a - s.rgb); var c: vec3f;
  if (mode == 0 || mode == 6 || f.a < 0.001) { c = f.rgb + select(1 - f.a, 1, mode == 6) * b; } else { c = (1 - f.a) * b + f.a * mixed(mode, b, f.rgb / f.a); }
  if (mode == 9 && f.a >= 0.001) { c = saturate(c); }
  textureStore(out, p, vec4f(c + at(t2, p).x * u.opacity, 1));
}

// What a group leaves of the thin line around an icon in Settings.
@group(0) @binding(12) var<uniform> hiding: f32;
@compute @workgroup_size(8, 8) fn coverOld(@builtin(global_invocation_id) id: vec3u) { let p = vec2i(id.xy); textureStore(out, p, at(t0, p) * (1 - at(t1, p).a * hiding)); }

// The icon's own shape: its rim, some light all around, and white over it where it faces the light and, less, where it faces away. \`rim\`: how
// far it reaches in, and how strong these three are.
struct RimOld { light: vec2f, unit: f32, glass: f32, rim: vec4f, plate: vec3f, screened: f32, tint: vec3f }   // (from \`glass\` on, but for \`rim\`: for Clear and Tinted)
@group(0) @binding(12) var<uniform> rimOld: RimOld;
fn inP3(c: vec3f) -> vec3f { return toCoded(toP3 * toLinear(c)); }
fn rimmedOld(c: vec3f, d: f32, outward: vec2f, u: RimOld) -> vec3f {
  let to = dot(outward, u.light); let near = saturate(1 - d / u.unit / u.rim.x);
  let k = c + near * (u.rim.y + (u.rim.z * saturate((to - 0.2) / 0.8) + u.rim.w * saturate((-to - 0.4) / 0.6)) * (1.043 - c));
  return toCoded(fromP3 * toLinear(max(inP3(k), vec3f(0))));   // (no color but Display P3's)
}
@compute @workgroup_size(8, 8) fn finishOld(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let a = at(t1, p).a; let l = at(t3, p);   // (that line lies over everything)
  textureStore(out, p, vec4f((rimmedOld(at(t0, p).rgb, around(p, t2, a).depth, fromMiddle(p, t1), rimOld) * (1 - l.a) + l.rgb) * a, a));
}

// The glass below its icons on the Home Screen, over a background picture. (Icon Composer's is the one of iOS 27, \`pane\`.) It bends far along
// the edge, straight in, though at the corners as if they were rounder. All in sRGB.
struct PaneOld { tint: vec3f, strength: f32, reach: f32, corner: f32, kind: f32 }   // (lengths in pixels) kind: 0 Clear Light, 1 Clear Dark, 2 Tinted Light, 3 Tinted Dark
@group(0) @binding(12) var<uniform> paneOld_: PaneOld;
@compute @workgroup_size(8, 8) fn paneOld(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let u = paneOld_; let s = around(p, t2, at(t1, p).a); if (s.depth <= -1) { textureStore(out, p, vec4f()); return; }
  let middle = vec2f(size(t1)) / 2; let here = vec2f(p) + 0.5; let off = here - middle; let v = sign(off) * max(abs(off) - middle + u.corner, vec2f(0)) + 1e-4 * off; let outward = v / max(length(v), 1e-9); var w = vec4f();
  for (var i = 0; i < 4; i++) {
    let o = vec2f(f32(i & 1), f32(i >> 1)) * 0.5 - 0.25;
    w += between(t0, clamp(here + o - outward * u.strength * bent(saturate(max(s.depth - dot(o, s.outward), 0) / u.reach)), vec2f(0.5), 2 * middle - 0.5));   // (a small icon bends it beyond its far side)
  }
  let next = between(t0, here);   // (the outermost pixels are half what lies right behind them)
  var c = mix(w.rgb / max(w.a, 1e-4), next.rgb / max(next.a, 1e-4), 0.5 * saturate((3.5 - s.depth) / 2)); let y = luma(c); let d = c - y; let t = u.tint;
  if (u.kind == 1 || u.kind == 3) {   // (dark; the tint is lit by how light that is)
    c = 0.048 + 0.243 * y + 0.778 * d;
    if (u.kind == 3) { c = t * (0.0485 + 0.9515 * luma(saturate(c))); }
  } else {
    c = 0.117 + 0.66 * y + 1.164 * d;
    if (u.kind == 2) {   // what the glass makes white, times the tint; a pale tint keeps more of its color where that is dark
      let g = clamp(c, vec3f(-0.13), vec3f(0.87)); let white = 0.265 * g + 1.09 * luma(g) - 0.084; let most = max(t.r, max(t.g, t.b)); let mid = (most + min(t.r, min(t.g, t.b))) / 2;
      c = t * white + 0.9 * max(2 * mid - 1, 0) / max(1 - mid, 1e-3) * (t - mid) * (1 - white);
    }
  }
  textureStore(out, p, vec4f(toCoded(fromP3 * toLinear(saturate(inP3(c)))), 1));   // (no color but Display P3's)
}

// Clear and Tinted: the picture is grays, from the plate's color (0) to white (1); in Tinted Dark that times the tint, or over glass from it to
// the tint. There the rim is part of the picture. All in extended sRGB, but on Icon Composer's glass (\`glass\` 1; 2: the Home Screen's) in Display P3, which
// is what lies on either is written in.
@compute @workgroup_size(8, 8) fn finishMonoOld(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let u = rimOld; let a = at(t1, p).a; let d = around(p, t2, a).depth; let outward = fromMiddle(p, t1); let g = at(t3, p); let v = at(t0, p).rgb; let tint = select(vec3f(1), u.tint, u.screened > 0); var c: vec3f;
  if (u.glass > 0) {
    let lit = rimmedOld(v * tint, d, outward, u); c = g.rgb / max(g.a, 1e-4) * (1 - lit) + lit;   // (each color lets through what it doesn't fill)
    if (u.glass == 2) { c = inP3(c); }
  } else { c = rimmedOld((u.plate + (1 - u.plate) * v) * tint, d, outward, u); }
  textureStore(out, p, vec4f(c * a, a));
}
@compute @workgroup_size(8, 8) fn finishBareOld(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let t = rimOld.tint; var v = max(at(t0, p).rgb, vec3f(0)); var most = 1.0;
  if (rimOld.screened > 0) { most = max(max(t.r, max(t.g, t.b)), 1e-3); v *= most * inP3(t / most); }   // (written in Display P3)
  textureStore(out, p, vec4f(v, min(at(t0, p).r * most, 1)) * at(t1, p).a);
}
`
