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
    model: array<mat4x4f, 24>,
    light_clip: mat4x4f,
    school_position: array<vec4f, 384>,
    school_motion: array<vec4f, 384>,
}
@group(0) @binding(0) var<uniform> f: Frame;
@group(0) @binding(1) var linear_filter: sampler;
@group(0) @binding(2) var knit: texture_2d<f32>;
@group(0) @binding(3) var basalt: texture_2d<f32>;
@group(0) @binding(4) var sand: texture_2d<f32>;
@group(0) @binding(5) var hdr: texture_2d<f32>;
@group(0) @binding(6) var depth_tex: texture_depth_multisampled_2d;
@group(0) @binding(7) var bloom: texture_2d<f32>;
@group(0) @binding(8) var shadow_map: texture_depth_2d;
@group(0) @binding(9) var compare: sampler_comparison;
@group(0) @binding(10) var<storage, read> swarm: array<vec4f>;

@group(0) @binding(11) var<storage, read> plants: array<vec4f>;

const WHALE = 22.;
const LEVIATHAN = 23.;
const FISH = 24.;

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

fn blink(time: f32) -> f32 {
    let wake = 1. - smoothstep(.44, .75, time);
    let blink_time = abs(fract(time / 3.8) - .72) * 3.8;
    return max(wake, 1. - smoothstep(.015, .115, blink_time));
}

fn fish_axes(i: u32) -> mat3x3f {
    let v = f.school_motion[i].xyz;
    let back = normalize(-v + vec3f(.00011, .0, .00007));
    let right = normalize(vec3f(back.z, 0., -back.x));
    return mat3x3f(right, cross(back, right), back);
}

fn plant_rotation(instance: u32) -> mat3x3f {
    let a = f32(instance) * 2.399963;
    return mat3x3f(vec3f(cos(a),0.,sin(a)), vec3f(0.,1.,0.), vec3f(-sin(a),0.,cos(a)));
}

fn deform(v: Vertex, instance: u32) -> vec3f {
    var p = v.p;
    let t = f.eye_time.w;
    let weight = v.data.y;
    let id = v.data.w;
    if (id > FISH) {
        let pose = plants[instance];
        let fade = 1. - smoothstep(42., 67., distance(f.eye_time.xyz, pose.xyz));
        let phase = .21 * pose.x + .39 * pose.z + 1.56 * t;
        let delta = pose.xyz - f.hero.xyz;
        let spread = exp(-.46 * dot(delta, delta));
        p = plant_rotation(instance) * p;
        p += weight * vec3f(.16 * sin(phase), 0., .14 * cos(phase * 1.41));
        p += spread * vec3f(delta.x, -.33, delta.z) * (.26 + .67 * weight);
        return pose.xyz + p * (pose.w * fade);
    }
    if (id == 1 && weight < 0) {
        let q = (abs(p.x) - .138) / .06;
        p.y = mix(p.y, .061 + (p.y - .061) * .06 + .009 * q * q, blink(t));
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
    if (id == LEVIATHAN) {
        let undulation = sin(t * 1.13 - .46 * p.z);
        p.x += max(weight, 0.) * 1.81 * undulation;
        p.y += max(-weight, 0.) * .88 * sin(t * .81 - .20 * p.z);
        p.y += .22 * sin(t - .46 * p.z);
    } else if (id == WHALE) {
        let tail = max(weight, 0.) * .82 * sin(1.42*t - .51*p.z);
        let fins = max(-weight, 0.) * .29 * sin(1.42*t + 1.6);
        p.y += tail + fins;
    } else if (weight > 0) {
        if (id == 0) {
            p.x += weight * 0.125 * sin(p.z * 1.15 + p.y * 0.69 + t * 1.4);
            p.z += weight * 0.072 * sin(p.x + t * 1.72);
        } else if (id < 3) {
            p.y += weight * 0.105 * sin(p.z * 5.2 - t * 3.8);
            p.x += weight * 0.069 * cos(p.z * 4.0 - t * 2.45);
        } else if (id == 3) {
            p.y += weight * 0.145 * sin(p.z * 6.1 - t * 4.9);
        } else if (id < 22) {
            p.x += weight * 0.14 * sin(v.p.y * 2.6 + t * 1.5 + id);
            p.z += weight * 0.11 * cos(v.p.y * 3.4 + t * 1.3 + id);
        } else {
            p.x += weight * 0.14 * sin(p.z * 4.0 + t * 10.1 + id);
        }
    }
    if (id == 1) {
        let kick = smoothstep(.5, 3.2, f.state.w);
        let leg = smoothstep(.54, .77, -p.y) * (1. - smoothstep(.21, .29, p.z));
        p.z += sign(p.x) * leg * kick * .094 * sin(7.7*t);
        p.x += .048 * sin(t * 2.46) * smoothstep(.48, .85, p.y);
        let hem = smoothstep(.41, .615, -p.y) * (1. - smoothstep(.625, .67, -p.y));
        p.y += .012 * hem * sin(t * 4.1 + p.x * 11. + p.z * 8.);
    }
    if (id == 0 && v.data.x == 10) {
        let delta = p - f.hero.xyz;
        let flow = exp(-1.3 * dot(delta, delta));
        p += flow * vec3f(delta.x, -.18, delta.z) * (.11 + f.state.w * .034);
    }
    if (id >= 4 && id < 22) {
        let breath = sin(t * 2.1 + id);
        p *= vec3f(1.0 - breath * 0.059, 1.0 + breath * 0.09, 1.0 - breath * 0.059);
    }
    return (f.model[u32(id)] * vec4f(p, 1)).xyz;
}

@vertex
fn vs_shadow(v: Vertex, @builtin(instance_index) instance: u32) -> @builtin(position) vec4f {
    if (v.data.x >= 11) {
        return vec4f(0, 0, 2, 1);
    }
    return f.light_clip * vec4f(deform(v, instance), 1);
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
        if (f.hero.w < 1.5 || f.hero.w > 3.5) {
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
    } else if (kind == 19) {
        let age = 1. - f.pulse.w;
        let radius = sqrt(age) * (.28 + 1.7 * fract(seed * .78329));
        let height = 2. * fract(seed * .6180339) - 1.;
        let angle = seed * 1.715036 + age * 1.4 + sin(seed * 4.12);
        let axis = vec2f(cos(angle), sin(angle)) * sqrt(max(0., 1. - height * height));
        let origin = mix(f.star.xyz, f.pulse.xyz, age);
        p = origin + radius * vec3f(axis.x, height, axis.y) + vec3f(0, age * age, 0);
        size = (.013 + .072 * fract(seed * .3091)) * f.pulse.w;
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
        size = .19 * sin(3.14159 * age) * smoothstep(131., 164., length(delta));
    } else if (kind == 18) {
        let pose = swarm[u32(seed)];
        let tangent = vec3f(cos(pose.w), .075 * cos(seed + t), sin(pose.w));
        let tail = .12 * sin(seed + t * 9.65);
        size *= .68 + .60 * fract(seed * .754877);
        return pose.xyz + size * (v.uv.x * tangent * 1.82 + f.up.xyz * (v.uv.y * .38 + tail * v.uv.x));
    }
    return p + size * (v.uv.x * f.right.xyz + v.uv.y * f.up.xyz);
}

@vertex
fn vs_main(v: Vertex, @builtin(instance_index) instance: u32) -> Surface {
    var out: Surface;
    out.uv = v.uv;
    out.data = v.data;
    out.tint = v.tint;
    if (v.data.x == 11) {
        out.clip = vec4f(v.uv, 1, 1);
        return out;
    }
    if (v.data.x == 20) {
        let resolution = vec2f(f.right.w, f.up.w);
        let scale = min(resolution.x / 1280., resolution.y / 720.);
        let pixel = (v.p.xy - vec2f(640, 720)) * scale + resolution * vec2f(.5, 1);
        out.clip = vec4f(pixel / resolution * vec2f(2, -2) + vec2f(-1, 1), 0, 1);
        if (f.state.z == 0 || (v.data.y != 0 && v.data.y != f.state.z)) {
            out.clip.z = 2;
        }
        return out;
    }
    if (v.data.x >= 12) {
        if (f.state.x > 0.) {
            out.clip = vec4f(0, 0, 2, 1);
            return out;
        }
        out.p = sprite(v);
    } else {
        // Hide the swimmer when a wall moves the camera inside her hat.
        if (v.data.w >= 1. && v.data.w <= 2. && distance(f.hero.xyz, f.eye_time.xyz) < .96) {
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
            out.n = normalize((f.model[u32(v.data.w)] * vec4f(v.n, 0)).xyz);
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
        let tint = mix(vec3f(.35,.68,1.), vec3f(1.,.88,.60), wave);
        return vec4f(tint * 2.9, halo * (wave * .92 + .28) * smoothstep(.7, 2.4, d) * exp(-.040*d));
    }
    if (k == 21) {
        let color = mix(vec3f(2.2,.35,.72), vec3f(6.,3.45,.62), wave);
        return vec4f(color, halo * .76 * f.goal.w);
    }
    if (k == 19) {
        let sparkle = exp(-90. * abs(v.uv.x * v.uv.y)) * max(0., 1. - r);
        let alpha = (halo + sparkle) * (.35 + .62 * wave) * f.pulse.w;
        return vec4f(5.2, 2.46, .74, min(1., alpha));
    }
    if (k == 31) {
        let foam = mix(vec3f(.22, 1.91, 2.16), vec3f(1.38, 2.35, 2.69), wave);
        let fade = smoothstep(.49, 3.6, d) * (1. - smoothstep(19., 47., d));
        return vec4f(foam, halo * fade);
    }
    if (k == 18) {
        let flicker = .45 + .40 * sin(v.data.z * .37 + t * 3.1);
        let palette = mix(vec3f(.16,.88,1.74), vec3f(1.13,1.,.55), .25 + .22 * cos(floor(v.data.z/1024.)));
        let c = palette * flicker;
        return vec4f(c, (1. - smoothstep(.46, 1., r)) * smoothstep(1.6, 4.6, d) * .71);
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

const SUN = vec3f(.353, .842, -.408);

fn visibility(p: vec3f, n: vec3f) -> f32 {
    let l = f.light_clip * vec4f(p + n * .013, 1.);
    let uv = l.xy * vec2f(.5, -.5) + .5;
    let edge = 1. - smoothstep(.90, .998, max(abs(l.x), abs(l.y)));
    var light = 0.;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            light += textureSampleCompareLevel(shadow_map, compare, uv + vec2f(f32(x), f32(y)) / 2048., l.z - 0.00028);
        }
    }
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
    let towards_light = pow(max(dot(dir, SUN), 0.), 10.);
    let sky = smoothstep(-.30, .86, dir.y);
    let water = mix(vec3f(.002, .018, .112), vec3f(.022, .36, .86), sky);
    return (water + vec3f(.19, .74, .94) * towards_light) * water_light();
}

fn ocean(color: vec3f, dir: vec3f, d: f32) -> vec3f {
    let extinction = vec3f(.033, .023, .017) * max(d - 3., 0.) + .000087 * d * d;
    let trans = exp(-extinction);
    let horizon = exp(-abs(dir.y + .05) * 4.);
    let veil = deep_color(dir) + water_light() * vec3f(.008, .067, .163) * horizon * smoothstep(9., 53., d);
    return mix(color * trans + veil * (1. - trans), deep_color(dir), smoothstep(126., 219., d));
}

fn shade(v: Surface, view: vec3f, dist: f32) -> vec4f {
    let id = round(v.data.w);
    let material = round(v.data.x);
    let p = v.p;
    let t = f.eye_time.w;
    var albedo = pow(max(v.tint.rgb,vec3f(0)),vec3f(2.2));
    var n = normalize(v.n);
    let dx = dpdx(p);
    let dy = dpdy(p);
    if (dot(n,view)<0.) {
        n = -n;
    }
    var grain = 0.;
    if (material == 4) {
        let yarn = textureSample(knit,linear_filter,v.uv).rgb;
        grain = yarn.g;
        albedo *= pow(yarn, vec3f(1.45)) * vec3f(1.08, .35, .50);
    } else if (material == 8) {
        let proj = p*.32;
        var weights = n*n;
        weights *= weights;
        weights /= max(.001, dot(weights,vec3f(1)));
        let a = textureSample(basalt,linear_filter,proj.zy).rgb;
        let b = textureSample(basalt,linear_filter,proj.xz).rgb;
        let c = textureSample(basalt,linear_filter,proj.xy).rgb;
        let stone = a * weights.x + b * weights.y + c * weights.z;
        grain = stone.g;
        albedo *= pow(stone, vec3f(1.3)) * vec3f(.44,.55,.64);
    } else if (material == 9) {
        let beach = textureSample(sand,linear_filter,p.xz*.38).rgb;
        albedo *= beach;
        grain = beach.g;
    }
    let h = vec2f(dpdx(grain), dpdy(grain));
    let strength = select(1.1, 2.4, material == 4);
    let perturb = normalize(dx + vec3f(.0000001)) * h.x + normalize(dy + vec3f(.0000001)) * h.y;
    n = normalize(n - perturb * strength);

    let hero = id > 0 && id < 4;
    let shadow = visibility(p,n);
    let light = max(0., dot(n,SUN));
    let rim = pow(1.-clamp(dot(n,view), 0., 1.), 3.);
    let key = normalize(vec3f(.65, .71, .21));
    let face = max(0., dot(n, key) * .88 + .12);
    let mask = caustic(p.xz - p.y * SUN.xz / SUN.y, t * .5);
    let ambient = mix(vec3f(.019,.018,.065), vec3f(.082,.20,.43), n.y*.5+.5);
    let direct = vec3f(.37, .88, 1.76) * shadow * light;
    var irradiance = ambient + direct * (.69 + mask*2.35);
    if (hero) {
        let reflected = vec3f(.20, .061, .105) * pow(max(0., -n.y), 2.);
        let fill = vec3f(.124,.087,.13) + ambient * .56 + reflected;
        irradiance = fill + vec3f(.80,.68,.59) * face * (.51 + .49*shadow);
        irradiance += vec3f(.80,1.33,2.1) * light * shadow * (.82 + .52*mask);
    }
    let delta = f.star.xyz - p;
    let falloff = (.141 + f.star.w * .34) / (.15 + dot(delta,delta));
    let lamp = vec3f(1.76,.74,.31)*falloff;
    irradiance += lamp * (.085 + max(0.,dot(normalize(delta),n)));
    let beacon = vec3f(3.,5.,-36.) - p;
    let warmth = f.goal.w * 25. / (2. + dot(beacon, beacon));
    irradiance += vec3f(1.6,.57,.23) * warmth * (.17 + max(0.,dot(n,normalize(beacon))));
    let gloss = max(0., dot(reflect(-key,n),view));
    let gleam = pow(max(0., dot(reflect(-SUN,n),view)),68.);
    var lit = albedo * irradiance;
    var alpha = v.tint.a;
    lit += vec3f(.068,.225,.69) * rim * (.16 + 1.45 * light * shadow);
    if (hero) {
        lit += vec3f(.88,.39,.39) * rim * (.12 + 1.45 * face);
    }
    lit += (0.25 * gleam * shadow + .055*pow(gloss, 16.)) * vec3f(.6,.9,1.);
    if (id == FISH) {
        let glint = pow(max(0., dot(n, normalize(view + SUN))), 28.);
        lit += .25 * albedo + (.26 + .72 * mask) * rim * vec3f(.21,.79,.91);
        lit += vec3f(1.28,1.53,1.72) * glint;
    }
    if (id == WHALE) {
        let under_light = .14 + .25 * max(0., -n.y);
        lit += albedo * vec3f(.33, .71, 1.) * under_light;
    }
    if (hero && material == 0) {
        // Warm light leaking through the thin gills and soft cheek edges.
        let wrap = pow(clamp(.62 + .38 * dot(-n,SUN), 0., 1.), 3.);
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
        if (id==2) {
            lit += vec3f(1.9,.45,.2) * (1.+3.*f.pulse.w);
        }
    }
    if (material == 4) {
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
    if (material == 6) {
        let pulse = .5 + .5*sin(id+t*2.1);
        let glow = v.data.z * (.58+.36*pulse);
        let jelly = vec3f(1.28, .51, 1.26);
        lit = albedo * (glow * jelly + rim * 1.35 + .10) + vec3f(.47,.33,1.1) * rim;
        if (id >= 4 && id < 7 && f.linked[u32(id)-4u] > 0.) {
            lit = mix(lit, vec3f(2.1,.64,.19)*glow, .34);
        }
        let vein = .5 + .5 * pow(clamp(1. - abs(sin(29. * v.uv.x + 5. * v.uv.y)), 0., 1.), 4.);
        lit += vec3f(.51,.21,.23) * vein * glow * .32;
        alpha = min(.91, alpha*.82 + .25*rim) * smoothstep(.55, 2.6, dist);
    }
    if (material == 9) {
        lit *= .73;
        let under = p.xz - f.hero.xz;
        lit *= 1. - .43*exp(-2.2*dot(under,under));
    }
    if (material==10) {
        lit += albedo * (.24 + .7*rim);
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
    if (id == 1 && v.data.y < 0.) {
        let eyelid = smoothstep(.50, .92, blink(t));
        lit = mix(lit, vec3f(.06, .018, .05), eyelid);
    }
    let ring = abs(distance(f.pulse.xyz,p) - 7.*(1.-f.pulse.w));
    lit += vec3f(6.,2.55,.65) * exp(-ring*18.)*f.pulse.w;
    if (f.state.x == 1) {
        return vec4f(n * .5 + .5, alpha);
    }
    if (f.state.x == 2) {
        return vec4f(albedo, alpha);
    }
    if (f.state.x == 3) {
        return vec4f(vec3f(shadow), alpha);
    }
    return vec4f(ocean(lit,-view,dist),alpha);
}

@fragment
fn fs_main(v: Surface) -> @location(0) vec4f {
    if (v.data.x==20) {
        return vec4f(pow(v.tint.rgb, vec3f(2.2)),v.tint.a);
    }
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
            let rays = pow(max(dot(direction, SUN), 0.), 3.);
            let spikes = noise2(bent * vec2f(.7, 1.41) + shift);
            let ripples = .035 + .51 * caustics * dapple * spikes;
            sky += water_light() * vec3f(.47, 1.25, 1.75) * ripples * smoothstep(.24, .81, direction.y) * (.25 + rays);
        }
        return vec4f(sky, 1.);
    }
    let d = distance(f.eye_time.xyz,v.p);
    if (v.data.x>=12) {
        return plankton(v,d);
    }
    return shade(v,normalize(f.eye_time.xyz-v.p),d);
}

// Only the closest cells need a fragment kill. Keep the opaque terrain,
// actors and schools eligible for early depth rejection.
@fragment
fn fs_nearby(v: Surface) -> @location(0) vec4f {
    let d = distance(f.eye_time.xyz,v.p);
    // Part the nearest leaves and hanging petals along the shoulder camera.
    if (v.data.x == 10. || v.data.w > FISH) {
        let ray = f.hero.xyz - f.eye_time.xyz;
        let u = clamp(dot(v.p - f.eye_time.xyz, ray) / max(.01, dot(ray, ray)), 0., 1.);
        let offset = length(v.p - f.eye_time.xyz - u * ray);
        let cut = 1. - smoothstep(.6, 1.15, offset);
        let fade = (1. - smoothstep(.71, 1., u)) * cut;
        if (d < .32 || fade > hash12(floor(v.clip.xy))) {
            discard;
        }
    }
    return shade(v,normalize(f.eye_time.xyz-v.p),d);
}
