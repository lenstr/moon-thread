package gpu

import w "deps:wgpu"

SHADOW_SIZE :: 2048

Shadow :: struct {
	texture:  w.Texture,
	depth:    w.TextureView,
	pcf:      w.Sampler,
	pipeline: w.RenderPipeline,
	group:    w.BindGroup,
}

setup_shadow :: proc(r: ^Renderer, module: w.ShaderModule, enabled: bool) {
	size: u32 = 1024 if r.mobile != nil else SHADOW_SIZE
	texture := make_texture(
		r, .Depth32Float, {.RenderAttachment, .TextureBinding},
		"Sun shadow", size, size,
	)
	r.shadow.texture = texture
	r.shadow.depth = w.TextureCreateView(texture)
	r.shadow.pcf = w.DeviceCreateSampler(r.device, &{
		addressModeU = .ClampToEdge,
		addressModeV = .ClampToEdge,
		addressModeW = .ClampToEdge,
		magFilter = .Linear,
		minFilter = .Linear,
		mipmapFilter = .Nearest,
		compare = .LessEqual,
		maxAnisotropy = 1,
	})
	if !enabled {
		return
	}

	// Shadow and colour passes read the same plant placements.
	entries := [2]w.BindGroupLayoutEntry{
		{
			binding = 0,
			visibility = {.Vertex},
			buffer = {type = .Uniform, minBindingSize = UNIFORM_BYTES},
		},
		{
			binding = 11,
			visibility = {.Vertex},
			buffer = {type = .ReadOnlyStorage, minBindingSize = GARDEN_MIN},
		},
	}
	group := w.DeviceCreateBindGroupLayout(r.device, &{entries = &entries[0], entryCount = len(entries)})
	defer w.BindGroupLayoutRelease(group)
	buffers := [2]w.BindGroupEntry{
		{binding = 0, buffer = r.uniforms, size = UNIFORM_BYTES},
		{binding = 11, buffer = r.instances, size = garden_capacity()},
	}
	r.shadow.group = w.DeviceCreateBindGroup(r.device, &{
		label = "Shadow uniforms", layout = group, entries = &buffers[0], entryCount = len(buffers),
	})
	layout := make_layout(r.device, group)
	defer w.PipelineLayoutRelease(layout)
	r.shadow.pipeline = make_scene_pipeline(r, module, layout, .Shadow)
	if r.mobile != nil {
		r.reef[.Shadow] = make_scene_pipeline(r, module, layout, .Shadow, reef = true)
	}
}

release_shadow :: proc(shadow: ^Shadow) {
	if shadow.group != nil {
		w.BindGroupRelease(shadow.group)
	}
	if shadow.pipeline != nil {
		w.RenderPipelineRelease(shadow.pipeline)
	}
	if shadow.depth != nil {
		w.TextureViewRelease(shadow.depth)
	}
	if shadow.texture != nil {
		when ODIN_OS == .JS {
			w.TextureDestroy(shadow.texture)
		}
		w.TextureRelease(shadow.texture)
	}
	if shadow.pcf != nil {
		w.SamplerRelease(shadow.pcf)
	}
}

shadow_pass :: proc(r: ^Renderer, encoder: w.CommandEncoder) {
	pass := w.CommandEncoderBeginRenderPass(encoder, &{
		label = "Shadow",
		timestampWrites = mark(r, .Shadow),
		depthStencilAttachment = &{
			view = r.shadow.depth,
			depthClearValue = 1,
			depthLoadOp = .Clear,
			depthStoreOp = .Store,
		},
	})
	defer w.RenderPassEncoderRelease(pass)
	if r.shadow_enabled && r.shadow.pipeline != nil {
		w.RenderPassEncoderSetPipeline(pass, r.shadow.pipeline)
		w.RenderPassEncoderSetBindGroup(pass, 0, r.shadow.group)
		w.RenderPassEncoderSetVertexBuffer(pass, 0, r.vertex_buffer, 0, r.vertex_bytes)
		w.RenderPassEncoderSetIndexBuffer(pass, r.index_buffer, .Uint32, 0, r.index_bytes)
		draw_solids(r, pass, true)
	}
	w.RenderPassEncoderEnd(pass)
}
