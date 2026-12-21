package gpu

import "base:intrinsics"
import sdl "deps:sdl3"
import w "deps:wgpu"

draw_solids :: proc(r: ^Renderer, pass: w.RenderPassEncoder, shadow := false) {
	draw_landscape(r, pass, shadow)
	start := r.world.terrain_count
	if r.opaque_count > start {
		w.RenderPassEncoderDrawIndexed(pass, r.opaque_count - start, 1, start, 0, 0)
	}
	if r.fish_instances > 0 {
		w.RenderPassEncoderDrawIndexed(
			pass, r.fish_index_count, r.fish_instances, r.fish_first_index, 0, 0,
		)
	}
}

scene_pass :: proc(r: ^Renderer, encoder: w.CommandEncoder) {
	color := w.RenderPassColorAttachment{
		view = r.frame.hdr,
		depthSlice = w.DEPTH_SLICE_UNDEFINED,
		loadOp = .Clear, storeOp = .Store,
		clearValue = {0, 0, 0, 1},
	}
	if r.samples > 1 {
		color.view = r.frame.multisample
		color.resolveTarget = r.frame.hdr
		color.storeOp = .Discard
	}
	pass := w.CommandEncoderBeginRenderPass(encoder, &{
		label = "Scene",
		timestampWrites = mark(r, .Scene),
		colorAttachmentCount = 1,
		colorAttachments = &color,
		depthStencilAttachment = &{
			view = r.frame.depth,
			depthClearValue = 1,
			depthLoadOp = .Clear,
			depthStoreOp = .Store,
		},
	})
	defer w.RenderPassEncoderRelease(pass)
	w.RenderPassEncoderSetVertexBuffer(pass, 0, r.vertex_buffer, 0, w.WHOLE_SIZE)
	w.RenderPassEncoderSetIndexBuffer(pass, r.index_buffer, .Uint32, 0, w.WHOLE_SIZE)
	w.RenderPassEncoderSetBindGroup(pass, 0, r.scene_group)
	w.RenderPassEncoderSetPipeline(pass, r.opaque)
	draw_solids(r, pass)
	w.RenderPassEncoderSetPipeline(pass, r.nearby)
	draw_landscape(r, pass, false, true)
	if r.indices > r.opaque_count {
		w.RenderPassEncoderSetPipeline(pass, r.translucent)
		w.RenderPassEncoderDrawIndexed(pass, r.indices - r.opaque_count, 1, r.opaque_count, 0, 0)
	}
	w.RenderPassEncoderEnd(pass)
}

post_pass :: proc(
	r: ^Renderer, encoder: w.CommandEncoder, target: w.TextureView, pipeline: w.RenderPipeline,
	group: w.BindGroup, stage: Marker,
) {
	color := w.RenderPassColorAttachment{
		view = target,
		depthSlice = w.DEPTH_SLICE_UNDEFINED,
		loadOp = .Clear,
		storeOp = .Store,
		clearValue = {0, 0, 0, 1},
	}
	pass := w.CommandEncoderBeginRenderPass(encoder, &{
		label = "Water light" if stage == .Shafts else "Post",
		timestampWrites = mark(r, stage),
		colorAttachmentCount = 1,
		colorAttachments = &color,
	})
	defer w.RenderPassEncoderRelease(pass)
	w.RenderPassEncoderSetPipeline(pass, pipeline)
	w.RenderPassEncoderSetBindGroup(pass, 0, group)
	w.RenderPassEncoderDraw(pass, 3, 1, 0, 0)
	if stage == .Post && r.overlay.count > 0 {
		draw_overlay(&r.overlay, pass, target != r.frame.output_view)
	}
	w.RenderPassEncoderEnd(pass)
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

// Takes ownership of the optional texture returned by acquire.
draw :: proc(
	r: ^Renderer, uniforms: rawptr, size: int,
	capture: cstring = nil, surface_texture: w.Texture = nil,
) -> bool {
	defer if surface_texture != nil {
		w.TextureRelease(surface_texture)
	}
	if size <= 0 || size > UNIFORM_BYTES || size % 4 != 0 || r.indices == 0 {
		return false
	}
	if intrinsics.atomic_load(&r.failed) {
		return false
	}
	surface_view: w.TextureView
	if surface_texture != nil {
		surface_view = w.TextureCreateView(surface_texture)
	}
	defer if surface_view != nil {
		w.TextureViewRelease(surface_view)
	}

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
	w.QueueWriteBuffer(r.queue, r.uniforms, 0, uniforms, uint(size))
	if r.overlay.count > 0 {
		w.QueueWriteBuffer(
			r.queue, r.overlay.buffer, 0, &r.overlay.quads[0],
			uint(r.overlay.count * size_of(Overlay_Quad)),
		)
	}
	encoder := w.DeviceCreateCommandEncoder(r.device)
	defer w.CommandEncoderRelease(encoder)
	swarm_pass(r, encoder)
	shadow_pass(r, encoder)
	scene_pass(r, encoder)
	apply_bloom(r, encoder)
	post_pass(r, encoder, r.frame.shafts, r.shafts, r.frame.shafts_group, .Shafts)
	if surface_view != nil {
		pipeline := r.window_post if r.window_post != nil else r.post
		post_pass(r, encoder, surface_view, pipeline, r.frame.post_group, .Post)
		finish_sample(r)
	}
	// The same HDR frame feeds both outputs even on platforms where
	// swapchain textures cannot be sampled or copied back to the CPU.
	if surface_view == nil || capture != nil {
		post_pass(r, encoder, r.frame.output_view, r.post, r.frame.post_group, .Post)
		finish_sample(r)
	}
	if capture != nil {
		copy_output(r, encoder)
	}

	command := w.CommandEncoderFinish(encoder)
	defer w.CommandBufferRelease(command)
	slot^ = w.RawQueueSubmitForIndex(r.queue, 1, &command)
	r.next_slot = (r.next_slot + 1) % len(r.in_flight)
	r.submitted += 1
	if surface_view != nil {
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
	return !intrinsics.atomic_load(&r.failed)
}
