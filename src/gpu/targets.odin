package gpu

import "base:intrinsics"
import w "deps:wgpu"

Readback :: struct {
	buffer: w.Buffer,
	stride: u32,
	size:   uint,
}

Frame_Targets :: struct {
	hdr, depth:      w.TextureView,
	shafts:          w.TextureView,
	shafts_group:    w.BindGroup,
	multisample:     w.TextureView,
	output:          w.Texture,
	output_view:     w.TextureView,
	readback:        Readback,
	post_group:      w.BindGroup,
	bloom:           Bloom_Targets,
	// HDR, depth, optional MSAA, light shafts and each bloom level.
	textures:        [BLOOM_LEVELS + 4]w.Texture,
	texture_count:   int,
}

make_texture :: proc(
	r: ^Renderer, format: w.TextureFormat, usage: w.TextureUsageFlags, label: string,
	width, height: u32, samples: u32 = 1,
) -> w.Texture {
	return w.DeviceCreateTexture(r.device, &{
		label = label,
		usage = usage,
		dimension = ._2D,
		size = {width, height, 1},
		format = format,
		mipLevelCount = 1,
		sampleCount = samples,
	})
}

// Removing a JS handle only makes the object eligible for collection.
// Retain the textures until resize so WebGPU can recycle their memory
// immediately, even when the JS heap is too small to trigger collection.
frame_view :: proc(frame: ^Frame_Targets, texture: w.Texture) -> w.TextureView {
	view := w.TextureCreateView(texture)
	when ODIN_OS == .JS {
		frame.textures[frame.texture_count] = texture
		frame.texture_count += 1
	} else {
		w.TextureRelease(texture)
	}
	return view
}

make_attachment :: proc(
	r: ^Renderer, format: w.TextureFormat, label: string, samples: u32 = 1,
) -> w.TextureView {
	usage := w.TextureUsageFlags{.RenderAttachment}
	if samples == 1 || format == .Depth32Float {
		usage += {.TextureBinding}
	}
	texture := make_texture(r, format, usage, label, r.width, r.height, samples)
	return frame_view(&r.frame, texture)
}

// Keep roughly a thousand rays across a landscape frame. The main scene,
// its depth buffer and the final pass always keep the physical dimensions.
ray_spacing :: proc(width, height: u32, mobile := false) -> u32 {
	if mobile {
		return 3
	}
	short_side := min(width, height)
	if short_side >= 1920 {
		return 4
	}
	if short_side >= 1440 {
		return 3
	}
	if short_side >= 960 {
		return 2
	}
	return 1
}

ray_grid :: proc(width, height: u32, mobile := false) -> [2]u32 {
	spacing := ray_spacing(width, height, mobile)
	return {(width + spacing - 1) / spacing, (height + spacing - 1) / spacing}
}

make_shaft_target :: proc(r: ^Renderer) {
	frame := &r.frame
	grid := ray_grid(r.width, r.height, r.mobile != nil)
	texture := make_texture(
		r, .RGBA16Float, {.RenderAttachment, .TextureBinding}, "Water light and ray length",
		grid.x, grid.y,
	)
	frame.shafts = frame_view(frame, texture)
	// This pass reads depth and sunlight only. Its output is bound in the
	// following pass, so a texture never aliases its own render attachment.
	layout := w.RenderPipelineGetBindGroupLayout(r.shafts, 0)
	defer w.BindGroupLayoutRelease(layout)
	entries := [?]w.BindGroupEntry{
		{binding = 0, buffer = r.uniforms, size = UNIFORM_BYTES},
		{binding = 6, textureView = frame.depth},
		{binding = 8, textureView = r.shadow.depth},
		{binding = 9, sampler = r.shadow.pcf},
	}
	frame.shafts_group = w.DeviceCreateBindGroup(r.device, &{
		label = "Shaft bindings", layout = layout,
		entries = raw_data(entries[:]), entryCount = len(entries),
	})
}

set_size :: proc(r: ^Renderer, width, height: u32) -> bool {
	if width == 0 || height == 0 || width > 8192 || height > 8192 {
		return false
	}
	release_targets(&r.frame)
	r.width, r.height = width, height
	if r.surface != nil {
		w.SurfaceConfigure(r.surface, &{
			device = r.device,
			format = r.format,
			usage = {.RenderAttachment},
			width = width,
			height = height,
			alphaMode = .Opaque if ODIN_OS == .JS else .Auto,
			presentMode = .Fifo,
		})
		r.reconfigure = false
	}
	frame := &r.frame
	frame.hdr = make_attachment(r, .RGBA16Float, "Scene HDR")
	frame.depth = make_attachment(r, .Depth32Float, "Scene depth", r.samples)
	if r.samples > 1 {
		frame.multisample = make_attachment(r, .RGBA16Float, "MSAA color", r.samples)
	}
	when ODIN_OS != .JS {
		frame.output = make_texture(
			r, .RGBA8Unorm, {.RenderAttachment, .CopySrc}, "Capture", width, height,
		)
		frame.output_view = w.TextureCreateView(frame.output)
		frame.readback = make_readback(r)
	}
	make_bloom_targets(r)
	make_shaft_target(r)

	entries := [?]w.BindGroupEntry{
		{binding = 0, buffer = r.uniforms, size = UNIFORM_BYTES},
		{binding = 1, sampler = r.post_sampler},
		{binding = 5, textureView = frame.hdr},
		{binding = 6, textureView = frame.depth},
		{binding = 7, textureView = frame.bloom.levels[0]},
		{binding = 12, textureView = frame.shafts},
		{binding = 8, textureView = r.shadow.depth},
		{binding = 9, sampler = r.shadow.pcf},
	}
	frame.post_group = w.DeviceCreateBindGroup(r.device, &{
		label = "Post bindings", layout = r.post_layout,
		entries = raw_data(entries[:]), entryCount = len(entries),
	})
	return !intrinsics.atomic_load(&r.failed)
}

release_targets :: proc(frame: ^Frame_Targets) {
	release_bloom_targets(&frame.bloom)
	if frame.post_group != nil {
		w.BindGroupRelease(frame.post_group)
	}
	if frame.shafts_group != nil {
		w.BindGroupRelease(frame.shafts_group)
	}
	views := [?]w.TextureView{frame.hdr, frame.depth, frame.shafts, frame.output_view, frame.multisample}
	for view in views {
		if view != nil {
			w.TextureViewRelease(view)
		}
	}
	for texture in frame.textures[:frame.texture_count] {
		w.TextureDestroy(texture)
		w.TextureRelease(texture)
	}
	if frame.output != nil {
		w.TextureRelease(frame.output)
	}
	if frame.readback.buffer != nil {
		w.BufferRelease(frame.readback.buffer)
	}
	frame^ = {}
}
