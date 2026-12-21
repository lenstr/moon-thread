package gpu

import sdl "deps:sdl3"
import w "deps:wgpu"

open_surface :: proc(r: ^Renderer) -> w.Surface {
	// Keep the SDL view until just before window destruction.
	r.metal_view = sdl.Metal_CreateView(r.window)
	if r.metal_view == nil {
		return nil
	}
	source := w.SurfaceSourceMetalLayer{
		chain = {sType = .SurfaceSourceMetalLayer},
		layer = sdl.Metal_GetLayer(r.metal_view),
	}
	return w.InstanceCreateSurface(r.instance, &{nextInChain = &source.chain})
}
