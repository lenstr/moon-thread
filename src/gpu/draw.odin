package gpu

import "base:intrinsics"
import w "deps:wgpu"

draw_actors :: proc(r: ^Renderer, pass: w.RenderPassEncoder, phase: Actor_Pass) {
	if r.mobile != nil {
		list := &r.mobile.draws[phase]
		for span in list.ranges[:list.count] {
			w.RenderPassEncoderDrawIndexed(pass, span.count, 1, span.first, 0, 0)
		}
		return
	}
	glass := phase == .Glass
	start := r.opaque_count if glass else r.world.terrain_count
	end := r.indices if glass else r.opaque_count
	if end > start {
		w.RenderPassEncoderDrawIndexed(pass, end - start, 1, start, 0, 0)
	}
}

draw_solids :: proc(r: ^Renderer, pass: w.RenderPassEncoder, shadow := false) {
	draw_landscape(r, pass, shadow)
	draw_actors(r, pass, .Shadow if shadow else .Opaque)
	if r.mobile != nil {
		fish := &r.mobile.casters if shadow else &r.mobile.fish
		for span in fish.ranges[:fish.count] {
			w.RenderPassEncoderDrawIndexed(pass, r.fish_index_count, span.count, r.fish_first_index, 0, span.first)
		}
	} else if r.fish_instances > 0 {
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
	w.RenderPassEncoderSetVertexBuffer(pass, 0, r.vertex_buffer, 0, r.vertex_bytes)
	w.RenderPassEncoderSetIndexBuffer(pass, r.index_buffer, .Uint32, 0, r.index_bytes)
	w.RenderPassEncoderSetBindGroup(pass, 0, r.scene_group)
	w.RenderPassEncoderSetPipeline(pass, r.opaque)
	draw_solids(r, pass)
	w.RenderPassEncoderSetPipeline(pass, r.nearby)
	draw_landscape(r, pass, false, true)
	if r.indices > r.opaque_count {
		w.RenderPassEncoderSetPipeline(pass, r.translucent)
		draw_actors(r, pass, .Glass)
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

	when ODIN_OS != .JS {
		wait_for_slot(r)
	}
	w.QueueWriteBuffer(r.queue, r.uniforms, 0, uniforms, uint(size))
	if r.mobile != nil && r.mobile.plants.count > 0 {
		plants := &r.mobile.plants
		w.QueueWriteBuffer(
			r.queue, r.instances, GARDEN_BYTES, &plants.visible[0], uint(plants.count) * size_of(u32),
		)
	}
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
	when ODIN_OS != .JS {
		if capture != nil {
			copy_output(r, encoder)
		}
	}

	command := w.CommandEncoderFinish(encoder)
	defer w.CommandBufferRelease(command)
	return submit(r, &command, surface_view != nil, capture) && !intrinsics.atomic_load(&r.failed)
}
