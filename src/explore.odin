package main

import la "core:math/linalg"

// Bend outward motion along the visible tide. An inward turn always has
// full authority. The hard radial limit remains as a numerical backstop.
edge_current :: proc(p, velocity: V3) -> V3 {
	delta := p.xz - SEA_CENTER
	d := la.length(delta)
	if d < SEA_RADIUS - 9 {
		return velocity
	}
	outward := delta / d
	amount := ease((d - (SEA_RADIUS - 9)) / 9)
	speed := max(0, la.dot(velocity.xz, outward))
	damping := (speed + 2.2) * amount
	return velocity - V3{outward.x, 0, outward.y} * damping
}
