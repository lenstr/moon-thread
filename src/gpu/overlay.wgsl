@group(0) @binding(0) var glyphs: texture_2d<f32>;
@group(0) @binding(1) var atlas_filter: sampler;

struct Quad {
    @location(0) clip: vec4f,
    @location(1) uv: vec4f,
    @location(2) shape: vec3f,
    @location(3) ink: vec4f,
}

struct Pixel {
    @builtin(position) position: vec4f,
    @location(0) uv: vec2f,
    @location(1) point: vec2f,
    @location(2) @interpolate(flat) shape: vec3f,
    @location(3) @interpolate(flat) ink: vec4f,
}

@vertex
fn vs_overlay(q: Quad, @builtin(vertex_index) index: u32) -> Pixel {
    let corner = vec2f(f32(index & 1u), f32(index >> 1u));
    var at = corner;
    if (q.shape.z == -2.) {
        let axis = q.shape.xy;
        let rotation = mat2x2f(axis, vec2f(-axis.y, axis.x));
        at = rotation * (corner - .5) + .5;
    }
    let pos = q.clip.xy + at * q.clip.zw;
    let uv = q.uv.xy + corner * q.uv.zw;
    return Pixel(vec4f(pos, 0., 1.), uv, (corner - .5) * q.shape.xy, q.shape, q.ink);
}

@fragment
fn fs_overlay(p: Pixel) -> @location(0) vec4f {
    let texel = textureSample(glyphs, atlas_filter, p.uv);
    let radius = p.shape.z;
    if (radius == -2.) {
        return texel * p.ink;
    }
    if (radius == -3. || radius == -4.) {
        let uv = p.point / p.shape.xy + .5;
        let t = select(uv.x, 1. - uv.y, radius == -4.);
        let shade = 1. - smoothstep(.03, .69, t);
        return vec4f(p.ink.rgb, p.ink.a * shade);
    }
    var coverage = texel.a;
    if (radius >= 0.) {
        let edge = abs(p.point) - .5 * p.shape.xy + radius;
        let d = length(max(edge, vec2f(0.))) + min(max(edge.x, edge.y), 0.) - radius;
        coverage = clamp(.5 - d, 0., 1.);
    }
    return vec4f(p.ink.rgb, p.ink.a * coverage);
}
