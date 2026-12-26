#+build !js

package gpu

import "base:intrinsics"
import "base:runtime"
import "core:fmt"
import "core:os"
import sdl "deps:sdl3"
import w "deps:wgpu"

Backend :: struct {
	window:     ^sdl.Window,
	metal_view: sdl.MetalView,
}

release_backend :: proc(r: ^Renderer) {
	when ODIN_OS == .Darwin {
		if r.metal_view != nil {
			sdl.Metal_DestroyView(r.metal_view)
		}
	}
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
) -> (ok: bool) {
	r^ = {backend = {window = window}, bloom_enabled = true, shadow_enabled = true}
	defer if !ok {
		destroy(r)
	}
	if !setup_device(r) {
		return false
	}
	views: [3]w.TextureView
	for &view, i in views {
		view = load_material(r, fmt.tprintf("build/scene/material-%d", i))
		if view == nil {
			release_materials(views)
			return false
		}
	}
	defer release_materials(views)
	return setup_scene(r, width, height, shader, views)
}

read_exact :: proc(path: string, dst: []byte) -> bool {
	file, err := os.open(path)
	if err != nil {
		fmt.eprintln("Could not open", path, err)
		return false
	}
	defer os.close(file)
	size, size_err := os.file_size(file)
	if size_err != nil || size != i64(len(dst)) {
		fmt.eprintln("Wrong file size", path, size, len(dst))
		return false
	}
	n, read_err := os.read_full(file, dst)
	return read_err == nil && n == len(dst)
}

// Read straight into WebGPU's initial mapping. Only the GPU buffer survives
// the read, even for the full-resolution desktop mesh.
load_buffer :: proc(r: ^Renderer, path: string, usage: w.BufferUsageFlags, size: u64) -> w.Buffer {
	buffer := w.DeviceCreateBuffer(r.device, &{
		label = path, usage = usage, size = size, mappedAtCreation = true,
	})
	if buffer == nil {
		return nil
	}
	mapping := w.BufferGetMappedRange(buffer, 0, uint(size))
	ok := raw_data(mapping) != nil && read_exact(path, mapping)
	w.BufferUnmap(buffer)
	if !ok {
		w.BufferRelease(buffer)
		return nil
	}
	return buffer
}

load_buffers :: proc(r: ^Renderer, vertices, indices: u32, plants: []Vec4) -> bool {
	r.vertex_bytes = u64(vertices) * size_of(Vertex)
	r.index_bytes = u64(indices) * size_of(u32)
	r.vertex_buffer = load_buffer(r, "build/scene/vertices", {.Vertex}, r.vertex_bytes)
	r.index_buffer = load_buffer(r, "build/scene/indices", {.Index}, r.index_bytes)
	if r.vertex_buffer == nil || r.index_buffer == nil {
		return false
	}
	w.QueueWriteBuffer(r.queue, r.instances, 0, raw_data(plants), uint(len(plants) * size_of(Vec4)))
	return true
}

wait_idle :: proc(r: ^Renderer) {
	if r.device != nil {
		w.DevicePoll(r.device, true)
		r.in_flight = {}
	}
}

acquire :: proc(r: ^Renderer) -> (texture: w.Texture, ok: bool) {
	if r.window == nil {
		return nil, true
	}
	width, height: i32
	if !sdl.GetWindowSizeInPixels(r.window, &width, &height) {
		return nil, false
	}
	if width <= 0 || height <= 0 {
		return nil, true
	}

	if r.reconfigure || r.width != u32(width) || r.height != u32(height) {
		if !set_size(r, u32(width), u32(height)) {
			return nil, false
		}
	}
	surface := w.SurfaceGetCurrentTexture(r.surface)
	switch surface.status {
	case .SuccessOptimal, .SuccessSuboptimal:
		r.reconfigure = surface.status == .SuccessSuboptimal
		return surface.texture, true
	case .Outdated, .Lost:
		r.reconfigure = true
		return nil, true
	case .Timeout, .Occluded:
		return nil, true
	case .Error:
		return nil, false
	}
	return nil, false
}

wait_for_slot :: proc(r: ^Renderer) {
	// Offscreen runs don't have a swapchain to throttle submission. Bound
	// outstanding command buffers and staging copies, including in --bench.
	slot := &r.in_flight[r.next_slot]
	wait_start: u64
	if r.overlay.count > 0 {
		wait_start = sdl.GetTicksNS()
	}
	if slot^ != 0 {
		w.DevicePoll(r.device, true, slot)
	}
	if r.overlay.count > 0 {
		r.overlay.wait_ns = sdl.GetTicksNS() - wait_start
	}
}

submit :: proc(r: ^Renderer, command: ^w.CommandBuffer, present: bool, capture: cstring) -> bool {
	slot := &r.in_flight[r.next_slot]
	slot^ = w.RawQueueSubmitForIndex(r.queue, 1, command)
	r.next_slot = (r.next_slot + 1) % len(r.in_flight)
	r.submitted += 1
	if present {
		wait_start: u64
		if r.overlay.count > 0 {
			wait_start = sdl.GetTicksNS()
		}
		if w.SurfacePresent(r.surface) == .Success {
			r.presented += 1
		} else {
			r.reconfigure = true
		}
		if r.overlay.count > 0 {
			r.overlay.wait_ns += sdl.GetTicksNS() - wait_start
		}
	}
	if capture != nil && !save_frame(r, r.frame.readback, capture) {
		return false
	}
	w.DevicePoll(r.device, false)
	return true
}

setup_overlay :: proc(r: ^Renderer) -> bool {
	data, err := os.read_entire_file("assets/interface.atlas", context.allocator)
	if err != nil {
		return false
	}
	defer delete(data)
	return upload_overlay(r, data)
}

// Synchronous reporting is reserved for the end of an offline benchmark.
read_profile :: proc(r: ^Renderer) -> (times: Timings, ok: bool) {
	if r.profile.recorded {
		wait_idle(r)
		resolve_profile(r)
	}
	wait_idle(r)
	return poll_profile(r)
}
