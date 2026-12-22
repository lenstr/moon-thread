package main

import "core:math"
import "gpu"

expand_petal :: proc(v: []gpu.Vertex, p: []f32) -> bool {
	positions: [7 * 32]Local_Point
	if len(p) != 11 || len(v) < 14 || len(v) % 7 != 0 || len(v) > len(positions) {
		return false
	}
	origin, angle := point(p), f64(p[3])
	length, width, height := f64(p[4]), f64(p[5]), f64(p[6])
	color, bow := point(p[7:]), f64(p[10])
	along := Local_Point{math.cos(angle), 0, math.sin(angle)}
	across := Local_Point{-along.z, 0, along.x}
	steps := len(v) / 7 - 1
	for i in 0 ..= steps {
		t := f64(i) / f64(steps)
		center := along * (length * math.pow(t, 1.25))
		center.y = height * (t + bow * math.sin(math.PI * t))
		lip := max(0, math.sin(math.PI * math.pow(t, 1.39)))
		w := width * (.012 + math.pow(lip, .62))
		base := color * (.22 + .78 * math.sqrt(t))
		for j in 0 ..< 7 {
			u := f64(j - 3) / 3
			pos := center + across * (u * w)
			pos.y += w * (.35 * u * u + .06 * math.cos(10 * u + 7 * t))
			seam := .57 * t * t * t * t * t + (.24 if j == 3 else 0)
			tint := base * (1 - seam) + Local_Point{1, .85, .7} * seam
			k := 7 * i + j
			positions[k] = pos
			v[k] = reef_vertex(origin + pos, {}, tint, 10, f32(t * t))
		}
	}
	finish_patch(v, positions[:len(v)], 7, false)
	return true
}

expand_kelp :: proc(v: []gpu.Vertex, p: []f32) -> bool {
	positions: [25 * 5]Local_Point
	if len(p) != 10 || len(v) != len(positions) {
		return false
	}
	origin, length, angle := point(p), f64(p[3]), f64(p[4])
	leaf, lean, tint := f64(p[5]), f64(p[6]), point(p[7:])
	for i in 0 ..< 25 {
		t := f64(i) / 24
		width := (.003 + .048 * math.pow(max(0, math.sin(math.PI * t)), .71)) * min(length, 9)
		theta := angle + leaf * 2.4 + t * 2.35
		bend := .072 * math.sin(t * 7 + leaf) * t + lean * t * t
		center := Local_Point{bend, t, .18 * t * math.sin(leaf)} * length
		fade := math.pow(t, .69)
		shade := Local_Point{.045, .26, .39} * (1 - fade) + tint * fade
		for j in -2 ..= 2 {
			u := f64(j) / 2
			curl := u * u * math.sin(35 * t + leaf)
			w := width * u * (1 + .24 * curl)
			pos := center + Local_Point{
				w * math.cos(theta), width * (.46 * curl - .23 * u * u), w * math.sin(theta),
			}
			edge := .31 * abs(u * u * u) + (.22 if j == 0 else 0)
			color := shade * (1 - edge) + Local_Point{.32, .96, 1} * edge
			k := 5 * i + (j + 2)
			positions[k] = pos
			v[k] = reef_vertex(origin + pos, {}, color, 10, f32(.92 * t * t))
		}
	}
	finish_patch(v, positions[:], 5, false)
	return true
}

expand_cap :: proc(v: []gpu.Vertex, p: []f32) -> bool {
	profile := [?]Local_Point{
		{.01, 0, .55}, {.136, -.024, 1}, {.119, .038, .7},
		{.064, .081, .44}, {.002, .097, .76},
	}
	positions: [5 * 12]Local_Point
	if len(p) != 7 || len(v) != len(positions) {
		return false
	}
	origin, size, tint := point(p), f64(p[3]), point(p[4:])
	for i in 0 ..< 12 {
		a := 2 * math.PI * f64(i) / 12
		ridge := .019 * f64(i % 2)
		fade := .22 * f64(i % 2)
		top := tint * (1 - fade) + Local_Point{1, .88, .91} * fade
		for row, j in profile {
			r := row.x
			pos := Local_Point{r * math.cos(a), row.y + ridge * r / .14, -r * math.sin(a)} * size
			k := 12 * j + i
			positions[k] = pos
			v[k] = reef_vertex(origin + pos, {}, top * row.z, 3)
		}
	}
	finish_patch(v, positions[:], 12, true)
	return true
}
