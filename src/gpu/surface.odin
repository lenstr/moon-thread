#+build !darwin
#+build !js
package gpu

import w "deps:wgpu"
import glue "deps:wgpu/sdl3glue"

open_surface :: proc(r: ^Renderer) -> w.Surface {
	return glue.GetSurface(r.instance, r.window)
}
