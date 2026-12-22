package gpu

import w "deps:wgpu"

Vec3 :: [3]f32
Vec4 :: [4]f32
Matrix :: matrix[4, 4]f32
GRID :: 18
TILE_SIZE :: 24
CELL_COUNT :: GRID * GRID
SPECIES :: 6
PLANT_COUNT :: 49152
GARDEN_BYTES :: PLANT_COUNT * size_of(Vec4)
WILD_COUNT :: 45
Wild_Poses :: [WILD_COUNT]Matrix
VISIBLE_OFFSET :: GARDEN_BYTES + size_of(Wild_Poses)

// The mobile visibility list follows the immutable positions. A runtime
// storage array must provide its first element even on the desktop path.
GARDEN_MIN :: VISIBLE_OFFSET + 16

garden_capacity :: proc() -> u64 {
	when ODIN_OS == .JS {
		return VISIBLE_OFFSET + 2 * PLANT_COUNT * size_of(u32)
	} else {
		return GARDEN_MIN
	}
}

Range :: struct {
	first, count: u32,
}

Cell :: struct {
	low, high: Vec3,
	terrain: Range,
	cutaway_count: u32,
	plants: [SPECIES]Range,
	view, sun, near, cutaway: bool,
}

Landscape :: struct {
	cells: [CELL_COUNT]Cell,
	models: [SPECIES]Range,
	terrain_count: u32,
}

// No handles, pointers or machine-sized integers. The native baker and the
// WebAssembly player share the same cell ranges and instanced draw counts.
Geometry :: struct {
	world: Landscape,
	indices, opaque_count: u32,
	fish_first_index, fish_index_count, fish_instances: u32,
}
#assert(size_of(Cell) == 88)
#assert(size_of(Geometry) == CELL_COUNT * size_of(Cell) + SPECIES * size_of(Range) + 24)

cell_for :: proc(p: Vec3) -> int {
	col := clamp(int((p.x + 216) / TILE_SIZE), 0, GRID - 1)
	row := clamp(int((p.z + 288) / TILE_SIZE), 0, GRID - 1)
	return col + GRID * row
}

extend :: proc(c: ^Cell, p: Vec3) {
	for v, i in p {
		c.low[i] = min(c.low[i], v)
		c.high[i] = max(c.high[i], v)
	}
}

// tools/ocean.py uses negative motion on the shell halves and their rims.
// They do not block swimming and can fall between the camera and Lumi.
can_cut_away :: proc(v: ^Vertex) -> bool {
	shell := (v.data.x == 1 || v.data.x == 2) && v.data.y < 0
	return v.data.x == 10 || shell
}

// Put removable decoration last. Distant tiles and the shadow pass still
// use one range. Textured surfaces always keep their early depth test.
// Classify a triangle by its first vertex, as for the flat material in WGSL.
partition :: proc(world: ^Landscape, vertices: []Vertex, indices: []u32) {
	world.terrain_count = u32(len(indices))
	for &cell in world.cells {
		cell.low = {1e5, 1e5, 1e5}
		cell.high = -cell.low
	}
	for i := 0; i < len(indices); i += 3 {
		v := &vertices[indices[i]]
		cell := &world.cells[cell_for(v.position)]
		cell.terrain.count += 3
		if can_cut_away(v) {
			cell.cutaway_count += 3
		}
		// Bridges can cross several tile borders.
		extend(cell, v.position)
		extend(cell, vertices[indices[i+1]].position)
		extend(cell, vertices[indices[i+2]].position)
	}
	offset: u32
	write, decor: [CELL_COUNT]u32
	for &cell, i in world.cells {
		cell.terrain.first = offset
		write[i] = offset
		offset += cell.terrain.count
		decor[i] = offset - cell.cutaway_count
	}
	sorted := make([]u32, len(indices))
	defer delete(sorted)
	for i := 0; i < len(indices); i += 3 {
		v := &vertices[indices[i]]
		cell := cell_for(v.position)
		cursor := &decor[cell] if can_cut_away(v) else &write[cell]
		copy(sorted[cursor^:][:3], indices[i:i+3])
		cursor^ += 3
	}
	copy(indices, sorted)
}

terrain_span :: proc(cell: ^Cell, cutaway: bool) -> Range {
	span := cell.terrain
	removable := cell.cutaway_count if cell.cutaway else 0
	span.count -= removable
	if cutaway {
		return {span.first + span.count, removable}
	}
	return span
}

register_plants :: proc(world: ^Landscape, counts: [SPECIES]u32, plants: []Vec4) -> bool {
	start := 0
	// Instances are sorted by species and then tile by the asset baker.
	for count, species in counts {
		end := start + int(count)
		if end > len(plants) {
			return false
		}
		for &cell, id in world.cells {
			first := start
			for start < end && cell_for(plants[start].xyz) == id {
				pos := plants[start]
				extent := Vec3{2.1, 3.1, 2.1} * pos.w
				extend(&cell, pos.xyz - extent)
				extend(&cell, pos.xyz + extent)
				start += 1
			}
			cell.plants[species] = {u32(first), u32(start - first)}
		}
		if start != end {
			return false
		}
	}
	if start != len(plants) || start > PLANT_COUNT {
		return false
	}
	return true
}

// WebGPU NDC uses -w..w on x/y and 0..w on z. Testing the positive
// support vertex of the box against each plane is sufficient for rejection.
planes :: proc(m: Matrix) -> [6]Vec4 {
	rows: [4]Vec4
	for &row, y in rows {
		for &v, x in row {
			v = m[y, x]
		}
	}
	return {
		rows[3] + rows[0], rows[3] - rows[0],
		rows[3] + rows[1], rows[3] - rows[1],
		rows[2], rows[3] - rows[2],
	}
}

intersects :: proc(low, high: Vec3, clip: [6]Vec4) -> bool {
	for plane in clip {
		d := plane.w
		for i in 0 ..< 3 {
			d += plane[i] * (high[i] + .42 if plane[i] >= 0 else low[i] - .42)
		}
		if d < 0 {
			return false
		}
	}
	return true
}

prepare_view :: proc(
	r: ^Renderer, camera, light: Matrix, eye: Vec3, school: []Vec4 = nil, models: []Matrix = nil,
) {
	view, sun := planes(camera), planes(light)
	for &cell in r.world.cells {
		cell.view = intersects(cell.low, cell.high, view)
		cell.sun = intersects(cell.low, cell.high, sun)
		dx := max(0, cell.low.x - eye.x, eye.x - cell.high.x)
		dz := max(0, cell.low.z - eye.z, eye.z - cell.high.z)
		distance_squared := dx * dx + dz * dz
		cell.near = distance_squared < 72 * 72
		// Maximum arm length plus the shoulder offset and a margin for swaying plants.
		cell.cutaway = distance_squared < 17 * 17
	}
	prepare_actors(&r.actors, models, view, sun, r.wild[:])
	if r.mobile != nil {
		prepare_mobile(r.mobile, &r.world, view, sun, eye, school)
	}
}

draw_landscape :: proc(r: ^Renderer, pass: w.RenderPassEncoder, shadow: bool, cutaway := false) {
	if r.mobile != nil {
		layer := Reef_Layer.Shadow if shadow else (Reef_Layer.Cutaway if cutaway else Reef_Layer.Opaque)
		list := &r.mobile.reef[layer]
		w.RenderPassEncoderSetPipeline(pass, r.reef[layer])
		for span in list.ranges[:list.count] {
			w.RenderPassEncoderDrawIndexed(pass, span.count, 1, span.first, 0, 0)
		}
		actors := r.shadow.pipeline if shadow else (r.nearby if cutaway else r.opaque)
		w.RenderPassEncoderSetPipeline(pass, actors)
		for span, i in r.mobile.plants.spans[layer] {
			if span.count != 0 {
				model := r.world.models[i]
				w.RenderPassEncoderDrawIndexed(pass, model.count, span.count, model.first, 0, span.first)
			}
		}
		return
	}
	for &cell in r.world.cells {
		if !(cell.sun if shadow else cell.view) || (cutaway && !cell.cutaway) {
			continue
		}
		terrain := cell.terrain if shadow else terrain_span(&cell, cutaway)
		if terrain.count > 0 {
			w.RenderPassEncoderDrawIndexed(pass, terrain.count, 1, terrain.first, 0, 0)
		}
		if !cell.near || (!shadow && cell.cutaway != cutaway) {
			continue
		}
		for span, i in cell.plants {
			if span.count != 0 {
				model := r.world.models[i]
				w.RenderPassEncoderDrawIndexed(pass, model.count, span.count, model.first, 0, span.first)
			}
		}
	}
}
