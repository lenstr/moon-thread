// Linear HDR throughout the pyramid. Each pass samples the preceding level.
@group(0) @binding(0) var bilinear: sampler;
@group(0) @binding(1) var source: texture_2d<f32>;

struct ScreenVertex {
    @builtin(position) position: vec4f,
    @location(0) uv: vec2f,
}

@vertex
fn fullscreen(@builtin(vertex_index) index: u32) -> ScreenVertex {
    let uv = vec2f(f32(index & 2u), f32((index << 1u) & 2u));
    let ndc = uv * vec2f(2.0, -2.0) + vec2f(-1.0, 1.0);
    return ScreenVertex(vec4f(ndc, 0.0, 1.0), uv);
}

fn sample_rgb(uv: vec2f) -> vec3f {
    return textureSampleLevel(source, bilinear, uv, 0.0).rgb;
}

// Maintain hue even for lights with just one bright channel.
fn bright(color: vec3f) -> vec3f {
    let threshold = 1.0;
    let knee = 0.5;
    let peak = max(max(color.r, color.g), color.b);
    let soft = clamp(peak - threshold + knee, 0.0, 2.0 * knee);
    let lobe = max(soft * soft / (4.0 * knee), peak - threshold);
    return color * (min(lobe, 24.0) / max(peak, 0.0001));
}

@fragment
fn prefilter(input: ScreenVertex) -> @location(0) vec4f {
    // Extract the bright part before averaging. A single-pixel specular
    // should stay visible as it moves across a two-by-two footprint.
    let half_texel = vec2f(0.5) / vec2f(textureDimensions(source));
    let d = half_texel * vec2f(1.0, -1.0);
    let color = bright(sample_rgb(input.uv + half_texel))
              + bright(sample_rgb(input.uv - half_texel))
              + bright(sample_rgb(input.uv + d))
              + bright(sample_rgb(input.uv - d));
    return vec4f(color * 0.25, 1.0);
}

@fragment
fn downsample(input: ScreenVertex) -> @location(0) vec4f {
    // Thirteen bilinear taps. The four overlapping outer squares and the
    // central square each carry half of the total energy.
    let uv = input.uv;
    let t = vec2f(1.0) / vec2f(textureDimensions(source));
    let d = t * vec2f(1.0, -1.0);
    let x = vec2f(2.0 * t.x, 0.0);
    let y = vec2f(0.0, 2.0 * t.y);
    let center = sample_rgb(uv);
    let inner = sample_rgb(uv + t) + sample_rgb(uv - t)
              + sample_rgb(uv + d) + sample_rgb(uv - d);
    let edges = sample_rgb(uv + x) + sample_rgb(uv - x)
              + sample_rgb(uv + y) + sample_rgb(uv - y);
    let corners = sample_rgb(uv + x + y) + sample_rgb(uv - x - y)
                + sample_rgb(uv + x - y) + sample_rgb(uv - x + y);
    let color = (center + inner) * 0.125 + edges * 0.0625 + corners * 0.03125;
    return vec4f(color, 1.0);
}

@fragment
fn upsample(input: ScreenVertex) -> @location(0) vec4f {
    let uv = input.uv;
    let t = vec2f(1.0) / vec2f(textureDimensions(source));
    let x = vec2f(t.x, 0.0);
    let y = vec2f(0.0, t.y);
    let center = sample_rgb(uv);
    let edges = sample_rgb(uv + x) + sample_rgb(uv - x)
              + sample_rgb(uv + y) + sample_rgb(uv - y);
    let corners = sample_rgb(uv + x + y) + sample_rgb(uv - x - y)
                + sample_rgb(uv + x - y) + sample_rgb(uv - x + y);
    let blurred = center * 0.25 + edges * 0.125 + corners * 0.0625;

    // SrcAlpha blends this coarser level into the existing, finer image.
    // The total weight stays one regardless of the number of levels.
    return vec4f(blurred, 0.76);
}
