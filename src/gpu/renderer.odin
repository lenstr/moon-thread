package gpu

import w "deps:wgpu"

UNIFORM_BYTES :: 16384

Vertex :: struct {
	position: [3]f32,
	normal:   [3]f32,
	uv:       [2]f32,
	tint:     [4]f32,
	data:     [4]f32,
}
#assert(size_of(Vertex) == 64)

// Keep this object at a stable address until destroy, including in offscreen mode.
Renderer :: struct {
	using backend:  Backend,
	instance:       w.Instance,
	surface:        w.Surface,
	adapter:        w.Adapter,
	adapter_name:   [64]u8,
	adapter_length: int,
	device:         w.Device,
	queue:          w.Queue,
	in_flight:      [3]w.SubmissionIndex,
	next_slot:      int,
	failed:         bool,

	width, height:  u32,
	format:         w.TextureFormat,
	samples:        u32,
	reconfigure:    bool,
	submitted:      int,
	presented:      int,
	frame:          Frame_Targets,
	using geometry: Geometry,
	actors:         Actor_View,
	mobile:         bool,
	visible:        ^Visible_Scene,

	uniforms:       w.Buffer,
	vertex_buffer:  w.Buffer,
	index_buffer:   w.Buffer,
	vertex_bytes, index_bytes: u64,
	instances:      w.Buffer,
	wild:           Wild_Poses,

	scene_group:    w.BindGroup,
	post_layout:    w.BindGroupLayout,
	post_sampler:   w.Sampler,
	reef:           [Reef_Layer]w.RenderPipeline,
	opaque:         w.RenderPipeline,
	nearby:         w.RenderPipeline,
	translucent:    w.RenderPipeline,
	shafts:         w.RenderPipeline,
	post:           w.RenderPipeline,
	window_post:    w.RenderPipeline,

	profile:        Profile,
	overlay:        Overlay,
	swarm:          Swarm,
	bloom:          Bloom,
	bloom_enabled:  bool,
	shadow:         Shadow,
	shadow_enabled: bool,
}

release_materials :: proc(views: [3]w.TextureView) {
	for view in views {
		if view != nil {
			w.TextureViewRelease(view)
		}
	}
}

setup_scene :: proc(
	r: ^Renderer, width, height: u32, shader: string, textures: [3]w.TextureView,
) -> bool {
	r.uniforms = w.DeviceCreateBuffer(r.device, &{
		label = "Frame data",
		size = UNIFORM_BYTES,
		usage = {.Uniform, .CopyDst},
	})
	r.instances = w.DeviceCreateBuffer(r.device, &{
		label = "Reef placements, animal poses and visible instances",
		size = garden_capacity(),
		usage = {.Storage, .CopyDst},
	})
	if !setup_swarm(r) || !setup_pipelines(r, shader, textures) || !setup_bloom(r) {
		return false
	}
	return set_size(r, width, height)
}

release_mesh :: proc(r: ^Renderer) {
	if r.vertex_buffer != nil {
		w.BufferRelease(r.vertex_buffer)
	}
	if r.index_buffer != nil {
		w.BufferRelease(r.index_buffer)
	}
}

// These are the only pipelines whose sample count or depth layout can
// change at runtime. Geometry, materials, the swarm and the HUD stay live.
release_scene_pipelines :: proc(r: ^Renderer) {
	release_targets(&r.frame)
	release_shadow(&r.shadow)
	r.shadow = {}
	if r.scene_group != nil {
		w.BindGroupRelease(r.scene_group)
		r.scene_group = nil
	}
	if r.post_layout != nil {
		w.BindGroupLayoutRelease(r.post_layout)
		r.post_layout = nil
	}
	if r.post_sampler != nil {
		w.SamplerRelease(r.post_sampler)
		r.post_sampler = nil
	}
	for &pipeline in r.reef {
		if pipeline != nil {
			w.RenderPipelineRelease(pipeline)
			pipeline = nil
		}
	}
	pipelines := [?]^w.RenderPipeline{
		&r.opaque, &r.nearby, &r.translucent, &r.shafts, &r.post, &r.window_post,
	}
	for pipeline in pipelines {
		if pipeline^ != nil {
			w.RenderPipelineRelease(pipeline^)
			pipeline^ = nil
		}
	}
}

destroy :: proc(r: ^Renderer) {
	when ODIN_OS != .JS {
		wait_idle(r)
		free(r.visible)
	}
	release_scene_pipelines(r)
	release_bloom(&r.bloom)
	release_profile(&r.profile)
	release_overlay(&r.overlay)
	release_swarm(&r.swarm)
	if r.instances != nil {
		w.BufferRelease(r.instances)
	}
	release_mesh(r)
	if r.uniforms != nil {
		w.BufferRelease(r.uniforms)
	}
	if r.surface != nil {
		w.SurfaceRelease(r.surface)
	}
	release_backend(r)
	if r.queue != nil {
		w.QueueRelease(r.queue)
	}
	if r.device != nil {
		w.DeviceRelease(r.device)
	}
	if r.adapter != nil {
		w.AdapterRelease(r.adapter)
	}
	if r.instance != nil {
		w.InstanceRelease(r.instance)
	}
	r^ = {}
}
