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

// The first eight schools live in the lagoon. Other ribbons cross gates,
// swim over the decks and spiral down through two levels of the blue hole.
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
        case 8u: {
            return Route(vec3f(-35.00, 7.00, -42.00), vec3f(10.00, 3.80, 5.10), 0.24, 1.10, 3.70, 1.15);
        }
        case 9u: {
            return Route(vec3f(-68.00, 1.00, -73.00), vec3f(6.00, 6.10, 10.50), -0.29, 1.50, 4.80, 1.30);
        }
        case 10u: {
            return Route(vec3f(39.00, 6.00, -29.00), vec3f(12.00, 2.40, 8.00), -0.25, 4.80, 4.20, 1.12);
        }
        case 11u: {
            return Route(vec3f(74.00, 4.00, -47.00), vec3f(6.10, 2.80, 8.20), 0.39, 1.70, 5.30, 0.96);
        }
        case 12u: {
            return Route(vec3f(98.00, -3.00, -9.00), vec3f(16.00, 5.90, 10.10), 0.19, 2.40, 3.80, 1.80);
        }
        case 13u: {
            return Route(vec3f(124.00, 7.00, -56.00), vec3f(8.00, 7.30, 9.00), -0.21, 3.40, 4.80, 1.90);
        }
        case 14u: {
            return Route(vec3f(78.00, -9.00, -114.00), vec3f(21.00, 6.10, 4.40), -0.17, 1.10, 4.50, 1.39);
        }
        case 15u: {
            return Route(vec3f(65.00, 0.00, -134.00), vec3f(6.00, 5.90, 10.10), 0.27, 2.50, 5.70, 1.22);
        }
        case 16u: {
            return Route(vec3f(-1.00, -14.00, -141.00), vec3f(16.00, 6.60, 22.00), 0.15, 1.90, 5.20, 2.20);
        }
        case 17u: {
            return Route(vec3f(1.00, -41.00, -148.00), vec3f(21.00, 11.00, 15.00), -0.18, 5.40, 5.90, 1.93);
        }
        case 18u: {
            return Route(vec3f(-56.00, 6.00, -125.00), vec3f(11.00, 3.60, 9.00), 0.26, 2.00, 4.60, 1.65);
        }
        case 19u: {
            return Route(vec3f(-101.00, -8.00, -143.00), vec3f(10.00, 5.00, 7.00), 0.31, 4.80, 5.40, 1.67);
        }
        case 20u: {
            return Route(vec3f(-116.00, -3.00, -80.00), vec3f(14.00, 2.30, 15.00), -0.14, 3.00, 3.80, 1.41);
        }
        case 21u: {
            return Route(vec3f(-87.00, 9.00, -20.00), vec3f(12.00, 4.00, 12.00), 0.18, 4.00, 4.50, 1.30);
        }
        case 22u: {
            return Route(vec3f(-36.00, 2.00, 15.00), vec3f(12.00, 2.00, 13.00), 0.22, 1.27, 3.70, 1.33);
        }
        case 23u: {
            return Route(vec3f(8.00, 6.00, 64.00), vec3f(9.00, 5.00, 12.00), -0.29, 3.37, 5.70, 1.29);
        }
        case 24u: {
            return Route(vec3f(54.00, 1.00, 25.00), vec3f(11.00, 4.00, 12.00), 0.26, 1.68, 3.40, 1.28);
        }
        case 25u: {
            return Route(vec3f(119.00, -4.00, -123.00), vec3f(11.00, 6.00, 14.00), -0.27, 2.52, 5.11, 1.61);
        }
        case 26u: {
            return Route(vec3f(74.00, -6.00, -180.00), vec3f(16.00, 5.00, 11.00), 0.27, 0.15, 4.13, 1.22);
        }
        case 27u: {
            return Route(vec3f(-2.00, 5.00, -218.00), vec3f(16.00, 7.00, 13.00), -0.25, 4.10, 5.40, 1.77);
        }
        case 28u: {
            return Route(vec3f(-61.00, 1.00, -197.00), vec3f(17.00, 5.00, 11.00), 0.23, 1.50, 4.10, 1.17);
        }
        case 29u: {
            return Route(vec3f(-53.00, -7.00, 42.00), vec3f(12.00, 3.00, 10.00), 0.26, 3.91, 5.00, 1.11);
        }
        case 30u: {
            return Route(vec3f(23.00, 3.00, -80.00), vec3f(17.00, 7.00, 14.00), 0.18, 3.40, 4.10, 1.81);
        }
        case 31u: {
            return Route(vec3f(-3.00, 5.00, -64.00), vec3f(10.00, 6.00, 7.00), -0.31, 1.10, 5.10, 1.12);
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
