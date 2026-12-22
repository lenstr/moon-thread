package main

import "core:math"
import la "core:math/linalg"
import "gpu"

// Both hosts use the actual sand vertices for collision. On the web
// these can arrive in separate packets and in any section order.
index_floor :: proc(vertices: []gpu.Vertex) {
	for &v in vertices {
		if v.data.x != 9 {
			continue
		}
		x, z := int(v.position.x) + 200, int(v.position.z) + 272
		if x >= 0 && x <= 400 && z >= 0 && z <= 400 {
			terrain.sand[z][x] = v.position.y
		}
	}
}

sand_blend :: proc(start, end, value: f64) -> f64 {
	t := clamp((value - start) / (end - start), 0, 1)
	return t * t * (3 - 2 * t)
}

// The positions of the outer rows stretch below the impassable current.
// Only the central 401 x 401 heights are used for gameplay.
expand_sand :: proc(v: []gpu.Vertex, p: []f32) -> bool {
	if len(p) < 2 || !(p[0] >= 0 && p[0] < 1024 && p[1] >= 2 && p[1] <= 1024) {
		return false
	}
	start, width := int(p[0]), int(p[1])
	end := start + len(v) / width
	first := max(0, start - 1)
	rows := min(end + 1, width) - first
	if end > width || len(v) % width != 0 || len(p) != 2 + width + rows * width {
		return false
	}
	axis := p[2:2 + width]
	heights := p[2 + width:]
	for i in start ..< end {
		z := f64(axis[width - 1 - i]) - 72
		above, below := min(width - 1, i + 1), max(0, i - 1)
		dz := f64(axis[width - 1 - above] - axis[width - 1 - below])
		path_center := .4 * math.sin(z * .68)
		path_weight := 1 - sand_blend(11, 34, abs(z))
		base_band := .5 + .2 * math.cos(z * .36)
		for a, j in axis {
			x := f64(a)
			index := (i - first) * width + j
			h := f64(heights[index])
			left, right := max(0, j - 1), min(width - 1, j + 1)
			x_slope := heights[(i - first) * width + right] - heights[(i - first) * width + left]
			z_slope := heights[(above - first) * width + j] - heights[(below - first) * width + j]
			across := Local_Point{f64(axis[right] - axis[left]), f64(x_slope), 0}
			along := Local_Point{0, f64(z_slope), dz}
			normal := unit_vector(la.cross(across, along))

			band := base_band + .27 * math.sin(x * .29 + z * .19)
			color := Local_Point{.2, .37, .6} + Local_Point{.42, .57, .35} * band
			deep := sand_blend(22, 57, -h)
			color = color * (1 - deep) + Local_Point{.18, .19, .38} * deep
			if abs(x) < 16 && path_weight > 0 {
				d := (x - path_center) / 2.5
				path := math.exp(-d * d) * path_weight
				color = color * (1 - path) + Local_Point{1, .93, .83} * path
				color *= 1 - .65 * math.exp(-x * x / (1.26 * 1.26) - z * z / (.85 * .85))
			}
			v[(i - start) * width + j] = reef_vertex({x, h, z}, normal, color, 9)
		}
	}
	return true
}
