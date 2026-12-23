@group(0) @binding(12) var water_rays: texture_2d<f32>;

const RAY_LENGTH = 36.;
const RAY_STEPS = 22;
const JITTER_LO = .13;
const JITTER_HI = .87;

@vertex
fn vs_post(@builtin(vertex_index) idx: u32) -> @builtin(position) vec4f {
    return vec4f(f32(idx & 1u) * 4. - 1., f32(idx & 2u) * 2. - 1., 0., 1.);
}

fn radiance(color: vec3f) -> vec3f {
    // Smooth highlights leave colour in the luminous pearls and stars.
    let x = max(color,vec3f(0.));
    return clamp((x * (2.51 * x + .03)) / (x * (2.43 * x + .59) + .14), vec3f(0), vec3f(1));
}

fn view_depth(uv: vec2f) -> f32 {
    let dim = vec2i(textureDimensions(depth_tex));
    let coord = clamp(vec2i(uv*vec2f(dim)),vec2i(0),dim-1);
    let z = textureLoad(depth_tex, coord, 0);
    return 0.055 / max(0.00017, 1. - z * (1.-.055/320.));
}

// Two contact distances in each of the eight compass directions. Keeping
// the directions explicit lets the GPU issue independent depth reads.
fn contact_pair(uv: vec2f, offset: vec2f, depth: f32) -> f32 {
    let a = depth - view_depth(uv + offset);
    let b = depth - view_depth(uv + offset * .37);
    let far = smoothstep(.022, .12, a) * (1. - smoothstep(.20, .77, a));
    let near = smoothstep(.011, .045, b) * (1. - smoothstep(.06, .27, b));
    return far + near;
}

fn contact_light(uv: vec2f, pixel: vec2f, depth: f32, height: f32) -> f32 {
    // The open-water backdrop is drawn at the far clip plane (320 m).
    if (depth > 319.9) {
        return 1.;
    }
    let radius = clamp(height * .079 / depth, 2.5, 32.);
    let x = vec2f(pixel.x * radius, 0.);
    let y = vec2f(0., pixel.y * radius);
    let diagonal = pixel * .707106781 * radius;
    let other = vec2f(-diagonal.x, diagonal.y);
    let occ = contact_pair(uv, x, depth)
            + contact_pair(uv, diagonal, depth)
            + contact_pair(uv, y, depth)
            + contact_pair(uv, other, depth)
            + contact_pair(uv, -x, depth)
            + contact_pair(uv, -diagonal, depth)
            + contact_pair(uv, -y, depth)
            + contact_pair(uv, -other, depth);
    return 1. - .061 * occ;
}

// The eight bilinear samples on a .68 px ring cover a 3x3 neighbourhood.
// Each side texel contributes to two diagonal reads and each corner to one.
// Match both weights with four filtered reads and the existing centre.
fn edge_color(uv: vec2f, pixel: vec2f, center: vec3f) -> vec3f {
    const r = .68;
    const d = r * .707106781;
    const side = (r + 2. * d * (1. - d)) / 8.;
    const corner = d * d / 8.;
    const shift = 2. * corner / (side + 2. * corner);
    const weight = 4. * corner / (shift * shift);
    let a = pixel * shift;
    let b = vec2f(a.x, -a.y);
    let taps = textureSampleLevel(hdr, linear_filter, uv + a, 0).rgb
             + textureSampleLevel(hdr, linear_filter, uv - a, 0).rgb
             + textureSampleLevel(hdr, linear_filter, uv + b, 0).rgb
             + textureSampleLevel(hdr, linear_filter, uv - b, 0).rgb;
    let mean = mix(center, taps * .25, weight);
    let contrast = smoothstep(.035, .38, length(mean - center));
    return mix(center, mean, .22 * contrast);
}

// Fixed lens positions in polar coordinates: angle i * 2.399963,
// radius sqrt((i + .5) / 16). Only the circle of confusion varies per pixel.
const LENS_DISK = array<vec2f, 16>(
    vec2f( .176776692,  .000000000),
    vec2f(-.225772128,  .206825912),
    vec2f( .034557797, -.393771201),
    vec2f( .284571588,  .371172488),
    vec2f(-.522223294, -.092373237),
    vec2f( .494695038, -.314685285),
    vec2f(-.165464714,  .615525305),
    vec2f(-.315563172, -.607593596),
    vec2f( .684642792,  .250028431),
    vec2f(-.712255359,  .294010699),
    vec2f( .343352795, -.733729422),
    vec2f( .253733546,  .808930933),
    vec2f(-.764747620, -.443182856),
    vec2f( .897133231, -.197235793),
    vec2f(-.547502637,  .778775275),
    vec2f(-.126492023, -.976089001)
);

// Sample the presence of light along the camera ray, in world space.
// A small dither avoids visible terraces when the beam crosses geometry.
fn shafts(direction: vec3f, distance_to_surface: f32, jitter: f32) -> f32 {
    let span = min(RAY_LENGTH, distance_to_surface);
    let t = f.eye_time.w;
    var sum = 0.;
    let phase = .11 + 1.08 * pow(max(dot(direction,f.sky.source.xyz),0.),3.);
    for (var i = 0; i < RAY_STEPS; i++) {
        let d = span * (f32(i) + .46 + .08 * jitter) / f32(RAY_STEPS);
        let p = f.eye_time.xyz + d*direction;
        let plane = p.xz - p.y * f.sky.source.xz / f.sky.source.y;
        let pattern = noise2(plane * vec2f(1.34,.32) + vec2f(.065,-.074)*t);
        let band = smoothstep(.58,.91,pattern);
        let l = f.light_clip * vec4f(p,1.);
        let uv = l.xy * vec2f(.5,-.5)+.5;
        let shadow = textureSampleCompareLevel(shadow_map,compare,uv,l.z-.001);
        let edge = 1. - smoothstep(.82, .995, max(abs(l.x), abs(l.y)));
        let visible = mix(1., shadow, edge);
        sum += visible * (.05 + 3.21*band*band) * exp(-.046*d);
    }
    return sum * span * .0037 * phase;
}

// The narrow gold column only appears in the finale. Keep its fine dither
// at display resolution, independent of the much wider blue shafts.
fn beacon_light(direction: vec3f, depth: f32, jitter: f32) -> vec3f {
    let span = min(RAY_LENGTH, depth);
    var column = 0.;
    for (var i = 0; i < RAY_STEPS; i++) {
        let d = span * (f32(i) + .46 + .08 * jitter) / f32(RAY_STEPS);
        let beam = f.eye_time.xyz + d * direction - vec3f(3., 5., -36.);
        let width = .065 + .027 * max(0., beam.y);
        column += exp(-dot(beam.xz, beam.xz) / width) * smoothstep(-.4, .15, beam.y);
    }
    return vec3f(1.21, .47, .11) * (column * span / f32(RAY_STEPS)) * f.goal.w;
}

fn camera_ray(uv: vec2f, size: vec2f) -> vec3f {
    let ndc = uv * vec2f(2, -2) + vec2f(-1, 1);
    let offset = ndc.x * f.right.xyz * size.x / size.y + ndc.y * f.up.xyz;
    return normalize(f.forward.xyz + f.forward.w * offset);
}

// Each ray starts at an actual pixel centre. The last row/column also
// lands on a valid sample when either framebuffer dimension is odd.
@fragment
fn fs_shafts(@builtin(position) p: vec4f) -> @location(0) vec4f {
    if (f.atlas.x > 0. || f.state.x > 0.) {
        return vec4f(0.);
    }
    let size = vec2f(textureDimensions(depth_tex));
    let point = (p.xy - .5) * f.accents.w + .5;
    let uv = point * (1. / size);
    let depth = min(RAY_LENGTH, view_depth(uv));
    let dir = camera_ray(uv, size);
    if (f.accents.w == 1.) {
        return vec4f(shafts(dir, depth, hash12(point)), 0., 0., depth);
    }
    // Two nearby integration phases let the final pass reproduce the
    // original per-pixel dither instead of magnifying coarse noise.
    let low = shafts(dir, depth, JITTER_LO);
    let high = shafts(dir, depth, JITTER_HI);
    return vec4f(low, high, 0., depth);
}

fn water_scattering(p: vec2f, depth: f32, jitter: f32, size: vec2f) -> f32 {
    if (f.atlas.x > 0.) {
        return 0.;
    }
    if (f.accents.w == 1.) {
        return textureLoad(water_rays, vec2i(p), 0).x;
    }
    let at = (p - .5) / f.accents.w;
    let lo = vec2i(at);
    let hi = min(lo + 1, vec2i(textureDimensions(water_rays)) - 1);
    let a = textureLoad(water_rays, lo, 0);
    let b = textureLoad(water_rays, vec2i(hi.x, lo.y), 0);
    let c = textureLoad(water_rays, vec2i(lo.x, hi.y), 0);
    let d = textureLoad(water_rays, hi, 0);
    let fxy = fract(at);
    let weights = vec4f(1. - fxy.x, fxy.x, 1. - fxy.x, fxy.x)
                * vec4f(1. - fxy.y, 1. - fxy.y, fxy.y, fxy.y);
    let span = min(RAY_LENGTH, depth);
    let gap = (vec4f(a.w, b.w, c.w, d.w) - span) / max(.04, .02 * span);
    let w = weights * max(vec4f(0.), 1. - gap * gap);
    let total = dot(w, vec4f(1.));
    if (total < .001) {
        // A thin foreground object can fall entirely between the four
        // neighbours. Integrate its own ray instead of leaking sky light.
        return shafts(camera_ray(p / size, size), span, jitter);
    }
    let pair = (a.xy * w.x + b.xy * w.y + c.xy * w.z + d.xy * w.w) / total;
    let phase = (jitter - JITTER_LO) / (JITTER_HI - JITTER_LO);
    return max(0., mix(pair.x, pair.y, phase));
}

@fragment
fn fs_post(@builtin(position) p: vec4f) -> @location(0) vec4f {
    let size = vec2f(textureDimensions(hdr));
    let pixel = 1./size;
    var uv = pixel*p.xy;
    var glass = vec2f(2.);
    if (f.lens.z > 0.) {
        glass = (uv - f.lens.xy) * vec2f(size.x / size.y, 1.) / f.lens.z;
        // Return to the unwarped image exactly at the inner gold rim.
        let zoom = .22 * (1. - smoothstep(.49, 1., length(glass)));
        uv = mix(uv, f.lens.xy, zoom);
    }
    let center = textureSampleLevel(hdr,linear_filter,uv,0).rgb;
    let depth = view_depth(uv);
    if (f.state.x == 4) {
        return vec4f(vec3f(1.-exp(-depth*.06)),1.);
    }
    if (f.state.x > 0) {
        return vec4f(pow(max(center,vec3f(0)),vec3f(1./2.2)),1.);
    }
    let contact = contact_light(uv, pixel, depth, size.y);
    var albedo = edge_color(uv, pixel, center) * contact;
    // Focus on the companion and the witch in the grotto. The lens opens
    // out smoothly as the camera moves into the valley.
    let focus = distance(f.hero.xyz, f.eye_time.xyz);
    // A translucent bell has no depth of its own. Inside the lens keep
    // the animal sharp even when the depth sample belongs to the far reef.
    let sharp = f.lens.z > 0. && dot(glass, glass) < 1.;
    let coc = select(clamp(abs(1. - focus/depth) - .18, 0., 1.), 0., sharp);
    let aperture = mix(.0054, .00093, f.linked.w) * size.y;
    let in_world = smoothstep(.061, .12, uv.y) * (1. - smoothstep(.775, .845, uv.y));
    let caption_weight = select(1., in_world * (1. - f.atlas.x), f.state.z > 0.);
    if (caption_weight > 0. && coc * aperture > .61) {
        var blurred = vec3f(0.);
        var total = 0.;
        for (var i = 0; i < 16; i++) {
            let point = uv + pixel * LENS_DISK[i] * coc * aperture;
            let c = textureSampleLevel(hdr, linear_filter, point, 0).rgb;
            let w = .82 + min(1.2, max(c.r, max(c.g, c.b)));
            blurred += c * w;
            total += w;
        }
        albedo = mix(albedo, blurred / total, .93 * caption_weight * smoothstep(.61, 1.5, coc * aperture));
    }
    let ndc = uv * vec2f(2,-2) + vec2f(-1,1);
    let jitter = hash12(p.xy);
    // Sample the shafts at the same refracted point as colour and depth.
    // An unwarped ray leaves a second silhouette under the magnifier.
    let ray_pixel = select(p.xy, uv * size, sharp);
    let shaft_color = f.sky.beam.rgb * vec3f(.253, .581, 1.043);
    var haze = water_light() * shaft_color * water_scattering(ray_pixel, depth, jitter, size);
    if (f.goal.w > 0. && f.atlas.x == 0.) {
        haze += beacon_light(camera_ray(uv, size), depth, jitter);
    }
    let glow = textureSampleLevel(bloom,linear_filter,uv,0).rgb;
    let vignette = 1. - .43*smoothstep(.43,1.43,length(ndc));
    var hdr_color = mix((albedo + glow*.28 + haze) * vignette, center, f.atlas.x);
    if (f.lens.z > 0.) {
        let r = length(glass);
        let inside = 1. - smoothstep(.976, 1., r);
        let far = smoothstep(7.5, 16., depth);
        hdr_color *= 1. - far * mix(.58, .26, inside);
        let arc = exp(-squared((r - .865) * 54.)) * smoothstep(.93, 1.37, -glass.x - glass.y + .18);
        let glint = exp(-squared((r - .933) * 84.)) * smoothstep(.91, 1.30, glass.x + glass.y);
        let edge = mix(vec3f(.09, .61, .85), vec3f(.21, 1.2, .62), f.lens.w);
        hdr_color += inside * (edge * pow(min(1., r), 7.) + vec3f(1.63, 2.1, 2.22) * (arc + .61 * glint));
    }
    var color = radiance(hdr_color * .71);
    color = mix(vec3f(dot(color,vec3f(.2126,.7152,.0722))),color,1.065);
    return vec4f(pow(max(color,vec3f(.0)),vec3f(.45455)) + (jitter-.5)/255.,1.);
}
