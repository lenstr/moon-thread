package gpu

import "base:intrinsics"
import w "deps:wgpu"

BLOOM_LEVELS :: 5

Bloom :: struct {
	layout:    w.BindGroupLayout,
	prefilter: w.RenderPipeline,
	down:      w.RenderPipeline,
	up:        w.RenderPipeline,
}

Bloom_Targets :: struct {
	levels:  [BLOOM_LEVELS]w.TextureView,
	// The first source is full-resolution scene color, followed by one
	// binding per level. Both directions use these same groups.
	sources: [BLOOM_LEVELS + 1]w.BindGroup,
}

bloom_pipeline :: proc(
	device: w.Device, layout: w.PipelineLayout, module: w.ShaderModule, entry: string,
) -> w.RenderPipeline {
	blend := w.BlendState{
		color = {operation = .Add, srcFactor = .SrcAlpha, dstFactor = .OneMinusSrcAlpha},
		alpha = {operation = .Add, srcFactor = .Zero, dstFactor = .One},
	}
	target := w.ColorTargetState{
		format = .RGBA16Float,
		blend = &blend if entry == "upsample" else nil,
		writeMask = w.ColorWriteMaskFlags_All,
	}
	return w.DeviceCreateRenderPipeline(device, &{
		label = entry,
		layout = layout,
		vertex = {module = module, entryPoint = "fullscreen"},
		primitive = {topology = .TriangleList, frontFace = .CCW, cullMode = .None},
		multisample = {count = 1, mask = max(u32)},
		fragment = &{module = module, entryPoint = entry, targetCount = 1, targets = &target},
	})
}

setup_bloom :: proc(r: ^Renderer) -> bool {
	source := w.ShaderSourceWGSL{
		chain = {sType = .ShaderSourceWGSL},
		code = #load("bloom.wgsl", string),
	}
	module := w.DeviceCreateShaderModule(
		r.device, &{label = "Bloom WGSL", nextInChain = &source.chain},
	)
	if module == nil {
		return false
	}
	defer w.ShaderModuleRelease(module)
	if intrinsics.atomic_load(&r.failed) {
		return false
	}

	entries := [?]w.BindGroupLayoutEntry{
		{binding = 0, visibility = {.Fragment}, sampler = {type = .Filtering}},
		{
			binding = 1,
			visibility = {.Fragment},
			texture = {sampleType = .Float, viewDimension = ._2D},
		},
	}
	b := &r.bloom
	b.layout = w.DeviceCreateBindGroupLayout(r.device, &{
		entries = raw_data(entries[:]), entryCount = len(entries),
	})
	layout := make_layout(r.device, b.layout)
	defer w.PipelineLayoutRelease(layout)
	b.prefilter = bloom_pipeline(r.device, layout, module, "prefilter")
	b.down = bloom_pipeline(r.device, layout, module, "downsample")
	b.up = bloom_pipeline(r.device, layout, module, "upsample")
	return !intrinsics.atomic_load(&r.failed)
}

release_bloom :: proc(b: ^Bloom) {
	pipelines := [?]w.RenderPipeline{b.prefilter, b.down, b.up}
	for pipeline in pipelines {
		if pipeline != nil {
			w.RenderPipelineRelease(pipeline)
		}
	}
	if b.layout != nil {
		w.BindGroupLayoutRelease(b.layout)
	}
}

bloom_source :: proc(r: ^Renderer, view: w.TextureView) -> w.BindGroup {
	entries := [?]w.BindGroupEntry{
		{binding = 0, sampler = r.post_sampler},
		{binding = 1, textureView = view},
	}
	return w.DeviceCreateBindGroup(r.device, &{
		label = "Bloom source",
		layout = r.bloom.layout,
		entries = raw_data(entries[:]),
		entryCount = len(entries),
	})
}

make_bloom_targets :: proc(r: ^Renderer) {
	b := &r.frame.bloom
	b.sources[0] = bloom_source(r, r.frame.hdr)
	width, height := r.width, r.height
	for &view, i in b.levels {
		width = max(1, width / 2)
		height = max(1, height / 2)
		texture := make_texture(
			r, .RGBA16Float, {.RenderAttachment, .TextureBinding}, "Bloom", width, height,
		)
		view = w.TextureCreateView(texture)
		w.TextureRelease(texture)
		b.sources[i + 1] = bloom_source(r, view)
	}
}

release_bloom_targets :: proc(b: ^Bloom_Targets) {
	for group in b.sources {
		if group != nil {
			w.BindGroupRelease(group)
		}
	}
	for view in b.levels {
		if view != nil {
			w.TextureViewRelease(view)
		}
	}
}

bloom_pass :: proc(
	encoder: w.CommandEncoder, target: w.TextureView, source: w.BindGroup,
	pipeline: w.RenderPipeline, load: w.LoadOp,
	timing: ^w.PassTimestampWrites = nil,
) {
	color := w.RenderPassColorAttachment{
		view = target,
		depthSlice = w.DEPTH_SLICE_UNDEFINED,
		loadOp = load,
		storeOp = .Store,
	}
	pass := w.CommandEncoderBeginRenderPass(encoder, &{
		label = "Bloom",
		timestampWrites = timing,
		colorAttachmentCount = 1,
		colorAttachments = &color,
	})
	defer w.RenderPassEncoderRelease(pass)
	if pipeline != nil {
		w.RenderPassEncoderSetPipeline(pass, pipeline)
		w.RenderPassEncoderSetBindGroup(pass, 0, source)
		w.RenderPassEncoderDraw(pass, 3, 1, 0, 0)
	}
	w.RenderPassEncoderEnd(pass)
}

apply_bloom :: proc(r: ^Renderer, encoder: w.CommandEncoder) {
	b := &r.frame.bloom
	if !r.bloom_enabled {
		// Avoid stale lighting when toggling bloom at runtime.
		bloom_pass(encoder, b.levels[0], nil, nil, .Clear, mark(r, .Bloom_Clear))
		return
	}
	bloom_pass(encoder, b.levels[0], b.sources[0], r.bloom.prefilter, .Clear, mark(r, .Bloom_Begin))
	for i in 1 ..< BLOOM_LEVELS {
		bloom_pass(encoder, b.levels[i], b.sources[i], r.bloom.down, .Clear)
	}
	for i := BLOOM_LEVELS - 2; i >= 0; i -= 1 {
		timing := mark(r, .Bloom_End) if i == 0 else nil
		bloom_pass(encoder, b.levels[i], b.sources[i + 2], r.bloom.up, .Load, timing)
	}
}
