// Only the stable prefix of the graphics uniforms is shared with this pass.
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
}

@group(0) @binding(0) var<uniform> f: Frame;
@group(0) @binding(1) var<storage, read_write> poses: array<vec4f>;

struct Route {
    center: vec3f,
    radii: vec3f,
    speed: f32,
    start: f32,
    span: f32,
    width: f32,
}

// Alternate high ribbons crossing the valley with tight vortices above
// the two reef walls. The first stretch of the grotto stays clear.
fn route_for(school: u32) -> Route {
    switch school {
        case 0u: {
            return Route(vec3f( 0.0, 3.8, -15.1), vec3f(6.6, 1.1, 2.8),  0.30, 2.6, 3.9, 0.83);
        }
        case 1u: {
            return Route(vec3f(-5.3, 1.8, -18.7), vec3f(2.4, 1.9, 3.2), -0.46, 1.8, 5.2, 0.91);
        }
        case 2u: {
            return Route(vec3f( 2.1, 0.0, -21.4), vec3f(5.1, 1.1, 2.7), -0.33, 3.7, 3.8, 0.87);
        }
        case 3u: {
            return Route(vec3f( 5.3, 2.7, -23.6), vec3f(2.7, 2.4, 3.3),  0.44, 5.5, 5.5, 0.98);
        }
        case 4u: {
            return Route(vec3f(-1.3, 4.0, -26.4), vec3f(7.1, 1.4, 3.3), -0.26, 0.1, 4.3, 0.95);
        }
        case 5u: {
            return Route(vec3f(-4.3, -1.7, -29.8), vec3f(3.2, 1.8, 3.0),  0.39, 2.0, 5.1, 0.89);
        }
        case 6u: {
            return Route(vec3f( 0.3, -2.2, -32.4), vec3f(7.3, 1.0, 2.3),  0.27, 4.2, 3.5, 1.07);
        }
        default: {
            return Route(vec3f( 4.8, 1.6, -33.2), vec3f(2.6, 2.6, 2.8), -0.48, 0.6, 5.4, 0.93);
        }
    }
}

const tau = 6.28318530718;

// Quasi-uniform coordinates on a disc. Every fish keeps its own place
// inside the school as the cross section rolls along the curve.
fn lane(id: u32) -> vec3f {
    let n = f32(id) + 0.5;
    return fract(n * vec3f(0.75487766, 0.56984029, 0.43857902));
}

fn formation(id: u32, route: Route, vortex: bool, time: f32) -> vec3f {
    let r = lane(id);
    let along = (f32(id % 1024u) + r.x) / 1024.0;
    let beat = time * 2.35 + tau * r.z;
    let a = route.start + time * route.speed + route.span * (along - 0.5);
    let wave = 2.0 * a + 0.41 * time + route.start;

    // Ribbons cross in an S when seen from above. Vortices wrap around
    // an open core and climb through a larger range of depths.
    let z_phase = select(2.0 * a - 0.25 * tau, a, vortex);
    let y_phase = select(wave, a + 0.38 * time, vortex);
    let basis = vec3f(sin(a), sin(y_phase), cos(z_phase));
    var p = route.center + route.radii * basis;
    let bend = select(2.0, 1.0, vortex);
    let side = normalize(vec2f(route.radii.z * bend * sin(z_phase), route.radii.x * cos(a)));
    let angle = tau * r.x + 0.6 * time + 1.4 * a;
    let taper = 0.22 + 0.78 * sin(3.14159265 * along);
    let radius = sqrt(r.y) * route.width * taper * (1.0 + 0.21 * sin(wave));
    let offset = radius * cos(angle) + 0.055 * sin(beat);
    p += vec3f(side.x * offset, radius * sin(angle) + 0.06 * cos(beat), side.y * offset);
    return p;
}

fn avoid(p: vec3f, pulse: f32) -> vec3f {
    let delta = p - f.hero.xyz;
    let d = length(delta);
    let push = 2.35 * (1.0 - smoothstep(0.0, 3.55, d));
    let split = delta * (push / max(d, 0.001));

    // The leading edge follows the seven-metre wave visible in the reef.
    // The wider trailing edge lets the shoal close behind the pulse.
    let radial = p - f.pulse.xyz;
    let distance = length(radial);
    let front = 7.0 * (1.0 - pulse) - distance;
    let wake = smoothstep(-0.9, 0.55, front) * (1.0 - smoothstep(0.55, 3.5, front));
    let scatter = 1.6 * wake * smoothstep(0.0, 0.28, pulse);
    return p + split + radial * (scatter / max(distance, 0.001));
}

@compute @workgroup_size(64)
fn simulate(@builtin(global_invocation_id) index: vec3u) {
    let id = index.x;
    let school = id / 1024u;
    let route = route_for(school);
    let vortex = (school & 1u) != 0u;
    let t = f.eye_time.w;
    let p = avoid(formation(id, route, vortex, t), f.pulse.w);

    // Evaluate the path a little ahead to turn into bends and disturbances.
    // No previous-frame state is read, so seeking to any tick is exact.
    let dt = 0.10;
    let future = formation(id, route, vortex, t + dt);
    let ahead = avoid(future, max(0.0, f.pulse.w - 0.5 * dt));
    let v = ahead.xz - p.xz;
    poses[id] = vec4f(p, atan2(v.y, v.x));
}
