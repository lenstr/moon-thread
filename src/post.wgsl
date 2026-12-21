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

// Sample the presence of light along the camera ray, in world space.
// A small dither avoids visible terraces when the beam crosses geometry.
fn shafts(direction: vec3f, distance_to_surface: f32, jitter: f32) -> vec3f {
    let span = min(36.,distance_to_surface);
    let t = f.eye_time.w;
    var sum = 0.;
    var column = 0.;
    let phase = .11 + 1.08 * pow(max(dot(direction,SUN),0.),3.);
    for (var i = 0; i < 22; i++) {
        let d = span * (f32(i)+.46+.08*jitter)/22.;
        let p = f.eye_time.xyz + d*direction;
        let plane = p.xz - p.y * SUN.xz / SUN.y;
        let pattern = noise2(plane * vec2f(1.34,.32) + vec2f(.065,-.074)*t);
        let band = smoothstep(.58,.91,pattern);
        let l = f.light_clip * vec4f(p,1.);
        let uv = l.xy * vec2f(.5,-.5)+.5;
        let shadow = textureSampleCompareLevel(shadow_map,compare,uv,l.z-.001);
        let edge = 1. - smoothstep(.82, .995, max(abs(l.x), abs(l.y)));
        let visible = mix(1., shadow, edge);
        let beam = p - vec3f(3., 5., -36.);
        let width = .065 + .027 * max(0., beam.y);
        column += exp(-dot(beam.xz, beam.xz) / width) * smoothstep(-.4,.15,beam.y);
        sum += visible * (.05 + 3.21*band*band) * exp(-.046*d);
    }
    let beacon = vec3f(1.21,.47,.11) * (column * span / 22.) * f.goal.w;
    return water_light() * vec3f(.048,.43,.98) * (sum*span*.0037*phase) + beacon;
}

@fragment
fn fs_post(@builtin(position) p: vec4f) -> @location(0) vec4f {
    let size = vec2f(textureDimensions(hdr));
    let pixel = 1./size;
    let uv = pixel*p.xy;
    let center = textureSampleLevel(hdr,linear_filter,uv,0).rgb;
    let depth = view_depth(uv);
    if (f.state.x == 4) {
        return vec4f(vec3f(1.-exp(-depth*.06)),1.);
    }
    if (f.state.x > 0) {
        return vec4f(pow(max(center,vec3f(0)),vec3f(1./2.2)),1.);
    }
    // Local contact occlusion and subpixel contrast reduction at silhouettes.
    var occ = 0.;
    var mean = vec3f(0.);
    let radius = clamp(size.y * .079 / depth, 2.5, 32.);
    for (var i=0; i<8; i++) {
        let angle = f32(i)*.785398;
        let ray = vec2f(cos(angle),sin(angle)) * pixel;
        let z = view_depth(uv + ray * radius);
        let diff = depth - z;
        let near_diff = depth - view_depth(uv + ray * radius*.37);
        occ += smoothstep(.022,.12,diff) * (1.-smoothstep(.20,.77,diff));
        occ += smoothstep(.011,.045,near_diff) * (1.-smoothstep(.06,.27,near_diff));
        mean += textureSampleLevel(hdr,linear_filter,uv+ray*.68,0).rgb;
    }
    mean *= .125;
    let aa = smoothstep(.035,.38,length(mean-center));
    var albedo = mix(center,mean,.22*aa) * (1.-.061*occ);
    // Focus on the companion and the witch in the grotto. The lens opens
    // out smoothly as the camera moves into the valley.
    let focus = distance(f.hero.xyz, f.eye_time.xyz);
    let coc = clamp(abs(1. - focus/depth) - .18, 0., 1.);
    let aperture = mix(.0054, .00093, f.linked.w) * size.y;
    let in_world = smoothstep(.061, .12, uv.y) * (1. - smoothstep(.775, .845, uv.y));
    let caption_weight = select(1., in_world * (1. - f.atlas.x), f.state.z > 0.);
    if (caption_weight > 0. && coc * aperture > .61) {
        var blurred = vec3f(0.);
        var total = 0.;
        for (var i = 0; i < 16; i++) {
            let angle = f32(i) * 2.399963;
            let ring = sqrt((f32(i) + .5) / 16.);
            let point = uv + pixel * vec2f(cos(angle), sin(angle)) * ring * coc * aperture;
            let c = textureSampleLevel(hdr, linear_filter, point, 0).rgb;
            let w = .82 + min(1.2, max(c.r, max(c.g, c.b)));
            blurred += c * w;
            total += w;
        }
        albedo = mix(albedo, blurred / total, .93 * caption_weight * smoothstep(.61, 1.5, coc * aperture));
    }
    let ndc = uv * vec2f(2,-2) + vec2f(-1,1);
    let dir = normalize(f.forward.xyz + f.forward.w * (ndc.x * f.right.xyz * size.x/size.y + ndc.y * f.up.xyz));
    let jitter = hash12(p.xy);
    let haze = shafts(dir,depth,jitter) * (1. - f.atlas.x);
    let glow = textureSampleLevel(bloom,linear_filter,uv,0).rgb;
    let vignette = 1. - .43*smoothstep(.43,1.43,length(ndc));
    let hdr_color = mix((albedo + glow*.28 + haze) * vignette, center, f.atlas.x);
    var color = radiance(hdr_color * .71);
    color = mix(vec3f(dot(color,vec3f(.2126,.7152,.0722))),color,1.065);
    return vec4f(pow(max(color,vec3f(.0)),vec3f(.45455)) + (jitter-.5)/255.,1.);
}
