/** One of a group's layers over those before it, as `lay` in stackShaders.ts. `inner`: 1 as another glass of the group shows it, 2 the same, but behind that. */
const lay = (name: string, inner: 0 | 1 | 2) => /* wgsl */ `
fn ${name}(end: Whole, first: i32, i: i32, pos: vec2f, eye: Eye, r: ptr<function, LaidOld>) -> bool {
  let l = &sheets[i]; var o = spotOn((*l).back, pos); if (!o.hit) { return false; }
  let part = (*l).part; let q = (o.uv - part.xy) / part.zw; let past = 8 / (part.zw * (*l).n); if (any(q < -past) || any(q > 1 + past)) { return false; }${inner ? `
  o.dx *= eye.wide; o.dy *= eye.wide;` : ''}
  var on = onCanvas(o); if (on <= 0) { return false; }
  let open = 1 - view_.laid; let rims = open * view_.rims; let through = open * view_.through; let mono = view_.mono > 0;
  var brim = vec4f(); if (open > 0) { brim = textureSampleGrad(rimT, smooth_, o.uv, o.dx, o.dy); }
  if (open > 0 && eye.left > 1e-3) { on *= max(min(brim.a / eye.left, 1), eye.uncut); }
  let spot = (*l).spot; let k = spot.zw / part.zw; let t = spot.xy + q * spot.zw; let dx = o.dx * k; let dy = o.dy * k; let has = i32((*l).has);
  var a = textureSampleGrad(fillsT, smooth_, t, dx, dy) * on; let own = min(a.a * (*l).piece.opacity, 1); var deep = -1.0; (*r).y = (o.uv.y * (*l).n - end.fadeTop) / end.fadeHeight;
  var g = vec4f(); if ((has & 1) != 0) { g = textureSampleGrad(glassT, smooth_, t, dx, dy); if (g.y >= 0.5) { deep = g.z; } if (g.w >= 0.5) { (*r).deep = deep; } }
  let stays = staysOld(33 * i32((*l).group), (*r).y, deep);
  if ((has & 1) != 0) {
    let hides = g.x * on; let shows = g.y * on; var n = 0.0; if ((has & 4) != 0) { n = textureSampleGrad(marksT, smooth_, t, dx, dy).x * on; }
    if ((i32((*l).looks) & 2) != 0 && shows > 0.002) {
      let across = (*l).across; let v = clamp(o.uv * across, vec2f(0.5), vec2f(across - 0.5)) / f32(textureDimensions(softT).x); let layer = i32((*l).layer); let w = textureSampleLevel(softT, even, v, layer, 0);
      if (w.a > 1e-4) {
        (*r).seen = mix((*r).seen, w.rgb / w.a, ${inner ? 'shows * through' : 'shows'});
        // (A blur spreads the light on the edge of what is behind it.)
        if (rims > 0 && any(brim.xy != vec2f(0))) { (*r).seen = rimmedOn(mono, (*r).seen, max(brim.xy - textureSampleLevel(rimT, smooth_, o.uv, log2(6 * (*l).n / across)).xy, vec2f(0)) * rims * shows, 1); }${inner < 2 ? `
        if ((i32((*l).looks) & 4) != 0) {   // the glass of its group behind it, as it shows that
          let f = textureSampleLevel(softT, even, v, layer + 1, 0) / w.a; let m = textureSampleLevel(softT, even, v, layer + 2, 0).x / w.a; var z = emptyOld(vec3f());
          var last = i; while (last > first && (i32(sheets[last - 1].has) & 1) == 0) { last--; }
          var start = last; while (start > first && (i32(sheets[start - 1].has) & 1) != 0) { start--; }
          for (var g = first; g < start; g++) { layHidingOld(end, first, g, pos, eye, &z); }
          z.m = m + (1 - f.a) * z.m; overOld(&z, f + (1 - f.a) * z.f, f.a, stays);
          for (var g = last; g < i; g++) { layHidingOld(end, first, g, pos, eye, &z); }
          let by = shows * through; let stay = mix((*r).f.a * (*r).keeps, z.f.a * z.keeps, by);
          (*r).f = mix((*r).f, z.f, by); (*r).m = mix((*r).m, z.m, by); (*r).keeps = select(stays, stay / (*r).f.a, (*r).f.a > 1e-4);
        }` : ''}
      }
    }
    // It hides the light on the glass behind it, but while they are apart no more of that than its fill does.
    (*r).m = n + (*r).m * (1 - hides * (1 - through * (1 - own * stays)));
  }
  // (Where the planes lie together a layer has the part of the group's shadow that those below it don't cast, else a whole one.)
  if ((has & 2) != 0) { var h = textureSampleGrad(shadesT, smooth_, t, dx, dy); if ((has & 8) != 0 && view_.laid > 0) { h = mix(h, textureSampleGrad(jointT, smooth_, t, dx, dy), view_.laid); } h *= on; (*r).s = h + (1 - open * h.a) * (*r).s; }
  var rim = vec2f(); if (end.mode == 0) { rim = brim.xy * rims * select(1 - (*r).f.a, 1, (*l).piece.mode == 0); }   // (what is blended shows the light below it)
  if (!mono) { overOld(r, layered((*l).piece, vec4f(rimmedOn(false, a.rgb, rim, a.a), a.a), (*r).f), own, stays); return true; }
  let f = layered((*l).piece, vec4f(a.rgb * (1 - rim.y), a.a), vec4f((*r).f.xxx, (*r).f.a)); overOld(r, vec4f(f.x, own * rim + (1 - own) * (*r).f.yz, f.a), own, stays); return true;
}
`

/**
 * The layers apart in the look of iOS 26, as in the last part of the Swift version's Shaders.metal; after `shaders`, `stackShaders` and `oldShaders`. Its glass
 * bends nothing, its light is one number, and a group's shadow lies under all of it.
 *
 * A pixel's picture is its color. In Clear and Tinted it is instead how far it is from what the plate has (0) to white (1), the light of the layers' own
 * rims (white, whatever the tint) and how much of the plate these hide.
 */
export const oldStackShaders = /* wgsl */ `
@compute @workgroup_size(8, 8) fn placeBaseOld(@builtin(global_invocation_id) id: vec3u) { let p = vec2i(id.xy); textureStore(out, p, vec4f(at(t0, p).r, 0, 0, 1)); }   // (in Clear and Tinted)
// What a layer adds to the shadow of the layers before it.
@compute @workgroup_size(8, 8) fn moreOld(@builtin(global_invocation_id) id: vec3u) { let p = vec2i(id.xy); textureStore(out, p, at(t0, p) - at(t1, p)); }
// A piece of glass: as \`placeGlass\` has it, how deep a pixel lies in it, in shares of how far its edge lets less through (\`reach\`), and whether that
// counts (\`deepen\`). t0: its shape.
struct DepthOld { start: vec2f, to: vec2f, room: vec2f, unit: f32, reach: f32 }
@group(0) @binding(12) var<uniform> depthOld: DepthOld;
@compute @workgroup_size(8, 8) fn placeGlassOld(@builtin(global_invocation_id) id: vec3u) {
  let u = depthOld; if (outside(id, u.room)) { return; }
  let to = vec2i(id.xy) - stackPad; let p = clamp(to + vec2i(u.start), vec2i(0), size(t0) - 1); let q = to + vec2i(u.to); let a = at(t0, p).a; let deep = around(p, t1, a).depth; let e = edged(p, t1, t0, u.unit);
  textureStore(pair, q, vec4f(clamp(e.s.depth, -4096, 4096), select(9, atan2(e.s.outward.y, e.s.outward.x), any(e.s.outward != vec2f(0))), 0, 0));
  textureStore(bytes, q, vec4f(e.cover, a, saturate(deep / (u.reach * u.unit)), select(0.0, 1.0, deep > -0.5)));
}
struct ShineOld { light: GlassOld, @align(16) to: vec2f, room: vec2f }
@group(0) @binding(12) var<uniform> shineOld: ShineOld;
@compute @workgroup_size(8, 8) fn lightLayerOld(@builtin(global_invocation_id) id: vec3u) {
  if (outside(id, shineOld.room)) { return; }
  let q = vec2i(id.xy) - stackPad + vec2i(shineOld.to); let e = at(t0, q).xy;
  let l = litOld(shineOld.light, Around(e.x, select(vec2f(cos(e.y), sin(e.y)), vec2f(), e.y > 8))); textureStore(out, q, vec4f(l.x + l.y * at(t1, q).x, 0, 0, 0));
}
// The rim (\`rimmedOld\`): the light it adds and how much it takes of what it falls on; and the icon's shape.
@compute @workgroup_size(8, 8) fn lightRimOld(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); let u = rimOld; let a = at(t0, p).a; let to = dot(fromMiddle(p, t0), u.light); let near = saturate(1 - around(p, t1, a).depth / u.unit / u.rim.x);
  let hides = near * (u.rim.z * saturate((to - 0.2) / 0.8) + u.rim.w * saturate((-to - 0.4) / 0.6)); textureStore(out, p, vec4f(near * u.rim.y + 1.043 * hides, hides, 0, a));
}

// That rim on something that covers \`a\` of the pixel.
fn rimmedOn(mono: bool, c: vec3f, rim: vec2f, a: f32) -> vec3f { return c * (1 - rim.y) + a * select(vec3f(rim.x), vec3f(0, rim), mono); }

// A pixel of the view while a group is laid there. \`keeps\`: how much of the group stays by what is seen of it; \`y\`, \`deep\`: where in the group's
// glass that is, for how much stays in the flat icon, where all of it goes by its topmost glass.
struct LaidOld { seen: vec3f, keeps: f32, f: vec4f, s: vec4f, m: f32, y: f32, deep: f32 }
fn emptyOld(seen: vec3f) -> LaidOld { return LaidOld(seen, 1, vec4f(), vec4f(), 0, 0, -1); }
fn overOld(r: ptr<function, LaidOld>, f: vec4f, own: f32, stays: f32) {
  let was = (*r).f.a; (*r).f = f; (*r).keeps = select(stays, (own * stays + (1 - own) * was * (*r).keeps) / (own + (1 - own) * was), own + was > 1e-4);
}
fn staysOld(clear: i32, y: f32, deep: f32) -> f32 { if (list[clear] > 0) { return 1 - clearOld(list[clear], y, deep); } return 1; }   // (\`clear\`: where a group's numbers begin, as \`addGroupOld\` has them)
${lay('layHidingOld', 2)}${lay('layBehindOld', 1)}${lay('layOld', 0)}
// \`addGroupOld\` for this.
fn groupedOld(u: Whole, clear: i32, l: LaidOld) -> vec3f {
  let mono = view_.mono > 0; let mode = i32(u.mode); let f = l.f * u.opacity * mix(l.keeps, staysOld(clear, l.y, l.deep), view_.laid); let s = l.s * u.opacity;
  let only = select(vec3f(1), vec3f(1, 0, 0), mono); let b = l.seen - (s.a - s.rgb) * only; var c: vec3f;
  if (mode == 0 || mode == 6 || f.a < 0.001) { c = f.rgb + select(1 - f.a, 1, mode == 6) * b; }
  else { c = (1 - f.a) * b + f.a * mixed(mode, b, f.rgb / f.a); if (mono) { c = vec3f(c.x, (1 - f.a) * b.yz + f.yz); } }
  if (mode == 9 && f.a >= 0.001) { c = saturate(c); }
  return c + l.m * u.opacity * only;
}

// \`stackGatherAll\` for this look.
@compute @workgroup_size(8, 8) fn stackGatherAllOld(@builtin(global_invocation_id) id: vec3u) {
  let u = sheet_; let p = vec2f(id.xy) + vec2f(u.startX, u.startY); var s = vec3f(); var f = vec4f(); var m = 0.0;
  let i = i32(u.index); var first = i; while (first > 1 && sheets[first - 1].group == u.group) { first--; }
  let middle = (p + 0.5) / u.across; let mid = seenAt(u.onto, middle); let step = 0.5 / u.across;
  let eye = Eye(1, pow(view_.laid, 32), max(length(seenAt(u.onto, middle + vec2f(step, 0)) - mid), length(seenAt(u.onto, middle + vec2f(0, step)) - mid)));
  for (var j = 0; j < 4; j++) {
    let pos = seenAt(u.onto, (p + (vec2f(f32(j & 1), f32(j >> 1)) + 0.5) / 2) / u.across); var r = emptyOld(vec3f());
    for (var k = 0; k < 4; k++) { r.seen += textureSampleLevel(belowT, even, (pos + (vec2f(f32(k & 1), f32(k >> 1)) * 0.5 - 0.25) * eye.wide) / view_.size, 0).rgb / 4; }
    for (var k = first; k < i; k++) {   // (only the glass next to it: the layers before and after that lie where they are)
      if ((i32(sheets[k].has) & 1) != 0) { layBehindOld(groups[i32(u.group)], first, k, pos, eye, &r); }
      else if (k + 1 < i && (i32(sheets[k + 1].has) & 1) != 0) { r.f = vec4f(); r.m = 0; r.keeps = 1; }
    }
    s += r.seen; f += r.f; m += r.m;
  }
  textureStore(out, vec2i(p), vec4f(s / 4, 1)); textureStore(colorsOut, vec2i(p), f / 4); textureStore(lightOut, vec2i(p), vec4f(m / 4, 0, 0, 0));
}

// \`stack\` for this look.
@compute @workgroup_size(8, 8) fn stackOld(@builtin(global_invocation_id) id: vec3u) {
  let p = vec2i(id.xy); if (any(vec2f(p) >= view_.size)) { return; }
  let middle = vec2f(p) + 0.5; let stop = i32(view_.last); let open = 1 - view_.laid; let mono = view_.mono > 0; var c: vec3f; var r = vec4f(); var square = 0.0; let ground = spotOn(sheets[0].back, middle);
  if (ground.hit) { square = onCanvas(ground); r = textureSampleGrad(rimT, smooth_, ground.uv, ground.dx, ground.dy); r.a *= square; }
  let left = mix(1, r.a, view_.laid); let uncut = pow(view_.laid, 32); let last = r.xy * select(0, r.a / left * view_.laid, left > 1e-3);   // (as in \`stack\`)
  if (view_.begins > 0) {
    c = select(view_.stage, vec3f(), mono); let here = max(select(0, min(r.a / left, 1), left > 1e-3), square * uncut);
    if (here > 0) { c = mix(c, rimmedOn(mono, textureSampleGrad(baseT, smooth_, ground.uv, ground.dx, ground.dy).rgb, r.xy * open, 1), here); }
  } else { c = at(belowT, p).rgb; }
  var i = max(i32(view_.first), 1); let eye = Eye(left, uncut, 1);
  while (i < stop) {
    let first = i; let g = i32(sheets[i].group); let end = groups[g]; var l = emptyOld(c); var hit = false;
    for (; i < stop && i32(sheets[i].group) == g; i++) { if (layOld(end, first, i, middle, eye, &l)) { hit = true; } }
    if (hit) { c = groupedOld(end, 33 * g, l); }
  }
  if (view_.ends == 0) { textureStore(out, p, vec4f(c, 1)); return; }
  if (left <= 0) { textureStore(out, p, vec4f(view_.stage, 1)); return; }
  if (mono) {
    // On the plate it goes from that to the tint, and further. Beside it the stage takes the plate's place, and shadows darken that.
    let tint = view_.tint; let stage = view_.stage; let b = view_.plate * tint; let on = b + (tint - b) * c.x; let off = stage * (1 + min(c.x, 0)) + (tint - stage) * saturate(c.x) + tint * max(c.x - 1, 0);
    c = mix(off - c.z * stage, on - c.z * b, r.a / left) + c.y;
  }
  textureStore(out, p, vec4f(mix(view_.stage, toCoded(fromP3 * toLinear(max(inP3(rimmedOn(false, c, last, 1)), vec3f(0)))), left), 1));   // (as in \`rimmedOld\`)
}
`
