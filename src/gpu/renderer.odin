package gpu

import "base:intrinsics"
import "base:runtime"
import "core:fmt"
import sdl "deps:sdl3"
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
	window:         ^sdl.Window,
	metal_view:     sdl.MetalView,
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

	uniforms:       w.Buffer,
	vertex_buffer:  w.Buffer,
	index_buffer:   w.Buffer,
	instances:      w.Buffer,

	scene_group:    w.BindGroup,
	post_layout:    w.BindGroupLayout,
	post_sampler:   w.Sampler,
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

on_error :: proc "c" (
	device: ^w.Device, kind: w.ErrorType, message: string, user, unused: rawptr,
) {
	context = runtime.default_context()
	intrinsics.atomic_store((^bool)(user), true)
	fmt.eprintln("wgpu", kind, message)
}

on_device_lost :: proc "c" (
	device: ^w.Device, reason: w.DeviceLostReason, message: string, user, unused: rawptr,
) {
	if reason != .Destroyed && reason != .CallbackCancelled {
		context = runtime.default_context()
		intrinsics.atomic_store((^bool)(user), true)
		fmt.eprintln("wgpu lost device", reason, message)
	}
}

on_adapter :: proc "c" (
	status: w.RequestAdapterStatus, adapter: w.Adapter, message: string, user, unused: rawptr,
) {
	context = runtime.default_context()
	if status != .Success {
		fmt.eprintln("wgpu adapter", status, message)
		return
	}
	(^Renderer)(user).adapter = adapter
}

on_device :: proc "c" (
	status: w.RequestDeviceStatus, device: w.Device, message: string, user, unused: rawptr,
) {
	context = runtime.default_context()
	if status != .Success {
		fmt.eprintln("wgpu device", status, message)
		return
	}
	(^Renderer)(user).device = device
}

setup_device :: proc(r: ^Renderer) -> bool {
	r.instance = w.CreateInstance()
	if r.instance == nil {
		fmt.eprintln("Could not create wgpu instance")
		return false
	}
	if r.window != nil {
		r.surface = open_surface(r)
		if r.surface == nil {
			return false
		}
	}

	// wgpu-native resolves adapter and device requests synchronously.
	w.InstanceRequestAdapter(
		r.instance,
		&{powerPreference = .HighPerformance, compatibleSurface = r.surface},
		{mode = .AllowSpontaneos, callback = on_adapter, userdata1 = r},
	)
	if r.adapter == nil {
		return false
	}
	info, status := w.AdapterGetInfo(r.adapter)
	if status == .Success {
		r.adapter_length = copy(r.adapter_name[:], transmute([]u8)info.device)
		fmt.eprintln("wgpu:", info.device, info.backendType)
		w.AdapterInfoFreeMembers(info)
	}

	timestamp := w.FeatureName.TimestampQuery
	r.profile.supported = bool(w.AdapterHasFeature(r.adapter, timestamp))
	w.AdapterRequestDevice(
		r.adapter,
		&{
			label = "Moon Thread",
			requiredFeatureCount = 1 if r.profile.supported else 0,
			requiredFeatures = &timestamp if r.profile.supported else nil,
			uncapturedErrorCallbackInfo = {callback = on_error, userdata1 = &r.failed},
			deviceLostCallbackInfo = {
				mode = .AllowSpontaneos, callback = on_device_lost, userdata1 = &r.failed,
			},
		},
		{mode = .AllowSpontaneos, callback = on_device, userdata1 = r},
	)
	if r.device == nil {
		return false
	}
	r.queue = w.DeviceGetQueue(r.device)
	r.format = .RGBA8Unorm
	if r.surface == nil {
		return true
	}

	caps, caps_status := w.SurfaceGetCapabilities(r.surface, r.adapter)
	if caps_status != .Success {
		return false
	}
	defer w.SurfaceCapabilitiesFreeMembers(caps)
	// The post shader encodes sRGB explicitly, also for the PNG target.
	for format in caps.formats[:caps.formatCount] {
		if format == .RGBA8Unorm || format == .BGRA8Unorm {
			r.format = format
			return true
		}
	}
	fmt.eprintln("No compatible linear 8-bit surface format")
	return false
}

init :: proc(
	r: ^Renderer,
	window: ^sdl.Window,
	width, height: u32,
	shader: string,
	textures: [3]cstring,
) -> (ok: bool) {
	r^ = {window = window, bloom_enabled = true, shadow_enabled = true}
	defer if !ok {
		destroy(r)
	}
	if !setup_device(r) {
		return false
	}
	views: [3]w.TextureView
	for path, i in textures {
		views[i] = load_material(r, path)
		if views[i] == nil {
			release_materials(views)
			return false
		}
	}
	defer release_materials(views)
	return setup_scene(r, width, height, shader, views)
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
		label = "Static plant placements",
		size = GARDEN_BYTES,
		usage = {.Storage, .CopyDst},
	})
	if !setup_swarm(r) || !setup_pipelines(r, shader, textures) || !setup_bloom(r) {
		return false
	}
	return set_size(r, width, height)
}

upload :: proc(r: ^Renderer, vertices: []Vertex, indices: []u32, plants: []Vec4) {
	assert(len(vertices) > 0 && len(indices) > 0)
	assert(r.opaque_count <= r.indices && r.indices <= u32(len(indices)))
	release_mesh(r)
	r.vertex_buffer = w.DeviceCreateBufferWithDataSlice(
		r.device, &{label = "Scene vertices", usage = {.Vertex}}, vertices,
	)
	r.index_buffer = w.DeviceCreateBufferWithDataSlice(
		r.device, &{label = "Scene indices", usage = {.Index}}, indices,
	)
	w.QueueWriteBuffer(r.queue, r.instances, 0, raw_data(plants), uint(len(plants) * size_of(Vec4)))
}

release_mesh :: proc(r: ^Renderer) {
	if r.vertex_buffer != nil {
		w.BufferRelease(r.vertex_buffer)
	}
	if r.index_buffer != nil {
		w.BufferRelease(r.index_buffer)
	}
}

wait_idle :: proc(r: ^Renderer) {
	if r.device != nil {
		w.DevicePoll(r.device, true)
		r.in_flight = {}
	}
}

destroy :: proc(r: ^Renderer) {
	wait_idle(r)
	release_targets(&r.frame)
	release_bloom(&r.bloom)
	release_profile(&r.profile)
	release_overlay(&r.overlay)
	release_swarm(&r.swarm)
	if r.instances != nil {
		w.BufferRelease(r.instances)
	}
	release_shadow(&r.shadow)
	release_mesh(r)
	if r.scene_group != nil {
		w.BindGroupRelease(r.scene_group)
	}
	if r.post_layout != nil {
		w.BindGroupLayoutRelease(r.post_layout)
	}
	if r.post_sampler != nil {
		w.SamplerRelease(r.post_sampler)
	}
	if r.uniforms != nil {
		w.BufferRelease(r.uniforms)
	}
	pipelines := [?]w.RenderPipeline{r.opaque, r.nearby, r.translucent, r.shafts, r.post, r.window_post}
	for pipeline in pipelines {
		if pipeline != nil {
			w.RenderPipelineRelease(pipeline)
		}
	}
	if r.surface != nil {
		w.SurfaceRelease(r.surface)
	}
	when ODIN_OS == .Darwin {
		if r.metal_view != nil {
			sdl.Metal_DestroyView(r.metal_view)
		}
	}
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
