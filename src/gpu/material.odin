package gpu

import "core:fmt"
import "core:c"
import stbi "vendor:stb/image"
import w "deps:wgpu"

// The CPU scratch pixels exist during loading only. QueueWriteTexture copies
// them before returning, so each level reuses the previous level's storage.
load_material :: proc(r: ^Renderer, path: cstring) -> w.TextureView {
	width, height, channels: c.int
	pixels := stbi.load(path, &width, &height, &channels, 4)
	if pixels == nil {
		fmt.eprintln("Cannot load", path, stbi.failure_reason())
		return nil
	}
	defer stbi.image_free(pixels)

	mip_levels: u32 = 1
	for extent := max(width, height); extent > 1; extent /= 2 {
		mip_levels += 1
	}
	texture := w.DeviceCreateTexture(r.device, &{
		label = string(path),
		dimension = ._2D,
		usage = {.CopyDst, .TextureBinding},
		size = {u32(width), u32(height), 1},
		format = .RGBA8UnormSrgb,
		mipLevelCount = mip_levels,
		sampleCount = 1,
	})
	defer w.TextureRelease(texture)

	scratch := make([]u8, int(max(1, width / 2)) * int(max(1, height / 2)) * 4)
	defer delete(scratch)
	current := pixels
	next := raw_data(scratch)
	for level in 0 ..< mip_levels {
		w.QueueWriteTexture(
			r.queue,
			&{texture = texture, mipLevel = level, aspect = .All},
			current,
			uint(width) * uint(height) * 4,
			&{bytesPerRow = u32(width) * 4, rowsPerImage = u32(height)},
			&{u32(width), u32(height), 1},
		)
		if level + 1 == mip_levels {
			break
		}
		next_w := max(1, width / 2)
		next_h := max(1, height / 2)
		if stbi.resize_uint8_srgb(
			current, i64(width), i64(height), 0,
			next, i64(next_w), i64(next_h), 0, .RGBA,
		) == nil {
			fmt.eprintln("Could not downsample", path)
			return nil
		}
		width, height = next_w, next_h
		current, next = next, current
	}
	return w.TextureCreateView(texture)
}

make_scene_group :: proc(
	r: ^Renderer, layout: w.BindGroupLayout, paths: [3]cstring,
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
		{binding = 11, buffer = r.world.instances, size = GARDEN_BYTES},
	}
	defer {
		for entry in entries[2:5] {
			if entry.textureView != nil {
				w.TextureViewRelease(entry.textureView)
			}
		}
	}
	for path, i in paths {
		view := load_material(r, path)
		if view == nil {
			return nil
		}
		entries[i + 2] = {binding = u32(i + 2), textureView = view}
	}
	return w.DeviceCreateBindGroup(r.device, &{
		label = "Scene bindings", layout = layout,
		entries = raw_data(entries[:]), entryCount = len(entries),
	})
}
