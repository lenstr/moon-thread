package main

import "core:math"
import la "core:math/linalg"
import "gpu"

// tools/web_reef.py groups the same vertices as the original desktop mesh.
// A packet contains complete primitives, in draw order, and expands into
// one staging block. Check lengths before slicing either buffer.
Reef_Shape :: enum u32 {
	Plain,
	Rock,
	Bulb,
	Tube,
	Petal,
	Kelp,
	Cap,
	Sand,
}

Reef_Record :: struct {
	shape: Reef_Shape,
	count, bytes: u32,
}
#assert(size_of(Reef_Record) == 12)

read_reef_record :: proc(data: ^[]byte) -> (record: Reef_Record, payload: []byte, ok: bool) {
	if len(data^) < size_of(Reef_Record) {
		return
	}
	record = (^Reef_Record)(raw_data(data^))^
	tail := data^[size_of(Reef_Record):]
	if record.count == 0 || record.count > MESH_BLOCK_BYTES / size_of(gpu.Vertex) ||
	   record.bytes == 0 || record.bytes % 4 != 0 || record.bytes > u32(len(tail)) ||
	   u32(record.shape) > u32(Reef_Shape.Sand) {
		return
	}
	payload = tail[:record.bytes]
	data^ = tail[record.bytes:]
	return record, payload, true
}

unpack_reef :: proc(output: []gpu.Vertex, data: []byte) -> int {
	remaining := data
	written := 0
	for len(remaining) > 0 {
		record, bytes, valid := read_reef_record(&remaining)
		if !valid || int(record.count) > len(output) - written {
			return 0
		}
		end := written + int(record.count)
		if !expand_shape(output[written:end], record.shape, bytes) {
			return 0
		}
		written = end
	}
	return written
}

expand_shape :: proc(vertices: []gpu.Vertex, shape: Reef_Shape, bytes: []byte) -> bool {
	p := ([^]f32)(raw_data(bytes))[:len(bytes) / 4]
	switch shape {
	case .Plain:
		if len(bytes) != len(vertices) * size_of(gpu.Vertex) {
			return false
		}
		words := ([^]u32)(raw_data(vertices))[:len(p)]
		unpack_mesh_block(words, bytes, size_of(gpu.Vertex) / 4)
		return true
	case .Rock:
		return expand_rock(vertices, p)
	case .Bulb:
		return expand_bulb(vertices, p)
	case .Tube:
		return expand_tube(vertices, p)
	case .Petal:
		return expand_petal(vertices, p)
	case .Kelp:
		return expand_kelp(vertices, p)
	case .Cap:
		return expand_cap(vertices, p)
	case .Sand:
		return expand_sand(vertices, p)
	}
	return false
}

// Reconstruct the local surface in double precision before translating it
// into the world. The smallest stalks are millimetres wide even 170 m away.
Local_Point :: [3]f64

point :: proc(p: []f32) -> Local_Point {
	return {f64(p[0]), f64(p[1]), f64(p[2])}
}

unit_vector :: proc(v: Local_Point) -> Local_Point {
	length := la.length(v)
	if length < 1e-10 {
		return {0, 1, 0}
	}
	return v * (1 / length)
}

reef_vertex :: proc(
	position, normal, color: Local_Point, material: f32, motion: f32 = 0, emission: f32 = 0,
) -> gpu.Vertex {
	return {
		position = V3(position),
		normal = V3(normal),
		tint = {f32(color.x), f32(color.y), f32(color.z), 1},
		data = {material, motion, emission, 0},
	}
}

// Match the winding and central differences of Mesh.patch in tools/reef.py.
finish_patch :: proc(vertices: []gpu.Vertex, positions: []Local_Point, width: int, wrap: bool) {
	height := len(vertices) / width
	for &vertex, i in vertices {
		x, y := i % width, i / width
		left := (x + width - 1) % width if wrap else max(0, x - 1)
		right := (x + 1) % width if wrap else min(width - 1, x + 1)
		across := positions[y * width + right] - positions[y * width + left]
		along := positions[min(height - 1, y + 1) * width + x] -
		         positions[max(0, y - 1) * width + x]
		vertex.normal = V3(unit_vector(la.cross(across, along)))
	}
}

expand_rock :: proc(v: []gpu.Vertex, p: []f32) -> bool {
	profile := [?][2]f64{
		{-1, .42}, {-.81, .94}, {-.36, 1}, {-.11, .94}, {-.06, 1.02},
		{.4, .94}, {.78, .85}, {.95, .67}, {1, .03},
	}
	positions: [9 * 32]Local_Point
	sides := len(v) / len(profile)
	if len(p) != 13 || sides < 3 || len(v) != sides * len(profile) || len(v) > len(positions) {
		return false
	}
	center, size, tint := point(p), point(p[3:]), point(p[6:])
	taper, phase := f64(p[9]), f64(p[10])
	dx, dz := f64(p[11]), f64(p[12])
	for j in 0 ..< sides {
		a := 2 * math.PI * f64(j) / f64(sides)
		u, w := math.cos(a), -math.sin(a)
		lobe_start := math.cos(3 * a + phase)
		offset := .075 * math.sin(3 * a - phase)
		for row, i in profile {
			h, scale := row.x, row.y
			lobe := lobe_start + .6 * math.cos(5 * a + phase + h)
			radius := scale * (1 - taper * h) * (1 + .12 * lobe)
			pos := size * Local_Point{radius * u + dx * h, h + scale * offset, radius * w + dz * h}
			color := tint * min(1, .78 + .19 * h + .055 * lobe)
			k := i * sides + j
			positions[k] = pos
			v[k] = reef_vertex(center + pos, {}, color, 8)
		}
	}
	finish_patch(v, positions[:len(v)], sides, true)
	return true
}

expand_bulb :: proc(v: []gpu.Vertex, p: []f32) -> bool {
	if len(p) != 13 || !(p[12] >= 3 && p[12] <= 64) {
		return false
	}
	sides := int(p[12])
	rings := max(3, sides / 2)
	if len(v) != 2 + sides * (rings - 1) {
		return false
	}
	origin, radii, color := point(p), point(p[3:]), point(p[6:])
	material, motion, light := p[9], p[10], p[11]
	if min(radii.x, radii.y, radii.z) <= 0 {
		return false
	}
	v[0] = reef_vertex(origin - Local_Point{0, radii.y, 0}, {0, -1, 0}, color, material, motion, light)
	v[len(v)-1] = reef_vertex(origin + Local_Point{0, radii.y, 0}, {0, 1, 0}, color, material, motion, light)
	for i in 1 ..< rings {
		lat := -math.PI / 2 + math.PI * f64(i) / f64(rings)
		xz, y := math.cos(lat), math.sin(lat)
		for j in 0 ..< sides {
			lon := 2 * math.PI * f64(j) / f64(sides)
			axis := Local_Point{math.cos(lon) * xz, y, -math.sin(lon) * xz}
			v[1 + (i - 1) * sides + j] = reef_vertex(
				origin + radii * axis, unit_vector(axis / radii), color, material, motion, light,
			)
		}
	}
	return true
}

expand_tube :: proc(v: []gpu.Vertex, p: []f32) -> bool {
	if len(p) < 19 || !(p[0] >= 3 && p[0] <= 128) || (len(p) - 11) % 4 != 0 {
		return false
	}
	sides := int(p[0])
	color, tip := point(p[5:]), point(p[8:])
	rows := p[11:]
	count := len(rows) / 4
	if len(v) != count * sides {
		return false
	}
	axis := Local_Point{0, 0, 1}
	if abs(unit_vector(point(rows[4:])).z) >= .9 {
		axis = {1, 0, 0}
	}
	directions: [128][2]f64
	for j in 0 ..< sides {
		a := -2 * math.PI * f64(j) / f64(sides)
		directions[j] = {math.cos(a), math.sin(a)}
	}
	center: Local_Point
	for i in 0 ..< count {
		delta := point(rows[i * 4:])
		center += delta
		tangent := delta if i > 0 else Local_Point{}
		if i + 1 < count {
			tangent += point(rows[(i + 1) * 4:])
		}
		tangent = unit_vector(tangent)
		side := unit_vector(la.cross(tangent, axis))
		axis = la.cross(side, tangent)
		t := f64(i) / f64(count - 1)
		tint := color * (1 - t) + tip * t
		motion := p[2] + (p[3] - p[2]) * f32(t * t)
		radius := f64(rows[i * 4 + 3])
		for dir, j in directions[:sides] {
			normal := side * dir.x + axis * dir.y
			v[i * sides + j] = reef_vertex(center + normal * radius, normal, tint, p[1], motion, p[4])
		}
	}
	return true
}
