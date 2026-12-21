package gpu

import w "deps:wgpu"

// The host requests the device asynchronously before giving it to Odin.
// No SDL, native surface or blocking poll is involved on this target.
Backend :: struct {
	materials: [3]w.TextureView,
}

open_web :: proc(r: ^Renderer, device: w.Device, bgra, timestamps: bool) -> bool {
	r.device = device
	r.queue = w.DeviceGetQueue(device)
	r.instance = w.CreateInstance()
	canvas := w.SurfaceSourceCanvasHTMLSelector{
		chain = {sType = .SurfaceSourceCanvasHTMLSelector},
		selector = "#ocean",
	}
	r.surface = w.InstanceCreateSurface(r.instance, &{nextInChain = &canvas.chain})
	r.format = .BGRA8Unorm if bgra else .RGBA8Unorm
	r.bloom_enabled, r.shadow_enabled = true, true
	r.profile.supported = timestamps
	r.adapter_length = copy(r.adapter_name[:], "WebGPU")
	return r.surface != nil && r.queue != nil
}

release_backend :: proc(r: ^Renderer) {
	release_materials(r.materials)
	r.materials = {}
}

acquire :: proc(r: ^Renderer) -> (w.Texture, bool) {
	// Browser backends return the current canvas texture without a status.
	surface := w.SurfaceGetCurrentTexture(r.surface)
	return surface.texture, surface.texture != nil
}

submit :: proc(r: ^Renderer, command: ^w.CommandBuffer, present: bool, capture: cstring) -> bool {
	if !present || capture != nil {
		return false
	}
	w.RawQueueSubmit(r.queue, 1, command)
	r.submitted += 1
	// Canvas presentation happens after the animation frame callback.
	return true
}
