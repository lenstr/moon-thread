package main

import "core:math"
import la "core:math/linalg"

// Static 20 cm cells cover the player volume and maximum zoom distance.
// Only cliff faces and seabed block the camera. Fronds can cross its path.
GRID_ORIGIN :: V3{-17, -10, -46}
GRID_SCALE :: f32(5)
rock_cells: [290][125][170]bool

cell_address :: proc(p: V3) -> (x, y, z: int, inside: bool) {
	c := (p - GRID_ORIGIN) * GRID_SCALE
	x, y, z = int(c.x), int(c.y), int(c.z)
	inside = x >= 0 && x < len(rock_cells[0][0]) &&
	         y >= 0 && y < len(rock_cells[0]) &&
	         z >= 0 && z < len(rock_cells)
	return
}

mark_triangle :: proc(a, b, c: V3) {
	// Fill the triangle by sweeping short line segments between two edges.
	span := max(la.length(b - a), la.length(c - a))
	rows := max(1, int(math.ceil(span * GRID_SCALE * 1.65)))
	for i in 0 ..= rows {
		u := f32(i) / f32(rows)
		start := a + (b - a) * u
		across := (c - b) * u
		steps := max(1, int(math.ceil(la.length(across) * GRID_SCALE * 1.65)))
		for j in 0 ..= steps {
			p := start + across * (f32(j) / f32(steps))
			x, y, z, inside := cell_address(p)
			if inside {
				rock_cells[z][y][x] = true
			}
		}
	}
}

index_reef :: proc(reef: Mesh) {
	for i := 0; i < len(reef.solid); i += 3 {
		a := reef.vertices[reef.solid[i]]
		if a.data.x != 8 && a.data.x != 9 {
			continue
		}
		b := reef.vertices[reef.solid[i+1]]
		c := reef.vertices[reef.solid[i+2]]
		x0 := min(a.position.x, b.position.x, c.position.x)
		x1 := max(a.position.x, b.position.x, c.position.x)
		z0 := min(a.position.z, b.position.z, c.position.z)
		z1 := max(a.position.z, b.position.z, c.position.z)
		if z0 > 12 || z1 < -46 || x0 > 17 || x1 < -17 {
			continue
		}
		mark_triangle(a.position, b.position, c.position)
	}
}

blocked :: proc(p: V3) -> bool {
	x, y, z, inside := cell_address(p)
	return inside && rock_cells[z][y][x]
}

line_of_sight :: proc(origin, desired: V3, clearance: f32) -> V3 {
	delta := desired - origin
	count := 1 + int(la.length(delta) * GRID_SCALE * 1.6)
	for i in 1 ..= count {
		p := origin + delta * (f32(i) / f32(count))
		if blocked(p) {
			return origin + delta * max(0, f32(i) / f32(count) - clearance / max(.001, la.length(delta)))
		}
	}
	return desired
}

follow_camera :: proc(
	f: ^Frame, g: ^Game, side, back: V3, swim, finale: f32, width, height: u32,
) {
	distance := min(g.radius * (0.88 + 0.74 * swim + 0.50 * finale), 9.5)
	offset := side * (0.50 + swim * 0.68) + V3{0, 0.04 + 0.95 * swim, 0}
	shoulder := min(1, distance / 4.8 + (1 - swim) * .32)
	aim := line_of_sight(g.player, g.player + shoulder * offset, .19)
	facing := math.cos(g.pitch) * back + V3{0, math.sin(g.pitch), 0}
	desired := aim + facing * distance
	eye := line_of_sight(aim, desired, .26)
	// Pull the over-the-shoulder offset back in tight corners.
	arm := la.length(eye - aim)
	aim = g.player + (aim - g.player) * ease(arm / 2.45)
	eye = aim + facing * max(arm, .62)
	eye.y = max(eye.y, floor_y(eye.z) + 0.25)
	make_camera(f, eye, aim, width, height, 0.89 + 0.11 * swim, f32(g.tick) * TICK)
}
