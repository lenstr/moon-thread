struct TailRing {
    center: vec4f,
    across: vec4f,
    depth: vec4f,
}

struct Daylight {
    source: vec4f,
    surface: vec4f,
    horizon: vec4f,
    beam: vec4f,
    reef: vec4f,
}

struct Frame {
    world_clip: mat4x4f,
    eye_time: vec4f,
    right: vec4f,
    up: vec4f,
    forward: vec4f,
    hero: vec4f,
    star: vec4f,
    goal: vec4f,
    pulse: vec4f,
    state: vec4f,
    linked: vec4f,
    model: array<mat4x4f, 30>,
    light_clip: mat4x4f,
    school_position: array<vec4f, 384>,
    school_motion: array<vec4f, 384>,
    marks: array<vec4f, 50>,
    travel: vec4f,
    compass: vec4f,
    atlas: vec4f,
    discoveries: vec4f,
    motion: vec4f,
    secrets: vec4f,
    echo: vec4f,
    gifts: vec4f,
    harp: vec4f,
    accents: vec4f,
    map_icons: vec4f,
    duet: vec4f,
    lens: vec4f,
    tail: array<TailRing, 13>,
    singer_style: vec4f,
    sky: Daylight,
    lamps: array<vec4f, 3>,
    bedtime: vec4f,
    wings: vec4f,
    swimmer: vec4f,
}
@group(0) @binding(0) var<uniform> f: Frame;
@group(0) @binding(1) var linear_filter: sampler;
@group(0) @binding(2) var knit: texture_2d<f32>;
@group(0) @binding(3) var basalt: texture_2d<f32>;
@group(0) @binding(4) var sand: texture_2d<f32>;
@group(0) @binding(5) var hdr: texture_2d<f32>;
// Binding 6 is the depth texture selected by the render preset.
@group(0) @binding(7) var bloom: texture_2d<f32>;
@group(0) @binding(8) var shadow_map: texture_depth_2d;
@group(0) @binding(9) var compare: sampler_comparison;
@group(0) @binding(10) var<storage, read> swarm: array<vec4f>;
struct Garden {
    poses: array<vec4f, 49152>,
    wildlife: array<mat4x4f, 45>,
    visible: array<u32>,
}
@group(0) @binding(11) var<storage, read> garden: Garden;

const WHALE = 22.;
const LEVIATHAN = 23.;
const TURTLE = 24.;
const HATCHLING = 25.;
const MANTA = 26.;
const CORA = 27.;
const LILA = 28.;
const LENS = 29.;
const FIRST_WILD = 30.;
const FISH = 75.;

struct Vertex {
    @location(0) p: vec3f,
    @location(1) n: vec3f,
    @location(2) uv: vec2f,
    @location(3) tint: vec4f,
    @location(4) data: vec4f,
}
struct Surface {
    @builtin(position) clip: vec4f,
    @location(0) p: vec3f,
    @location(1) n: vec3f,
    @location(2) uv: vec2f,
    @location(3) tint: vec4f,
    @location(4) @interpolate(flat) data: vec4f,
}

fn weave(color: u32) -> vec3f {
    switch color {
        case 1u: { return vec3f(.09, 1.54, .77); }
        case 2u: { return vec3f(1.58, .77, .078); }
        case 3u: { return vec3f(.62, .39, 1.82); }
        case 4u: { return vec3f(.13, .92, 1.91); }
        default: { return vec3f(1.08, .35, .50); }
    }
}

fn blink(time: f32) -> f32 {
    let wake = 1. - smoothstep(.44, .75, time);
    let blink_time = abs(fract(time / 3.8) - .72) * 3.8;
    return max(wake, 1. - smoothstep(.015, .115, blink_time));
}

fn singer(id: f32) -> bool {
    return id == CORA || id == LILA;
}

fn rotate_plane(angle: f32) -> mat2x2f {
    let c = cos(angle);
    let s = sin(angle);
    return mat2x2f(vec2f(c, s), vec2f(-s, c));
}

fn lumi_tail(v: Vertex) -> bool {
    return v.data.w == 1. && v.data.y == -2.;
}

// Match the 10 cm rings from pose_tail. Scales, piping and pearls all
// follow the same cross-section, including in the shadow pass.
fn tail_skin(v: Vertex) -> Vertex {
    let along = clamp(-v.p.y * 10., 0., 12.);
    let i = min(u32(along), 11u);
    let t = along - f32(i);
    let a = f.tail[i];
    let b = f.tail[i + 1u];
    let center = mix(a.center.xyz, b.center.xyz, t);
    let across = mix(a.across.xyz, b.across.xyz, t);
    let depth = mix(a.depth.xyz, b.depth.xyz, t);
    let p = center + v.p.x * across + v.p.z * depth;
    let n = mat3x3f(across, cross(depth, across), depth) * v.n;
    let model = f.model[1];
    return Vertex((model * vec4f(p, 1)).xyz, (model * vec4f(n, 0)).xyz, v.uv, v.tint, v.data);
}

// Rotate just the dyed strands, tunics and scales around the neutral axis.
// Preserve the original value gradients, skin, jewellery and facial details.
fn singer_color(v: Vertex) -> vec4f {
    let dye = f.singer_style.xy;
    if (dye.x == 1. || (v.data.z >= 0. && v.data.x != 7.)) {
        return v.tint;
    }
    let axis = vec3f(.57735027);
    let c = v.tint.rgb;
    let sine = select(dye.y, -dye.y, v.data.w == LILA);
    let turned = c * dye.x + cross(axis, c) * sine + axis * dot(axis, c) * (1. - dye.x);
    return vec4f(clamp(turned, vec3f(.015), vec3f(1.)), v.tint.a);
}

// Keep eyes and sleeves together, including the highlights and bracelets.
// The same skinning feeds the colour and shadow passes.
fn mermaid_skin(v: Vertex) -> Vertex {
    var p = v.p;
    var n = v.n;
    let t = f.eye_time.w;
    let index = u32(v.data.w);
    let model = f.model[index];
    let local_time = t * f.singer_style.z + f.singer_style.w;
    let clock = local_time + select(1.3, 3.42, v.data.w == LILA);
    let accent = select(f.duet.x, f.duet.y, v.data.w == LILA);
    let weight = v.data.y;
    if (weight == -1.) {
        let lid = .573 + 2.1 * (abs(p.x) - .122) * (abs(p.x) - .122);
        p.y = mix(p.y, lid + .045 * (p.y - lid), blink(clock));
    } else if (weight == -4.) {
        p.y -= .018 * accent * (1. - smoothstep(.0, .055, abs(p.x)));
    } else if (weight == -2. || weight == -3.) {
        let side = sign(p.x);
        let pivot = vec2f(.138 * side, .275);
        let near = 1. - smoothstep(5., 10., distance(model[3].xyz, f.hero.xyz));
        let hello = near * smoothstep(.02, .78, cos(clock * 1.56));
        let wave = .14 + hello * (.44 + .32 * sin(clock * 10.)) + .36 * accent;
        let reach = .11 * sin(clock * 1.97) + f.duet.w * .43 + accent * .24;
        let turn = rotate_plane(side * select(reach, wave, weight == -2.));
        p = vec3f(pivot + turn * (p.xy - pivot), p.z);
        n = vec3f(turn * n.xy, n.z);
    } else if (weight >= 2.) {
        let flow = weight - 2.;
        let phase = clock * 1.76 - 3.74 * flow + p.x;
        p += flow * flow * vec3f(.125 * sin(phase), .071 * cos(phase), .12 * cos(1.21 * phase));
    } else if (weight > 0.) {
        let wave = clock * 2.93 - 3.18 * weight;
        let kick = rotate_plane(weight * (.16 + .14 * accent) * sin(wave));
        let swish = rotate_plane(weight * .127 * cos(wave));
        p = vec3f(p.x, kick * p.yz);
        p = vec3f(swish * p.xy, p.z);
        n = vec3f(n.x, kick * n.yz);
        n = vec3f(swish * n.xy, n.z);
    }
    return Vertex((model * vec4f(p, 1)).xyz, (model * vec4f(n, 0)).xyz, v.uv, v.tint, v.data);
}

fn fish_axes(i: u32) -> mat3x3f {
    let v = f.school_motion[i].xyz;
    let back = normalize(-v + vec3f(.00011, .0, .00007));
    let right = normalize(vec3f(back.z, 0., -back.x));
    return mat3x3f(right, cross(back, right), back);
}

fn wild_animal(id: f32) -> bool {
    return id >= FIRST_WILD && id < FISH;
}

// Skin and cast the same pose. The sign of a tail weight distinguishes the
// lateral beat of a fish from the vertical beat of a marine mammal.
fn wildlife_skin(v: Vertex) -> Vertex {
    let pose = garden.wildlife[u32(v.data.w - FIRST_WILD)];
    let phase = f.eye_time.w * (2.91 + .58 * sin(v.data.w)) + v.data.w * 2.4;
    let w = v.data.y;
    var p = v.p;
    var n = v.n;
    if (w > 5.5) {
        // A blink follows the head, including the otter lying on its back.
        let shift = vec3f(v.uv, w - 6.);
        p -= shift * blink(f.eye_time.w + .613 * v.data.w);
    } else if (w >= 5.) {
        // The comb rows light up in succession along each meridian.
        let ripple = .65 + .35 * cos(phase * 2.8 - p.y * 10.);
        let point = (pose * vec4f(p, 1)).xyz;
        return Vertex(point, (pose * vec4f(n, 0)).xyz, v.uv, vec4f(v.tint.rgb * ripple, 1.), v.data);
    } else if (w >= 4.) {
        let reach = w - 4.;
        let beat = phase * 1.71 + p.z * 6.7 + 1.2 * sign(p.x);
        p.y += .045 * reach * cos(beat);
        p.z += .074 * reach * sin(beat);
    } else if (w >= 3.) {
        let wing = rotate_plane(sign(p.x) * (w - 3.) * .47 * sin(phase + p.z));
        p = vec3f(wing * p.xy, p.z);
        n = vec3f(wing * n.xy, n.z);
    } else if (w >= 2.) {
        let flow = w - 2.;
        let beat = phase + 4.5 * p.x + 3.2 * p.z - 2. * flow;
        p += flow * vec3f(.096 * sin(beat), .074 * cos(beat), .08 * sin(1.43 * beat));
    } else if (w != 0.) {
        let sweep = rotate_plane(.28 * abs(w) * sin(phase - 2.6 * p.z));
        if (w < 0.) {
            p = vec3f(p.x, sweep * p.yz);
            n = vec3f(n.x, sweep * n.yz);
        } else {
            let side = sweep * p.xz;
            let normal = sweep * n.xz;
            p = vec3f(side.x, p.y, side.y);
            n = vec3f(normal.x, n.y, normal.y);
        }
    }
    return Vertex((pose * vec4f(p, 1)).xyz, (pose * vec4f(n, 0)).xyz, v.uv, v.tint, v.data);
}

fn instance_id(v: Vertex, index: u32) -> u32 {
    if (MOBILE && v.data.w > FISH) {
        return garden.visible[index];
    }
    return index;
}

fn plant_rotation(instance: u32) -> mat3x3f {
    let a = f32(instance) * 2.399963;
    return mat3x3f(vec3f(cos(a),0.,sin(a)), vec3f(0.,1.,0.), vec3f(-sin(a),0.,cos(a)));
}

// A reef batch only contains model zero. A dedicated entry point keeps
// skinning and sprite calculations out of the largest mobile vertex pass.
fn reef_position(v: Vertex) -> vec3f {
    var p = v.p;
    if (v.data.x == 4. && v.data.z < 0. && f.bedtime.w > 0.) {
        // The quilt rises over her waist as she settles. Its stitched hem
        // stays pinned at the sides and her tail is free to move.
        let local = p - f.bedtime.xyz;
        let fold = (1. - smoothstep(.18, .81, abs(local.z))) *
                   (1. - smoothstep(.025, .86, abs(local.x + .16)));
        let tuck = smoothstep(.73, 1., f.bedtime.w);
        p.y += fold * tuck * (.53 + .018 * sin(f.eye_time.w * 2.4));
    }
    let weight = v.data.y;
    let t = f.eye_time.w;
    if (weight > 0) {
        p.x += weight * 0.125 * sin(p.z * 1.15 + p.y * 0.69 + t * 1.4);
        p.z += weight * 0.072 * sin(p.x + t * 1.72);
    }
    if (v.data.x == 10) {
        let delta = p - f.hero.xyz;
        let flow = exp(-1.3 * dot(delta, delta));
        p += flow * vec3f(delta.x, -.18, delta.z) * (.11 + f.state.w * .034);
    }
    return p;
}

@vertex
fn vs_reef(v: Vertex) -> Surface {
    let p = reef_position(v);
    return Surface(f.world_clip * vec4f(p, 1), p, normalize(v.n), v.uv, v.tint, v.data);
}

@vertex
fn vs_reef_shadow(v: Vertex) -> @builtin(position) vec4f {
    return f.light_clip * vec4f(reef_position(v), 1);
}

// Rigid groups from characters.py. Rotate normals around the same axes
// as the surface. Both eyes blink inside the head frame.
fn lumi_pose(point: vec3f, group: f32, origin: f32) -> vec3f {
    let pose = f.swimmer * (1. - f.bedtime.w);
    var p = point;
    if (group == -3. || group == -1.) {
        let neck = vec3f(0., -.132, .0) * origin;
        p -= neck;
        p = vec3f(p.x, rotate_plane(pose.y) * p.yz);
        let gaze = rotate_plane(-pose.x) * p.xz;
        p = neck + vec3f(gaze.x, p.y, gaze.y);
    } else if (group == -4.) {
        let shoulder = vec2f(-.13, .001) * origin;
        let arm = shoulder + rotate_plane(-pose.z) * (p.xz - shoulder);
        p = vec3f(arm.x, p.y, arm.y);
    } else if (group == -5.) {
        let shoulder = vec2f(.13, -.222) * origin;
        p = vec3f(shoulder + rotate_plane(pose.w) * (p.xy - shoulder), p.z);
    }
    return p;
}

fn deform(v: Vertex, instance: u32) -> vec3f {
    var p = v.p;
    let t = f.eye_time.w;
    let weight = v.data.y;
    let id = v.data.w;
    if (id == 0) {
        return reef_position(v);
    }
    if (id > FISH) {
        let pose = garden.poses[instance];
        let fade = 1. - smoothstep(42., 67., distance(f.eye_time.xyz, pose.xyz));
        let phase = .21 * pose.x + .39 * pose.z + 1.56 * t;
        let delta = pose.xyz - f.hero.xyz;
        let spread = exp(-.46 * dot(delta, delta));
        p = plant_rotation(instance) * p;
        p += weight * vec3f(.16 * sin(phase), 0., .14 * cos(phase * 1.41));
        p += spread * vec3f(delta.x, -.33, delta.z) * (.26 + .67 * weight);
        return pose.xyz + p * (pose.w * fade);
    }
    if (id == 1 && weight == -1.) {
        let q = (abs(p.x) - .138) / .06;
        let closed = max(blink(t), smoothstep(.47, .90, f.bedtime.w));
        p.y = mix(p.y, .061 + (p.y - .061) * .06 + .009 * q * q, closed);
    }
    if (id == FISH) {
        let pose = f.school_position[instance];
        let phase = f.school_motion[instance].w;
        p.x += weight * .18 * sin(p.z * 5.2 - phase);
        let range = abs(pose.xyz - f.hero.xyz);
        let edge = max(max(range.x, range.z), range.y * 1.5);
        let fade = select(1., 1. - smoothstep(13., 19.5, edge), instance >= 192u);
        return pose.xyz + fish_axes(instance) * (p * pose.w * fade);
    }
    if (id == MANTA) {
        let span = pow(clamp(abs(p.x) / 3.65, 0., 1.), 1.63);
        let phase = t * (1.85 + .59 * f.gifts.y) - span * 1.75 - .52 * p.z;
        let fold = select(f.accents.y, f.accents.z, p.x > 0.);
        p.y += span * (sin(phase) * .81 + 2.19 * fold);
        p.x *= 1. - .7 * fold;
        p.x += smoothstep(1.45, 4.65, p.z) * .49 * sin(t * 2.68 - 1.44 * p.z);
    }
    if (id == TURTLE || id == HATCHLING) {
        let phase = select(1.69, 3.04, id == HATCHLING) * t;
        let fin = max(0., weight);
        p.y += fin * .37 * sin(phase - 1.24 * fin);
        p.z += fin * .14 * cos(phase - .75 * fin);
        p.y += .08 * smoothstep(.72, 1.4, -p.z) * cos(phase * .67);
    } else if (id == LEVIATHAN) {
        let undulation = sin(t * 1.13 - .46 * p.z);
        p.x += max(weight, 0.) * 1.81 * undulation;
        p.y += max(-weight, 0.) * .88 * sin(t * .81 - .20 * p.z);
        p.y += .22 * sin(t - .46 * p.z);
    } else if (id == WHALE) {
        let tail = max(weight, 0.) * .82 * sin(1.42*t - .51*p.z);
        let fins = max(-weight, 0.) * .29 * sin(1.42*t + 1.6);
        p.y += tail + fins;
    } else if (weight > 0) {
        if (id < 3) {
            p.y += weight * 0.105 * sin(p.z * 5.2 - t * 3.8);
            p.x += weight * 0.069 * cos(p.z * 4.0 - t * 2.45);
            let drag = weight * (1. - f.bedtime.w);
            p.x += drag * (.67 * f.swimmer.y - .58 * f.swimmer.x);
            p.z += drag * (.85 * f.swimmer.y + .47 * f.swimmer.x);
        } else if (id == 3) {
            let beat = select(t * 4.9, f.wings.x, f.wings.w > 0.);
            let sweep = beat - p.z * 5.3 - abs(p.x) * 1.8;
            let stroke = (.141 + .067 * f.wings.z) * sin(sweep);
            p.y += weight * (stroke - .17 * p.x * f.wings.y);
            p.x += smoothstep(.22, .76, p.z) * (.11 * sin(beat - 6. * p.z) - .32 * f.wings.y);
        } else if (id < 22) {
            p.x += weight * 0.14 * sin(v.p.y * 2.6 + t * 1.5 + id);
            p.z += weight * 0.11 * cos(v.p.y * 3.4 + t * 1.3 + id);
        } else {
            p.x += weight * 0.14 * sin(p.z * 4.0 + t * 10.1 + id);
        }
    }
    if (id == 1) {
        p.x += .048 * sin(t * 2.46) * smoothstep(.48, .85, p.y);
        let hem = smoothstep(.41, .615, -p.y) * (1. - smoothstep(.625, .67, -p.y));
        p.y += .012 * hem * sin(t * 4.1 + p.x * 11. + p.z * 8.);
        p = lumi_pose(p, weight, 1.);
    }
    if (id >= 4 && id < 22) {
        let breath = sin(t * 2.1 + id);
        p *= vec3f(1.0 - breath * 0.059, 1.0 + breath * 0.09, 1.0 - breath * 0.059);
    }
    return (f.model[u32(id)] * vec4f(p, 1)).xyz;
}

@vertex
fn vs_shadow(v: Vertex, @builtin(instance_index) index: u32) -> @builtin(position) vec4f {
    if (v.data.x >= 11 || (v.data.w == LENS && f.lens.z == 0.)) {
        return vec4f(0, 0, 2, 1);
    }
    if (lumi_tail(v)) {
        return f.light_clip * vec4f(tail_skin(v).p, 1);
    }
    if (singer(v.data.w)) {
        return f.light_clip * vec4f(mermaid_skin(v).p, 1);
    }
    if (wild_animal(v.data.w)) {
        return f.light_clip * vec4f(wildlife_skin(v).p, 1);
    }
    return f.light_clip * vec4f(deform(v, instance_id(v, index)), 1);
}

// The last three marks sit over the nautilus, hatchling and mother.
fn beacon_point(i: u32) -> vec3f {
    var p = f.marks[i].xyz;
    p.y += .19 * sin(f.eye_time.w * 1.8 + f32(i));
    if (i >= 48u) {
        p.y += select(1.76, 2.92, i == 49u);
    }
    return p;
}

fn sprite(v: Vertex) -> vec3f {
    let kind = v.data.x;
    let seed = v.data.z;
    let t = f.eye_time.w;
    var size = v.data.y;
    var p = v.p;
    if (kind == 12) {
        // Wrap a volume around the player rather than emitting only in the grotto.
        let span = vec3f(36., 32., 36.);
        p += span * round((f.hero.xyz - p) / span);
        p += vec3f(sin(seed + t * .43), sin(seed * 1.83 + t * .66), cos(seed + t * .22)) * .64;
    } else if (kind == 13) {
        let path = f.goal.xyz - f.star.xyz;
        let length_ratio = min(1.0, 8. / max(length(path), 0.1));
        let phase = seed * 8.0 - t * 2.6;
        let arch = vec3f(sin(phase) * .47, .83 + .42 * cos(phase), .32 * sin(phase));
        p = f.star.xyz + path * (seed * length_ratio) + arch * sin(seed * 3.14159);
        let knot = pow(max(0., cos(seed * 51. - t * 5.0)), 18.);
        size = .023 + .041 * knot;
        size *= f.travel.w;
        if (f.hero.w < 1.5 || length(path) < 1.6) {
            size = 0;
        }
    } else if (kind == 14) {
        p = f.star.xyz;
    } else if (kind == 15) {
        p = f.model[4u + u32(seed)][3].xyz;
    } else if (kind == 21) {
        let age = fract(.079 * t + seed * .3281);
        let turn = seed * 2.399963 + age * 10. - t * .41;
        let width = .11 + 2.1 * age * fract(seed * .3053);
        p += vec3f(width * cos(turn), 13. * age, width * sin(turn));
        size = f.goal.w * (.045 + .16 * fract(seed * .214)) * (1. - age * .62);
    } else if (kind == 19 && f.lens.z > 0.) {
        let age = clamp(f.motion.w * 1.35 - .35 * fract(seed * .3701), 0., 1.);
        let angle = seed * 2.399963 + .53 * age;
        let radius = .72 + age * (.31 + .48 * fract(seed * .9711));
        p = f.motion.xyz + vec3f(radius * cos(angle), radius * sin(angle) + .23 * age, -.34);
        size = (.030 + .047 * fract(.618 * seed)) * sin(age * 3.141593);
    } else if (kind == 19) {
        let age = 1. - f.pulse.w;
        let radius = sqrt(age) * (.28 + 1.7 * fract(seed * .78329));
        let height = 2. * fract(seed * .6180339) - 1.;
        let angle = seed * 1.715036 + age * 1.4 + sin(seed * 4.12);
        let axis = vec2f(cos(angle), sin(angle)) * sqrt(max(0., 1. - height * height));
        let origin = mix(f.star.xyz, f.pulse.xyz, age);
        p = origin + radius * vec3f(axis.x, height, axis.y) + vec3f(0, age * age, 0);
        size = (.013 + .072 * fract(seed * .3091)) * f.pulse.w;
    } else if (kind == 33) {
        let lit = f.lamps[u32(v.data.y)].w;
        let age = fract(t * .29 + seed * .617);
        let angle = seed * 2.4 + age * 4.7;
        let radius = .72 + age * (1.3 + .82 * sin(seed));
        p += vec3f(radius * cos(angle), 4.8 * age, radius * sin(angle));
        size = (.028 + .073 * fract(seed * .32)) * sin(age * 3.14159) * lit;
    } else if (kind == 17) {
        let age = fract(seed * .57243 + t * .179);
        let turn = seed * 2.4 + age * 4.3;
        let radius = 3.36 * (.32 + .68 * fract(seed * .3427)) * (1. + .21 * sin(age * 8.));
        p.x += radius * cos(turn);
        p.z += radius * sin(turn);
        p.y += (19.4 - p.y) * age;
        size *= 1. - smoothstep(.81, 1., age);
    } else if (kind == 22 || kind == 23) {
        let index = u32(seed);
        p = beacon_point(index);
        let d = distance(p, f.eye_time.xyz);
        let is_turtle = index >= 48u;
        let is_gate = index >= 36u && index < 41u;
        let is_pearl = index < 36u;
        let multiplier = select(1., 1.52, f.travel.x >= 12.);
        let scan = f.motion.w * smoothstep(0., 1., (1. - f.motion.w) * 7.);
        let reveal = 1. - smoothstep(17., 43. * multiplier + 57. * scan, d);
        let available = f.marks[index].w < .5;
        let show = available && (index != 49u || f.discoveries.z > .5);
        let spark = select(1., reveal, is_pearl);
        if (kind == 22) {
            size = select(1.99, 1.24, is_pearl || is_turtle);
            size *= (1. + .013 * d + scan * .71) * spark;
            if (is_gate) {
                size *= .31;
            }
        } else {
            let strand = v.data.y;
            let turn = 6.28318 * strand / 49. + .56 * t;
            let phase = fract(strand * .754877 + t * .28);
            var radius = select(1.05, .72, is_pearl || is_turtle);
            size = .034 + .045 * fract(strand * .248);
            if (is_gate) {
                let a = max(index - 1u, 36u);
                let b = min(index + 1u, 40u);
                let axis = normalize(f.marks[b].xz - f.marks[a].xz);
                p += 4.03 * vec3f(-axis.y * cos(turn), sin(turn), axis.x * cos(turn));
                size *= 1.85;
            } else if (index >= 41u && index < 44u) {
                let lat = phase * 3.14;
                p += 1.47 * vec3f(cos(3. * turn) * sin(lat), cos(lat), sin(3. * turn) * sin(lat));
                size *= 2.2;
            } else {
                if (index == 47u) {
                    radius = mix(5.4, .94, f.compass.z);
                    size *= 2.;
                }
                let twist = turn + 1.6 * phase;
                p += radius * vec3f(cos(twist), 2.8 * (phase - .35), sin(twist));
                size *= sin(phase * 3.14159) * (1. + scan * 1.6) * spark;
            }
        }
        if (!show) {
            size = 0.;
        }
    } else if (kind == 31) {
        // A handful of curved ribbons of foam along the outer current.
        // Only the arc around the camera needs particles, even at full zoom.
        let delta = f.eye_time.xz - p.xz;
        let layer = floor(seed / 130.);
        let age = fract(t * .109 + seed / 130.);
        let a = atan2(delta.y, delta.x + .00001) + (age - .5) * .68;
        let u = a * 21. + layer * 1.81 - t * .61;
        let radius = v.data.y + 1.64 * cos(u) + .49 * sin(seed * 4.12);
        p.x += radius * cos(a);
        p.z += radius * sin(a);
        p.y = f.eye_time.y + (layer - 5.5) * 2.67 + 2.04 * sin(u) + .24 * cos(seed);
        size = .19 * sin(3.14159 * age) * smoothstep(v.data.y - 41., v.data.y - 8., length(delta));
    } else if (kind == 32) {
        if (f.duet.w == 0.) {
            return vec3f(0.);
        }
        // Two threads travel from the notch to the tip of a single heart.
        let a = f.model[u32(CORA)][3].xyz;
        let b = f.model[u32(LILA)][3].xyz;
        let angle = seed * 3.141593;
        let x = sin(angle);
        let y = 13. * cos(angle) - 5. * cos(2. * angle) - 2. * cos(3. * angle) - cos(4. * angle);
        let side = select(-1., 1., v.data.y > .5);
        let axis = normalize(vec3f(b.x - a.x, 0., b.z - a.z));
        let growth = .69 + .17 * f.duet.z;
        p = (a + b) * .5 + vec3f(0., .83 + .48 * f.duet.z, 0.);
        p += growth * (axis * (side * x * x * x) + vec3f(0., y / 16., 0.));
        let shown = smoothstep(0., .11, 2.24 * f.duet.z - seed);
        size = f.duet.w * shown * (.058 + .022 * sin(t * 7. + seed * 34.));
    } else if (kind == 30) {
        let age = fract(.109 * t + seed * .4353);
        let r = 5.2 + 2.4 * cos(age * 5.8) + 1.33 * sin(1.74 * seed);
        let a = seed * 2.4 + t * .61;
        p = f.model[18u + u32(v.data.y)][3].xyz;
        p += vec3f(r * cos(a), 19. * age - 12., r * sin(a));
        size = (.081 + .19 * fract(seed * .7829)) * sin(age * 3.14159);
    } else if (kind == 27) {
        let radius = 3.4 + 13.7 * fract(seed * .6180339);
        let a = seed * 2.4 + t * .14;
        p += vec3f(radius * cos(a), 1.8 + 8.6 * sin(t * .22 + seed), radius * sin(a));
        size = .05 + .15 * pow(.5 + .5 * sin(seed + 2.1 * t), 3.);
    } else if (kind == 28) {
        let i = u32(v.data.y);
        let sounding = (u32(f.harp.w) & (1u << i)) != 0u;
        let resonating = (u32(f.accents.x) & (1u << i)) != 0u;
        let phase = seed * .177 - t * 1.84;
        let width = select(.29, 1.21, resonating);
        p.x += (v.data.y - 2.) * 4. + width * sin(phase);
        p.z += width * cos(phase);
        p.y += (fract(seed * .421 + .188 * t) - .5) * 15.;
        size = select(.05, .16, sounding) + select(0., .12, resonating);
    } else if (kind == 29) {
        let a = seed * 2.4 + .44 * t;
        let orbit = .84 + 2.27 * fract(seed * .6273);
        p += vec3f(orbit * cos(a), 1.71 * sin(a * 2. + sin(seed)), orbit * sin(a));
        size = .12 + .04 * sin(t + seed);
    } else if (kind == 25) {
        let age = fract(.33 * t + seed * .61803);
        let turn = seed * 1.49 + 3.2 * age;
        let ring_radius = 3.8 * (1. - age);
        let side = normalize(vec3f(-72. - p.z, 0., p.x));
        p += ring_radius * (side * cos(turn) + vec3f(0., sin(turn), 0.));
        size = (.07 + .22 * fract(seed * .754)) * sin(age * 3.14);
    } else if (kind == 26) {
        let age = 1. - f.echo.w;
        let a = seed * 2.399963;
        let ring_radius = 3.8 + age * 18.;
        p = f.echo.xyz + vec3f(cos(a), .17 * sin(a * 3. + t), sin(a)) * ring_radius;
        p.y += 1.18 * cos(seed * 4.12) + age * 4.1;
        size = (.03 + .23 * fract(seed * .754)) * f.echo.w;
    } else if (kind == 24) {
        let axis = normalize(f.motion.xyz + vec3f(0.,0.,.00001));
        let age = fract(seed * .618033 + t * 1.82);
        let angle = seed * 1.9375 + t * 1.54 - age * 1.63;
        let radius = (.15 + age * .8) * (1. + .5 * f.travel.z);
        p = f.hero.xyz - axis * age * min(f.state.w * .35, 7.);
        p += radius * (cos(angle) * f.right.xyz + sin(angle) * f.up.xyz);
        size = (.038 + f.travel.z * .116) * sin(age * 3.14) * smoothstep(5., 12., f.state.w);
    } else if (kind == 18) {
        let pose = swarm[u32(seed)];
        let tangent = vec3f(cos(pose.w), .075 * cos(seed + t), sin(pose.w));
        let tail = .12 * sin(seed + t * 9.65);
        size *= .68 + .60 * fract(seed * .754877);
        size *= select(1., 2.45, seed >= 8192.);
        return pose.xyz + size * (v.uv.x * tangent * 1.82 + f.up.xyz * (v.uv.y * .38 + tail * v.uv.x));
    }
    return p + size * (v.uv.x * f.right.xyz + v.uv.y * f.up.xyz);
}

@vertex
fn vs_main(v: Vertex, @builtin(instance_index) index: u32) -> Surface {
    let instance = instance_id(v, index);
    var out: Surface;
    out.uv = v.uv;
    out.data = v.data;
    out.tint = v.tint;
    if (v.data.x == 11) {
        out.clip = vec4f(v.uv, 1, 1);
        return out;
    }
    if (v.data.w == LENS && f.lens.z == 0.) {
        out.clip = vec4f(0, 0, 2, 1);
        return out;
    }
    if (v.data.x >= 12) {
        let spark = v.data.x == 19 && v.data.z < 42. && f.motion.w > 0. && f.motion.w < 1.;
        if (f.state.x > 0. || (f.lens.z > 0. && v.data.x != 12 && !spark)) {
            out.clip = vec4f(0, 0, 2, 1);
            return out;
        }
        out.p = sprite(v);
    } else if (v.data.w >= 1. && v.data.w <= 2. && distance(f.hero.xyz, f.eye_time.xyz) < .96) {
        // Hide the swimmer when a wall moves the camera inside her hat.
        out.clip = vec4f(0, 0, 2, 1);
        return out;
    } else if (lumi_tail(v)) {
        let animated = tail_skin(v);
        out.p = animated.p;
        out.n = animated.n;
    } else if (wild_animal(v.data.w)) {
        let center = garden.wildlife[u32(v.data.w - FIRST_WILD)][3];
        if (center.w == 0. || distance(center.xyz, f.eye_time.xyz) < .57) {
            out.clip = vec4f(0, 0, 2, 1);
            return out;
        }
        let animated = wildlife_skin(v);
        out.p = animated.p;
        out.n = animated.n;
        out.tint = animated.tint;
    } else if (singer(v.data.w)) {
        let waist = f.model[u32(v.data.w)][3];
        if (waist.w == 0. || distance(waist.xyz, f.eye_time.xyz) < 1.05) {
            out.clip = vec4f(0, 0, 2, 1);
            return out;
        }
        let animated = mermaid_skin(v);
        out.p = animated.p;
        out.n = animated.n;
        out.tint = singer_color(v);
    } else {
        if (v.data.w == MANTA && f.gifts.y > 0. && distance(f.hero.xyz, f.eye_time.xyz) < 1.65) {
            out.clip = vec4f(0, 0, 2, 1);
            return out;
        }
        out.p = deform(v, instance);
        if (v.data.w > FISH) {
            out.n = plant_rotation(instance) * v.n;
            let col = .5 + .5 * sin(f32(instance) * 39.19);
            let hue = select(v.tint.brg, v.tint.gbr, (instance & 1u) == 1u);
            out.tint = vec4f(mix(v.tint.rgb, hue, .57 * col * col), v.tint.a);
        } else if (v.data.w == FISH) {
            out.n = fish_axes(instance) * v.n;
            let group = instance / 48u;
            if (group % 3u == 1u) {
                out.tint = vec4f(v.tint.rgb * vec3f(.88,.96,1.) + vec3f(.10,.02,.08), v.tint.a);
            } else if (group % 3u == 2u) {
                out.tint = vec4f(v.tint.brg, v.tint.a);
            }
            let separation = distance(f.school_position[instance].xyz, f.eye_time.xyz);
            if (separation < .65) {
                out.clip = vec4f(0, 0, 2, 1);
                return out;
            }
        } else {
            var n = v.n;
            if (v.data.w == 1.) {
                n = lumi_pose(n, v.data.y, 0.);
            }
            out.n = normalize((f.model[u32(v.data.w)] * vec4f(n, 0)).xyz);
        }
    }
    out.clip = f.world_clip * vec4f(out.p, 1);
    return out;
}

fn squared(x: f32) -> f32 {
    return x * x;
}

fn plankton(v: Surface, d: f32) -> vec4f {
    let k = round(v.data.x);
    let t = f.eye_time.w;
    let r = length(v.uv);
    let wave = 0.5 + 0.5 * sin(t * 2.3 + v.data.z * 75.);
    let halo = squared(max(0., 1.0 - r));
    if (k == 12) {
        let day = mix(vec3f(.35,.68,1.), vec3f(1.,.88,.60), wave);
        let plankton_light = mix(vec3f(.09,.47,1.35), vec3f(.31,1.7,1.35), wave);
        let tint = mix(day, plankton_light, f.sky.source.w);
        return vec4f(tint * 2.9, halo * (wave * .92 + .28) * smoothstep(.7, 2.4, d) * exp(-.040*d));
    }
    if (k == 22 || k == 23) {
        let index = u32(v.data.z);
        var tint = vec3f(4.5, 1.81, .29);
        if (index >= 36u && index < 41u) {
            tint = vec3f(.22, 3.5, 3.);
        } else if (index >= 41u && index < 44u) {
            tint = vec3f(4.6, .16, .43);
        } else if (index == 44u || index >= 48u) {
            tint = vec3f(.18, 3.38, 2.96);
        } else if (index == 45u || index == 47u) {
            tint = vec3f(3.18, .38, 2.42);
        }
        let scan = f.motion.w;
        let cut = smoothstep(.5, 2.7, d) * (1. - smoothstep(92., 138., d));
        if (k == 23) {
            return vec4f(tint * 1.86, (1. - smoothstep(.12, 1., r)) * cut);
        }
        let jewel = abs(v.uv.x) * .94 + abs(v.uv.y) * .53;
        let core = 1. - smoothstep(.103, .14, jewel);
        let gleam = exp(-92. * abs(v.uv.x * v.uv.y)) * halo;
        let aura = .36 * halo * (.72 + .28 * wave) + gleam * (.44 + .55 * scan);
        let halo_ring = exp(-squared((r-.31)*51.)) * (.44 + .4 * wave);
        return vec4f(tint + vec3f(2.6,2.,1.62) * core, cut * min(1., core + aura + halo_ring));
    }
    if (k == 33) {
        let rim = exp(-squared((r - .7) * 8.));
        let glint = exp(-squared(distance(v.uv, vec2f(-.34, .43)) * 5.));
        let color = mix(vec3f(.21, 1.39, 1.7), vec3f(2.4, 1.06, .23), wave);
        return vec4f(color + glint * 2., (.16 * halo + .58 * rim + glint) * smoothstep(.5, 2., d));
    }
    if (k == 32) {
        let color = select(vec3f(.42, 3.78, 2.99), vec3f(4.52, .75, 2.46), v.data.y > .5);
        return vec4f(color + 2.8 * halo, halo * smoothstep(.35, 1.65, d));
    }
    if (k == 31) {
        let foam = mix(vec3f(.22, 1.91, 2.16), vec3f(1.38, 2.35, 2.69), wave);
        let fade = smoothstep(.49, 3.6, d) * (1. - smoothstep(19., 47., d));
        return vec4f(foam, halo * fade);
    }
    if (k == 30) {
        let color = weave(1u + u32(v.data.y));
        let fade = smoothstep(.5, 2.6, d) * (1. - smoothstep(77., 110., d));
        return vec4f(color * 3.2, halo * fade);
    }
    if (k == 27 || k == 28 || k == 29) {
        var glow = vec3f(4.5, 1.46, .22);
        if (k == 28) {
            glow = 2.38 + 1.87 * cos(vec3f(0., 2.1, 4.2) + v.data.y * 1.46);
        }
        if (k == 29) {
            glow = select(vec3f(.19, 2.8, 3.5), vec3f(3.12, .43, 3.1), f.gifts.z > .5);
        }
        return vec4f(glow, halo * smoothstep(.3, 1.78, d) * (1. - smoothstep(52., 121., d)));
    }
    if (k == 25 || k == 26) {
        let color = select(vec3f(.22, 3.4, 3.27), vec3f(3.21, .71, 3.94), v.data.y > 1.5);
        let fade = smoothstep(.5, 3., d) * (1. - smoothstep(97.,160., d));
        return vec4f(color, (halo + .19 * exp(-38. * abs(v.uv.x * v.uv.y))) * fade);
    }
    if (k == 24) {
        let prism = .5 + .5 * cos(v.data.z * .087 + t * 4. + vec3f(0.,2.,4.));
        let color = select(vec3f(.62,2.1,2.61), prism * 3.6, f.travel.x >= 36.);
        return vec4f(color, halo * (.3 + .7 * f.travel.z));
    }
    if (k == 21) {
        let color = mix(vec3f(2.2,.35,.72), vec3f(6.,3.45,.62), wave);
        return vec4f(color, halo * .76 * f.goal.w);
    }
    if (k == 19) {
        let sparkle = exp(-90. * abs(v.uv.x * v.uv.y)) * max(0., 1. - r);
        let power = select(f.pulse.w, f.lens.w, f.lens.z > 0.);
        let alpha = (halo + sparkle) * (.35 + .62 * wave) * power;
        return vec4f(5.2, 2.46, .74, min(1., alpha));
    }
    if (k == 17) {
        let rim = exp(-squared((r-.78) * 10.));
        let glint = exp(-squared(distance(v.uv, vec2f(-.37,.51))*5.));
        let c = vec3f(.21,.56,.98) * (.17 + rim) + vec3f(1.7,1.3,1.9) * glint;
        let fade = smoothstep(.82,2.1,d) * exp(-.058*d);
        return vec4f(c, (.085 * halo + .56*rim + glint) * fade);
    }
    if (k == 18) {
        let flicker = .45 + .40 * sin(v.data.z * .37 + t * 3.1);
        let palette = mix(vec3f(.16,.88,1.74), vec3f(1.13,1.,.55), .25 + .22 * cos(floor(v.data.z/1024.)));
        let c = palette * flicker;
        let visibility = smoothstep(1.6, 4.6, d) * (1. - smoothstep(39.,92., d));
        return vec4f(c, (1. - smoothstep(.46, 1., r)) * visibility * .73);
    }
    if (k == 13) {
        return vec4f(4., 1.8, .38, halo * (1.-smoothstep(.68,1.,v.data.z)) * (.56 + .4 * wave));
    }
    if (k == 14) {
        let flare = exp(-12.*abs(v.uv.x*v.uv.y)*13.);
        let intensity = .085 * halo + flare * .26 * halo;
        return vec4f(vec3f(3.5,.88,.36) * (1. + 1.4 * f.star.w), intensity);
    }
    if (k == 15) {
        let hue = mix(vec3f(.58,.42,1.5), vec3f(1.95,.94,.18), f.linked[u32(v.data.z)]);
        return vec4f(hue, .18 * halo);
    }
    return vec4f(3.,1.4,.4, halo * (.045 + .043 * wave + .18 * step(3.9, f.hero.w)));
}

fn hash12(p: vec2f) -> f32 {
    var q = fract(vec3f(p.xyx) * .1031);
    q += dot(q, q.yzx + vec3f(33.33));
    return fract((q.x + q.y) * q.z);
}

fn noise2(p: vec2f) -> f32 {
    let i = floor(p);
    let a = fract(p);
    let b = a*a*(3.-2.*a);
    return mix(mix(hash12(i), hash12(i+vec2f(1,0)), b.x),
               mix(hash12(i+vec2f(0,1)), hash12(i+vec2f(1,1)), b.x), b.y);
}

fn caustic(p: vec2f, time: f32) -> f32 {
    var q = p * 3.7;
    q += vec2f(sin(q.y - time), sin(q.x + time)) * .51;
    let a = sin(q.x + .6*sin(q.y*1.35+time*.8));
    let b = sin(q.y + .5*cos(q.x*1.2-time*.7));
    let c = sin(q.x+q.y*1.17+time*.7);
    let focus = abs(a + b + .82 * c);
    return exp(-focus*10.) + .33*exp(-focus*2.);
}

fn visibility(p: vec3f, n: vec3f) -> f32 {
    let l = f.light_clip * vec4f(p + n * .013, 1.);
    let uv = l.xy * vec2f(.5, -.5) + .5;
    let edge = 1. - smoothstep(.90, .998, max(abs(l.x), abs(l.y)));
    if (edge == 0.) {
        return 1.;
    }
    // Three adjacent bilinear comparisons give four texel weights along
    // each axis: (1 - t, 1, 1, t). Fold each pair into one filtered lookup.
    let size = vec2f(textureDimensions(shadow_map));
    let texel = uv * size - .5;
    let center = floor(texel) + .5;
    let t = fract(texel);
    let left = 2. - t;
    let right = 1. + t;
    let a = (center - 1. + 1. / left) / size;
    let b = (center + 1. + t / right) / size;
    let z = l.z - .00028;
    let lo = textureSampleCompareLevel(shadow_map, compare, a, z) * left.x
           + textureSampleCompareLevel(shadow_map, compare, vec2f(b.x, a.y), z) * right.x;
    let hi = textureSampleCompareLevel(shadow_map, compare, vec2f(a.x, b.y), z) * left.x
           + textureSampleCompareLevel(shadow_map, compare, b, z) * right.x;
    let light = lo * left.y + hi * right.y;
    return mix(1., light / 9., edge);
}

// The sunlit eastern shelf, the green kelp beds and the trench have very
// different light fields. The transition depends on depth as well as position.
fn water_light() -> vec3f {
    let p = f.eye_time.xyz;
    let garden = smoothstep(13., 61., p.x) * smoothstep(-103., -50., p.z);
    let kelp = smoothstep(35., 92., -p.x) * smoothstep(-77., -24., p.z);
    let dusk = smoothstep(1., 34., -p.y) + .44 * smoothstep(53., 132., -p.z);
    let upper = vec3f(1.05, 1.24, 1.04) + garden * vec3f(.28, 1.45, .05) + kelp * vec3f(.26, .91, -.24);
    let twilight = mix(upper, vec3f(1.8,.57,.97), min(1., dusk * .91));
    return mix(twilight, vec3f(1.2,.09,.19), smoothstep(18., 64., -p.y));
}

fn deep_color(dir: vec3f) -> vec3f {
    let towards_light = pow(max(dot(dir, f.sky.source.xyz), 0.), 10.);
    let sky = smoothstep(-.30, .86, dir.y);
    let water = mix(f.sky.horizon.rgb, f.sky.surface.rgb, sky);
    return (water + f.sky.beam.rgb * towards_light) * water_light();
}

fn ocean(color: vec3f, dir: vec3f, d: f32) -> vec3f {
    let extinction = vec3f(.033, .023, .017) * max(d - 3., 0.) + .000087 * d * d;
    let trans = exp(-extinction);
    let horizon = exp(-abs(dir.y + .05) * 4.);
    let far = deep_color(dir);
    let tint = vec3f(.008, .067, .163) * f.sky.horizon.w + vec3f(.16, .026, .019) * f.sky.surface.w;
    let veil = far + water_light() * tint * horizon * smoothstep(9., 53., d);
    return mix(color * trans + veil * (1. - trans), far, smoothstep(126., 219., d));
}

fn finish_material(
    p: vec3f, view: vec3f, dist: f32, n: vec3f, albedo: vec3f,
    light: vec3f, alpha: f32, hero: bool,
) -> vec4f {
    var lit = light;
    let night = smoothstep(6., 58., -p.y);
    if (!hero && dist > 17.) {
        lit += .16 * albedo * f.sky.horizon.w * (1. - night) * smoothstep(17., 44., dist);
    }
    let ring = abs(distance(f.pulse.xyz, p) - 7. * (1. - f.pulse.w));
    lit += vec3f(6., 2.55, .65) * exp(-ring * 18.) * f.pulse.w;
    if (f.state.x == 1) {
        return vec4f(n * .5 + .5, alpha);
    }
    if (f.state.x == 2) {
        return vec4f(albedo, alpha);
    }
    if (f.state.x == 3) {
        return vec4f(vec3f(visibility(p, n)), alpha);
    }
    return vec4f(ocean(lit, -view, dist), alpha);
}

// The glowing jelly replaces all direct lighting. Shade its overlapping
// layers before evaluating the opaque material and its sunlight filter.
fn shade_jelly(v: Surface, view: vec3f, dist: f32, n: vec3f, albedo: vec3f) -> vec4f {
    let p = v.p;
    let t = f.eye_time.w;
    let id = round(v.data.w);
    let rim = pow(1. - clamp(dot(n, view), 0., 1.), 3.);
    let pulse = .5 + .5 * sin(id + t * 2.1);
    let glow = v.data.z * (.58 + .36 * pulse) * (1. + .40 * f.sky.source.w);
    let jelly = vec3f(1.28, .51, 1.26);
    var lit = albedo * (glow * jelly + rim * 1.35 + .10) + vec3f(.47, .33, 1.1) * rim;
    if (id >= 4 && id < 7 && f.linked[u32(id) - 4u] > 0.) {
        lit = mix(lit, vec3f(2.1, .64, .19) * glow, .34);
    }
    if (id >= 18 && id < WHALE) {
        let strand = weave(u32(id) - 17u);
        let sheen = dot(albedo, vec3f(.43, .29, .28));
        lit = strand * (sheen * glow * 1.28 + rim) + .13 * lit;
    }
    let vein = .5 + .5 * pow(clamp(1. - abs(sin(29. * v.uv.x + 5. * v.uv.y)), 0., 1.), 4.);
    lit += vec3f(.51, .21, .23) * vein * glow * .32;
    var alpha = min(.91, v.tint.a * .82 + .25 * rim) * smoothstep(.55, 2.6, dist);
    let camera_arm = f.hero.xyz - f.eye_time.xyz;
    let s = dot(p - f.eye_time.xyz, camera_arm) / max(.01, dot(camera_arm, camera_arm));
    let lateral = length(p - f.eye_time.xyz - camera_arm * s);
    let window = smoothstep(.33, .95, s) + smoothstep(1.18, 3.5, lateral);
    alpha *= mix(.034, 1., min(1., window));
    return finish_material(p, view, dist, n, albedo, lit, alpha, false);
}

struct MaterialDetail {
    color: vec3f,
    perturb: vec3f,
}

// WebGPU requires the whole fragment quad to reach every derivative.
// Only opaque surfaces carry knit, basalt and sand textures. Take the
// gradients before branching on the sky in the opaque pass.
fn material_detail(v: Surface) -> MaterialDetail {
    let material = round(v.data.x);
    let dx = dpdx(v.p);
    let dy = dpdy(v.p);
    let du = dpdx(v.uv);
    let dv = dpdy(v.uv);
    var color = vec3f(1.);
    var grain = 0.;
    if (wild_animal(v.data.w) && v.data.z < 0.) {
        // The small inhabitants use their own dye. Sample the yarn with
        // explicit derivatives so the relief fades at a distance.
        let fabric = textureSampleGrad(knit, linear_filter, v.uv * 2., du * 2., dv * 2.).rgb;
        grain = dot(fabric, vec3f(.42,.43,.15));
        color = vec3f(.75 + .50 * grain);
        if (v.data.z > -1.5) {
            // Stagger the scallops from one row of scales to the next.
            let cell = v.uv * vec2f(32., 20.);
            let u = fract(cell.x + .5 * floor(cell.y)) - .5;
            let edge = abs(fract(cell.y) - .72 + 1.43 * u * u);
            let near = 1. - smoothstep(.19, .62, 32. * max(length(du), length(dv)));
            let scallop = exp(-edge * edge * 105.) * near;
            color += vec3f(.15, .16, .19) * scallop;
            grain += .21 * scallop;
        }
    } else if (material == 4 && v.data.w == 0.) {
        // The bedspread follows a world-space stitch grid on the curved
        // mattress. Its thread is dyed independently of Lumi's outfit.
        let fabric = textureSampleGrad(knit, linear_filter, v.p.xz * .65, dx.xz * .65, dy.xz * .65);
        grain = fabric.g;
        color = vec3f(.42 + grain * 1.65);
    } else if (material == 4) {
        let yarn = textureSampleGrad(knit, linear_filter, v.uv, du, dv).rgb;
        grain = yarn.g;
        color = pow(yarn, vec3f(1.45)) * weave(u32(f.atlas.w));
    } else if (material == 8) {
        let proj = v.p * .32;
        let n = normalize(v.n);
        var weights = n * n;
        weights *= weights;
        weights /= max(.001, dot(weights, vec3f(1)));
        let a = textureSampleGrad(basalt, linear_filter, proj.zy, dx.zy * .32, dy.zy * .32).rgb;
        let b = textureSampleGrad(basalt, linear_filter, proj.xz, dx.xz * .32, dy.xz * .32).rgb;
        let c = textureSampleGrad(basalt, linear_filter, proj.xy, dx.xy * .32, dy.xy * .32).rgb;
        let stone = a * weights.x + b * weights.y + c * weights.z;
        grain = stone.g;
        color = pow(stone, vec3f(1.3)) * vec3f(.44, .55, .64);
    } else if (material == 9) {
        let beach = textureSampleGrad(sand, linear_filter, v.p.xz * .38, dx.xz * .38, dy.xz * .38).rgb;
        grain = beach.g;
        color = beach;
    }
    let h = vec2f(dpdx(grain), dpdy(grain));
    let perturb = normalize(dx + vec3f(.0000001)) * h.x + normalize(dy + vec3f(.0000001)) * h.y;
    return MaterialDetail(color, perturb);
}

fn facing_normal(v: Surface, view: vec3f) -> vec3f {
    let n = normalize(v.n);
    return select(n, -n, dot(n, view) < 0.);
}

fn shade(v: Surface, view: vec3f, dist: f32, detail: MaterialDetail) -> vec4f {
    let id = round(v.data.w);
    let material = round(v.data.x);
    let p = v.p;
    let t = f.eye_time.w;
    let albedo = pow(max(v.tint.rgb, vec3f(0)), vec3f(2.2)) * detail.color;
    let strength = select(1.1, 2.4, material == 4);
    let n = normalize(facing_normal(v, view) - detail.perturb * strength);

    let hero = (id > 0 && id < 4) || id == TURTLE || id == HATCHLING || id == MANTA ||
               singer(id) || wild_animal(id) || id == LENS ||
               (f.lens.z > 0. && (id == WHALE || id == FISH));
    let shadow = visibility(p,n);
    let light = max(0., dot(n,f.sky.source.xyz));
    let rim = pow(1.-clamp(dot(n,view), 0., 1.), 3.);
    let key = normalize(vec3f(.65, .71, .21));
    let face = max(0., dot(n, key) * .88 + .12);
    let mask = caustic(p.xz - p.y * f.sky.source.xz / f.sky.source.y, t * .5);
    let ambient = mix(vec3f(.019,.018,.065), vec3f(.082,.20,.43), n.y*.5+.5);
    let direct = vec3f(.37, .88, 1.76) * shadow * light;
    let night = smoothstep(6., 58., -p.y);
    let shallows = smoothstep(-8., 4., p.y);
    var irradiance = ambient + direct * (.69 + mask*2.35);
    irradiance *= mix(vec3f(1.24,1.08,1.02), vec3f(.14,.08,.23), night);
    irradiance += vec3f(.12,.17,.22) * (1. - night) * (.42 + .58 * shallows);
    // At depth the remaining light mostly comes from the reef itself.
    // Avoid applying the full lunar falloff on top of deep extinction.
    let reef_light = mix(f.sky.reef.rgb, vec3f(1.), .72 * night);
    irradiance *= reef_light;
    if (hero) {
        let reflected = vec3f(.20, .061, .105) * pow(max(0., -n.y), 2.);
        let fill = vec3f(.124,.087,.13) + ambient * .56 + reflected;
        irradiance = fill + vec3f(.80,.68,.59) * face * (.51 + .49*shadow);
        let key_tint = mix(vec3f(1.), f.sky.reef.rgb, .54);
        irradiance += vec3f(.80,1.33,2.1) * key_tint * light * shadow * (.82 + .52*mask);
    }
    let delta = f.star.xyz - p;
    let falloff = (.141 + f.star.w * .34) / (.15 + dot(delta,delta));
    let lamp = vec3f(1.76,.74,.31) * falloff * f.sky.reef.w;
    irradiance += lamp * (.085 + max(0.,dot(normalize(delta),n)));
    if (f.bedtime.w > 0.) {
        let moon = f.bedtime.xyz + vec3f(-2.56, .59, 1.) - p;
        let warm = (.32 + max(0.,dot(normalize(moon), n))) / (.75 + dot(moon, moon));
        irradiance += vec3f(2.6, .86, .28) * warm * f.bedtime.w;
    }
    if (f.gifts.z > .5) {
        let deep = smoothstep(0., 25., -f.hero.y);
        let reach = 1. - smoothstep(.5, 16., length(delta));
        irradiance += vec3f(.18,.84,1.31) * deep * reach * (.32 + .82 * max(0., dot(normalize(delta), n)));
    }
    let beacon = vec3f(3.,5.,-36.) - p;
    let warmth = f.goal.w * 25. / (2. + dot(beacon, beacon));
    irradiance += vec3f(1.6,.57,.23) * warmth * (.17 + max(0.,dot(n,normalize(beacon))));
    let gloss = max(0., dot(reflect(-key,n),view));
    let gleam = pow(max(0., dot(reflect(-f.sky.source.xyz,n),view)),68.);
    var lit = albedo * irradiance;
    let alpha = v.tint.a;
    if (id == 0 && material == 0) {
        let nacre = .5 + .5 * cos(vec3f(1.4, 3.9, 5.8) + 6. * dot(n, view) + .43 * p.y);
        lit += albedo * (vec3f(.28, .26, .49) + nacre * .16);
        lit += .25 * rim + .43 * gleam + .24 * pow(gloss, 42.);
        for (var i = 0; i < 3; i++) {
            let lamp = f.lamps[i];
            let to_lamp = lamp.xyz - p;
            let facing = max(0., dot(n, normalize(to_lamp)));
            let spill = lamp.w * (.24 + facing) / (1. + .11 * dot(to_lamp, to_lamp));
            lit += albedo * vec3f(2.4, 1.01, .28) * spill;
        }
    }
    lit += vec3f(.068,.225,.69) * f.sky.reef.rgb * rim * (.16 + 1.45 * light * shadow);
    if (hero) {
        lit += vec3f(.88,.39,.39) * rim * (.12 + 1.45 * face);
    }
    lit += (0.25 * gleam * shadow + .055*pow(gloss, 16.)) * vec3f(.6,.9,1.);
    if (id == FISH) {
        let glint = pow(max(0., dot(n, normalize(view + f.sky.source.xyz))), 28.);
        lit += .25 * albedo + (.26 + .72 * mask) * rim * vec3f(.21,.79,.91);
        lit += vec3f(1.28,1.53,1.72) * glint;
    }
    if (id == WHALE) {
        let under_light = .14 + .25 * max(0., -n.y);
        lit += albedo * vec3f(.33, .71, 1.) * under_light;
    }
    if (hero && material == 0) {
        // Warm light leaking through the thin gills and soft cheek edges.
        let wrap = pow(clamp(.62 + .38 * dot(-n,f.sky.source.xyz), 0., 1.), 3.);
        let fibre = hash12(v.uv * 16384.);
        lit += albedo * (vec3f(.33,.145,.12) * wrap + vec3f(.18,.17,.22) * face);
        lit += vec3f(1.24,.47,.23) * rim * (.25 + .42*light);
        lit *= .976 + .048 * fibre;
    }
    if (material == 1 || material == 7) {
        let opal = .5 + .5*cos(8.*dot(n,view) + p.x*1.3 + vec3f(.8,2.7,4.7));
        lit += .085*opal + .35*rim + .92*gleam + .37*pow(gloss,52.);
        if (id == 0) {
            let spill = exp(-1.6 * distance(p, f.hero.xyz));
            lit += vec3f(.77,.24,.31) * spill + .11 * opal * (mask + light);
        }
    }
    if (material == 2) {
        let sky = reflect(-view,n).y;
        let strip = pow(max(.0, 1. - abs(sky - .36)), 12.);
        lit = albedo*(.108 + .34*face + .76*smoothstep(-.08,.12,sky) + .33*lamp + strip*2.8);
        lit += vec3f(1.8,1.12,.41) * (pow(gloss,32.)+gleam+.38*rim);
    }
    if (material == 3) {
        let lighthouse = id == 0 && distance(p, vec3f(3,5,-36)) < 3.4;
        let power = select(1., select(.25, 2.9, f.hero.w > 3.5), lighthouse);
        lit += albedo * max(v.data.z,1.5) * power;
        if (id == 0 && v.data.z < 0.) {
            // A wave of light runs from the pearl to its assigned windows.
            let code = u32(round(-v.data.z)) - 1u;
            let lamp = f.lamps[code % 3u];
            let delay = min(.78, distance(p, lamp.xyz) * .037);
            let on = smoothstep(delay, delay + .21, lamp.w);
            let flicker = .5 + .5 * sin(3.6 * t + p.y);
            let resting = vec3f(.007, .057, .14) + .24 * rim + .04 * albedo;
            let pearl = vec3f(.25, 1.02, 1.45) * (.58 + flicker) + .78 * rim;
            let awake = albedo * (3.4 + flicker * .52) + vec3f(.44, .16, .025);
            lit = mix(select(resting, pearl, code >= 3u), awake, on);
        }
        if (id==2) {
            lit += vec3f(1.9,.45,.2) * (1.+3.*f.pulse.w);
        }
    }
    if (material == 4) {
        if (id == 0) {
            lit += albedo * vec3f(.72, .46, .74);
        }
        let sheen = pow(1. - clamp(dot(view,n), 0., 1.), 2.3);
        lit += vec3f(1.,.45,.32)*rim*.38;
        lit += vec3f(.75,.27,.39) * sheen * (.21 + light * shadow);
        lit *= .92 + .16 * hash12(v.uv * 14361.);
    }
    if (material == 5) {
        let studio = pow(max(0., dot(reflect(-view,n), normalize(vec3f(-.51,.64,.59)))), 29.);
        lit += vec3f(.65,.94,1.) * (pow(gloss, 65.) + .46 * studio) + .09*rim;
        lit += albedo * vec3f(.12,.58,.54) * (.63 - .38*n.y);
    }
    if (material == 9) {
        lit *= .73;
        let under = p.xz - f.hero.xz;
        lit *= 1. - .43*exp(-2.2*dot(under,under));
    }
    if (material==10) {
        lit += albedo * reef_light * ((.43 + .79*rim) * (1. - .62 * night));
    }
    if (id == LEVIATHAN && f.state.x == 0.) {
        let fog = 1. - exp(-.019 * max(0., dist - 6.));
        let ink = vec3f(.001, .007, .045) + .13 * lit + .051 * rim * vec3f(.1, .84, 1.);
        let far = deep_color(-view) * vec3f(.53,.60,.92);
        var body = mix(ink, far, fog);
        if (material == 3) {
            let beat = 1.1 + .6 * sin(t * 1.63 - .38 * p.x);
            body += lit * beat * exp(-.056 * dist);
        }
        let disappear = smoothstep(44., 67., dist);
        return vec4f(mix(body, ocean(vec3f(0), -view, dist), disappear), 1.);
    }
    if (wild_animal(id) && v.data.y > 5.5) {
        let eyelid = smoothstep(.50, .92, blink(t + .613 * id));
        lit = mix(lit, vec3f(.047, .014, .06), eyelid);
    } else if (id == 1 && v.data.y == -1.) {
        let eyelid = smoothstep(.50, .92, max(blink(t), f.bedtime.w));
        lit = mix(lit, vec3f(.06, .018, .05), eyelid);
    } else if (id == 1 && v.data.y == -2. && material == 7) {
        // The skirt shades most of the tail. Let its nacre catch light
        // from the water below, especially on the lips of the scales.
        lit += albedo * (.32 + .26 * rim);
    }
    return finish_material(p, view, dist, n, albedo, lit, alpha, hero);
}

// A window through the moving water. The light stays at infinity while
// the waves passing between the camera and the sky refract its outline.
fn surface_lights(dir: vec3f, distortion: vec2f, glint: f32) -> vec3f {
    let moon = f.sky.source.w;
    let source = f.sky.source.xyz;
    let side = normalize(vec3f(-source.z, 0., source.x));
    let up = cross(side, source);
    let offset = (distortion - .5) * vec2f(.009, .015);
    let disc = vec2f(dot(dir, side), dot(dir, up)) + offset;
    let radius = length(disc);
    let edge = 1. - smoothstep(.074, .081, radius);
    let cut = smoothstep(.059, .066, length(disc - vec2f(.03, .025)));
    let sun = mix(vec3f(2.6, 3.2, 2.3), vec3f(4.4, 2.1, .53), f.sky.surface.w);
    let silver = vec3f(1.7, 3.5, 4.) * cut;
    let halo = f.sky.beam.rgb * (.52 + .42 * glint) * exp(-radius * 10.);
    let facing = max(dot(dir, source), 0.);
    let disc_light = (sun * f.sky.beam.w + silver * moon) * edge + halo;
    var light = disc_light * facing;
    if (moon > 0.) {
        // Project a sparse field of stars onto the sky, independent of
        // camera translation. Their reflections flicker with the caustics.
        let grid = (dir.xz / (1. + dir.y) + offset * .19) * 28.;
        let cell = floor(grid);
        let seed = hash12(cell);
        let point = fract(grid) - .2 - .6 * vec2f(seed, hash12(cell + 17.));
        let sparkle = 1. - smoothstep(.009, .063, length(point));
        let stars = sparkle * smoothstep(.64, .93, seed) * (.54 + glint);
        light += vec3f(1.16, 1.92, 2.7) * moon * stars;
    }
    return light * smoothstep(.20, .39, dir.y) * smoothstep(-34., 3., f.eye_time.y);
}

@fragment
fn fs_main(v: Surface) -> @location(0) vec4f {
    let detail = material_detail(v);
    if (round(v.data.x) == 11) {
        if (f.state.x > 0) {
            return vec4f(0, 0, 0, 1);
        }
        let direction = normalize(f.forward.xyz + f.forward.w * (v.uv.x * f.right.xyz * f.right.w/f.up.w + v.uv.y * f.up.xyz));
        var sky = deep_color(direction);
        if (direction.y > .18) {
            let at_surface = f.eye_time.xz + direction.xz * (29. - f.eye_time.y) / direction.y;
            let shift = f.eye_time.w * .11;
            let distort = vec2f(noise2(at_surface * .34 + shift), noise2(at_surface * .57 - shift));
            let bent = at_surface + distort * 1.86;
            let caustics = caustic(bent * .62, f.eye_time.w * .58);
            let dapple = noise2(at_surface * vec2f(.28, .63) + f.eye_time.w * .11);
            let rays = pow(max(dot(direction, f.sky.source.xyz), 0.), 3.);
            let spikes = noise2(bent * vec2f(.7, 1.41) + shift);
            let ripples = .035 + .51 * caustics * dapple * spikes;
            let foam = f.sky.beam.rgb * vec3f(2.47, 1.69, 1.86);
            sky += water_light() * foam * ripples * smoothstep(.24, .81, direction.y) * (.25 + rays);
            sky += surface_lights(direction, distort, caustics);
        }
        return vec4f(sky, 1.);
    }
    let d = distance(f.eye_time.xyz, v.p);
    return shade(v, normalize(f.eye_time.xyz - v.p), d, detail);
}

const PLAIN = MaterialDetail(vec3f(1.), vec3f(0.));

// Only plants and decorative shells reach this entry point. Keep the
// fragment kill out of the pipeline that computes texture gradients.
@fragment
fn fs_nearby(v: Surface) -> @location(0) vec4f {
    let d = distance(f.eye_time.xyz, v.p);
    let ray = f.hero.xyz - f.eye_time.xyz;
    let u = clamp(dot(v.p - f.eye_time.xyz, ray) / max(.01, dot(ray, ray)), 0., 1.);
    let offset = length(v.p - f.eye_time.xyz - u * ray);
    let cut = 1. - smoothstep(.6, 1.15, offset);
    let fade = (1. - smoothstep(.71, 1., u)) * cut;
    if (d < .32 || fade > hash12(floor(v.clip.xy))) {
        discard;
    }
    return shade(v, normalize(f.eye_time.xyz - v.p), d, PLAIN);
}

@fragment
fn fs_translucent(v: Surface) -> @location(0) vec4f {
    let d = distance(f.eye_time.xyz, v.p);
    if (v.data.x >= 12) {
        return plankton(v, d);
    }
    let view = normalize(f.eye_time.xyz - v.p);
    if (round(v.data.x) == 6) {
        let albedo = pow(max(v.tint.rgb, vec3f(0)), vec3f(2.2));
        return shade_jelly(v, view, d, normalize(facing_normal(v, view)), albedo);
    }
    return shade(v, view, d, PLAIN);
}
