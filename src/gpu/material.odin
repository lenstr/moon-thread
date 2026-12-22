package gpu

import w "deps:wgpu"

// The desktop game and the web baker use the same sRGB resampling.
// Each level follows the preceding one without row padding.
mip_count :: proc(width, height: u32) -> u32 {
	count: u32 = 1
	for extent := max(width, height); extent > 1; extent /= 2 {
		count += 1
	}
	return count
}

mip_bytes :: proc(width, height: u32) -> int {
	w, h := int(width), int(height)
	size := 0
	for _ in 0 ..< mip_count(width, height) {
		size += w * h * 4
		w, h = max(1, w / 2), max(1, h / 2)
	}
	return size
}

upload_material :: proc(r: ^Renderer, dimensions: [2]u32, pixels: []byte) -> w.TextureView {
	width, height := dimensions.x, dimensions.y
	if width == 0 || height == 0 || width > 8192 || height > 8192 ||
	   len(pixels) != mip_bytes(width, height) {
		return nil
	}
	levels := mip_count(width, height)
	texture := w.DeviceCreateTexture(r.device, &{
		label = "Ocean material",
		dimension = ._2D,
		usage = {.CopyDst, .TextureBinding},
		size = {width, height, 1},
		format = .RGBA8UnormSrgb,
		mipLevelCount = levels,
		sampleCount = 1,
	})
	defer w.TextureRelease(texture)

	offset := 0
	for level in 0 ..< levels {
		size := width * height * 4
		w.QueueWriteTexture(
			r.queue,
			&{texture = texture, mipLevel = level, aspect = .All},
			&pixels[offset], uint(size),
			&{bytesPerRow = width * 4, rowsPerImage = height},
			&{width, height, 1},
		)
		offset += int(size)
		width, height = max(1, width / 2), max(1, height / 2)
	}
	return w.TextureCreateView(texture)
}

make_scene_group :: proc(
	r: ^Renderer, layout: w.BindGroupLayout, textures: [3]w.TextureView,
) -> w.BindGroup {
	sampler := make_sampler(r.device, .Repeat)
	defer w.SamplerRelease(sampler)
	entries := [9]w.BindGroupEntry{
		{binding = 0, buffer = r.uniforms, size = UNIFORM_BYTES},
		{binding = 1, sampler = sampler},
		{}, {}, {},
		{binding = 8, textureView = r.shadow.depth},
		{binding = 9, sampler = r.shadow.pcf},
		{binding = 10, buffer = r.swarm.poses, size = SWARM_BYTES},
		{binding = 11, buffer = r.instances, size = garden_capacity()},
	}
	for view, i in textures {
		entries[i + 2] = {binding = u32(i + 2), textureView = view}
	}
	return w.DeviceCreateBindGroup(r.device, &{
		label = "Scene bindings", layout = layout,
		entries = raw_data(entries[:]), entryCount = len(entries),
	})
}
