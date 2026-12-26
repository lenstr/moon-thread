package main

import "base:runtime"
import w "deps:wgpu"
import "gpu"

MOBILE_SHADER :: "@group(0) @binding(6) var depth_tex: texture_depth_2d;\n" + OCEAN_BODY

// Only one mesh block crosses the WebAssembly boundary at a time. The
// decompressed vertex and index buffers live on the GPU, not in the heap.
Web_Assets :: struct {
	geometry: Web_Geometry,
	staging, rocks: []byte,
	// The last mesh upload finishes before moon_scene sets up visibility.
	// A replacement device uploads every mesh again before it can draw.
	using scratch: struct #raw_union {
		decoded: [MESH_BLOCK_BYTES / size_of(u32)]u32,
		visible: gpu.Visible_Scene,
	},
	received: [2]u64,
}

assets: Web_Assets

// Keep the session, camera, archive and collision data intact when the
// browser revokes the GPU device. All handles belong to the old device.
@(export)
moon_release_device :: proc "c" () {
	context = runtime.default_context()
	gpu.destroy(&web.renderer)
	delete(assets.staging)
	assets.staging = nil
	assets.received = {}
	reset_metrics(&web.scratch.metrics, &web.renderer, 0)
}

@(export)
moon_device :: proc "c" (
	device: w.Device, bgra, timestamps: bool, vertex_bytes, index_bytes: u32,
) -> bool {
	context = runtime.default_context()
	r := &web.renderer
	if vertex_bytes == 0 || vertex_bytes % size_of(gpu.Vertex) != 0 ||
	   index_bytes == 0 || index_bytes % 12 != 0 ||
	   !gpu.open_web(r, device, bgra, timestamps) {
		return false
	}
	r.vertex_bytes, r.index_bytes = u64(vertex_bytes), u64(index_bytes)
	r.vertex_buffer = w.DeviceCreateBuffer(r.device, &{
		label = "Scene vertices", usage = {.Vertex, .CopyDst}, size = r.vertex_bytes,
	})
	r.index_buffer = w.DeviceCreateBuffer(r.device, &{
		label = "Scene indices", usage = {.Index, .CopyDst}, size = r.index_bytes,
	})
	return r.vertex_buffer != nil && r.index_buffer != nil
}

@(export)
moon_terrain :: proc "c" (size: int) -> rawptr {
	context = runtime.default_context()
	// Keep the same alignment as the native layout without reserving sand
	// twice. This allocation belongs to the game, across GPU device resets.
	start :: int(offset_of(Terrain, pages))
	padding :: start % align_of(Rock_Page)
	if size <= 0 || size > size_of(Terrain) - start {
		return nil
	}
	if len(assets.rocks) == 0 {
		assets.rocks = runtime.make_aligned([]byte, size + padding, align_of(Rock_Page))
	}
	if len(assets.rocks) != size + padding || !bind_terrain(assets.rocks[padding:]) {
		return nil
	}
	return terrain.pages
}

@(export)
moon_geometry :: proc "c" (size: int) -> rawptr {
	if size != size_of(Web_Geometry) {
		return nil
	}
	return &assets.geometry
}

@(export)
moon_block_bytes :: proc "c" () -> int {
	return MESH_BLOCK_BYTES
}

@(export)
moon_stage :: proc "c" (size: int) -> rawptr {
	context = runtime.default_context()
	if size <= 0 || size > 64 * 1024 * 1024 {
		return nil
	}
	if len(assets.staging) < size {
		delete(assets.staging)
		assets.staging = make([]byte, size)
	}
	return raw_data(assets.staging)
}

@(export)
moon_reef :: proc "c" (size, offset, capacity: int) -> int {
	context = runtime.default_context()
	r := &web.renderer
	stride :: size_of(gpu.Vertex)
	if size <= 0 || size > min(MESH_BLOCK_BYTES, len(assets.staging)) ||
	   offset < 0 || offset % stride != 0 || capacity <= 0 ||
	   u64(offset) + u64(capacity) > r.vertex_bytes {
		return 0
	}
	vertices := ([^]gpu.Vertex)(raw_data(assets.decoded[:]))[:MESH_BLOCK_BYTES / stride]
	bytes := unpack_reef(vertices, assets.staging[:size]) * stride
	if bytes == 0 || bytes > capacity {
		return 0
	}
	index_floor(vertices[:bytes / stride])
	w.QueueWriteBuffer(r.queue, r.vertex_buffer, u64(offset), raw_data(vertices), uint(bytes))
	assets.received[0] += u64(bytes)
	return bytes
}

@(export)
moon_mesh :: proc "c" (index, size, offset, spacing, copies, step: int) -> bool {
	context = runtime.default_context()
	r := &web.renderer
	if index < 0 || index > 1 || size <= 0 || size > MESH_BLOCK_BYTES || size > len(assets.staging) {
		return false
	}
	limit := r.vertex_bytes if index == 0 else r.index_bytes
	stride := size_of(gpu.Vertex) if index == 0 else size_of(u32)
	if offset < 0 || size % stride != 0 || offset % stride != 0 ||
	   spacing < size || spacing % stride != 0 || copies < 1 || copies > JELLIES ||
	   (index == 1 && copies != 1) ||
	   u64(offset) + u64(copies - 1) * u64(spacing) + u64(size) > limit {
		return false
	}
	words := assets.decoded[:size / size_of(u32)]
	unpack_mesh_block(words, assets.staging[:size], stride / size_of(u32))
	vertices := ([^]gpu.Vertex)(raw_data(words))[:size / size_of(gpu.Vertex)]
	if index == 0 {
		restore_vectors(vertices)
	}
	buffer := r.vertex_buffer if index == 0 else r.index_buffer
	for instance in 0 ..< copies {
		if instance > 0 {
			for &vertex in vertices {
				vertex.data.w += f32(step)
			}
		}
		at := u64(offset) + u64(instance) * u64(spacing)
		w.QueueWriteBuffer(r.queue, buffer, at, raw_data(words), uint(size))
	}
	assets.received[index] += u64(size) * u64(copies)
	return true
}

@(export)
moon_material :: proc "c" (index: int, view: w.TextureView) -> bool {
	context = runtime.default_context()
	r := &web.renderer
	if index < 0 || index >= len(r.materials) || view == nil || r.materials[index] != nil {
		return false
	}
	r.materials[index] = view
	return true
}

@(export)
moon_scene :: proc "c" (width, height: u32, plants_size: int, mobile: bool) -> bool {
	context = runtime.default_context()
	r := &web.renderer
	r.geometry = assets.geometry.base
	r.actors.index = assets.geometry.actors
	if plants_size <= 0 || plants_size > gpu.GARDEN_BYTES || plants_size > len(assets.staging) ||
	   plants_size % size_of(V4) != 0 || r.fish_instances != FISH ||
	   r.indices <= r.opaque_count || r.world.terrain_count > r.opaque_count ||
	   assets.received != ([2]u64{r.vertex_bytes, r.index_bytes}) {
		return false
	}
	shader := select_shader(r, mobile)
	if !gpu.setup_scene(r, width, height, shader, r.materials) {
		return false
	}
	poses := ([^]V4)(raw_data(assets.staging))[:plants_size / size_of(V4)]
	r.visible = &assets.visible
	r.visible.index = assets.geometry.reef
	copy(r.visible.plants.poses[:], poses)
	w.QueueWriteBuffer(r.queue, r.instances, 0, raw_data(poses), uint(plants_size))
	return true
}

select_shader :: proc(r: ^gpu.Renderer, mobile: bool) -> string {
	r.mobile = mobile
	return MOBILE_SHADER if mobile else OCEAN_SHADER
}

@(export)
moon_quality :: proc "c" (mobile: bool, width, height: u32) -> bool {
	context = runtime.default_context()
	r := &web.renderer
	if mobile == r.mobile {
		return true
	}

	// Both menus are still frames. No simulation state or uploaded mesh
	// changes when switching between a regular and multisampled depth buffer.
	gpu.release_scene_pipelines(r)
	shader := select_shader(r, mobile)
	if !gpu.setup_pipelines(r, shader, r.materials) || !gpu.set_size(r, width, height) {
		return false
	}
	reset_metrics(&web.scratch.metrics, r, web.scratch.metrics.period)
	return true
}

@(export)
moon_font :: proc "c" (size: int, atlas: w.TextureView) -> bool {
	context = runtime.default_context()
	defer {
		delete(assets.staging)
		assets.staging = nil
	}
	if atlas == nil {
		return false
	}
	defer w.TextureViewRelease(atlas)
	if size <= 0 || size > len(assets.staging) {
		return false
	}
	_, _, end := gpu.read_overlay_metrics(&web.renderer, assets.staging[:size])
	return size == end && gpu.bind_overlay(&web.renderer, atlas)
}
