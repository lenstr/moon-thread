package gpu

import intr "base:intrinsics"

// The scene baker splits the existing index ranges without duplicating any
// vertices. The two sides of a cutaway boundary must never share a batch.
BATCH_TRIANGLES :: 1024
// Match the triangle budget in tools/reef.py. A cell can also end
// with one partial batch on each side of its cutaway boundary.
MAX_REEF_TRIANGLES :: 5_200_000
MAX_BATCHES :: MAX_REEF_TRIANGLES / BATCH_TRIANGLES + 2 * CELL_COUNT
MAX_FISH :: 384

Reef_Batch :: struct {
	low, high: Vec3,
	span: Range,
}

Reef_Index :: struct {
	cells: [CELL_COUNT]Range,
	batches: [MAX_BATCHES]Reef_Batch,
}
#assert(size_of(Reef_Batch) == 32)
#assert(size_of(Reef_Index) == CELL_COUNT * size_of(Range) + MAX_BATCHES * size_of(Reef_Batch))

index_reef_batches :: proc(
	index: ^Reef_Index, world: ^Landscape, vertices: []Vertex, indices: []u32,
) -> bool {
	start: u32
	for &cell, i in world.cells {
		first := cell.terrain.first
		end := first + cell.terrain.count
		index.cells[i].first = start
		for limit in ([2]u32{end - cell.cutaway_count, end}) {
			for first < limit {
				if start >= MAX_BATCHES {
					return false
				}
				count := min(limit - first, BATCH_TRIANGLES * 3)
				batch := &index.batches[start]
				batch.span = {first, count}
				batch.low = {1e5, 1e5, 1e5}
				batch.high = -batch.low
				for v in indices[first:first + count] {
					pos := vertices[v].position
					for j in 0 ..< 3 {
						batch.low[j] = min(batch.low[j], pos[j])
						batch.high[j] = max(batch.high[j], pos[j])
					}
				}
				first += count
				start += 1
			}
		}
		index.cells[i].count = start - index.cells[i].first
	}
	return true
}

Run_List :: struct($capacity: int) {
	ranges: [capacity]Range,
	count: int,
}

Reef_Layer :: enum {Opaque, Cutaway, Shadow}

Visible_Scene :: struct {
	index: Reef_Index,
	plants: Plant_View,
	reef: [Reef_Layer]Run_List(MAX_BATCHES),
	fish, casters: Run_List(MAX_FISH),
	tiles: int,
}

// Combine consecutive visible ranges. Most batches need a plane test but
// no extra JS/WebGPU call, even when crossing a tile boundary.
push_run :: proc(list: ^Run_List($N), span: Range) {
	if list.count > 0 {
		prev := &list.ranges[list.count - 1]
		if prev.first + prev.count == span.first {
			prev.count += span.count
			return
		}
	}
	list.ranges[list.count] = span
	list.count += 1
}

prepare_visibility :: proc(
	m: ^Visible_Scene, world: ^Landscape, view, sun: [6]Vec4, eye: Vec3,
	school: []Vec4, mobile: bool,
) {
	prepare_plants(&m.plants, world, view, sun, eye)
	m.tiles = 0
	for &list in m.reef {
		list.count = 0
	}
	for &cell, i in world.cells {
		if !cell.view && !cell.sun {
			continue
		}
		cut := terrain_span(&cell, true).first
		parts := m.index.cells[i]
		visible := false
		for &batch in m.index.batches[parts.first:parts.first + parts.count] {
			if cell.sun && intersects(batch.low, batch.high, sun) {
				push_run(&m.reef[.Shadow], batch.span)
			}
			if !cell.view || !intersects(batch.low, batch.high, view) {
				continue
			}
			dx := max(0, batch.low.x - eye.x, eye.x - batch.high.x)
			dz := max(0, batch.low.z - eye.z, eye.z - batch.high.z)
			// Ocean fog has fully converged to the background by 219 m.
			if mobile && dx * dx + dz * dz > 220 * 220 {
				continue
			}
			layer := Reef_Layer.Cutaway if cell.cutaway && batch.span.first >= cut else Reef_Layer.Opaque
			push_run(&m.reef[layer], batch.span)
			visible = true
		}
		if visible {
			m.tiles += 1
		}
	}

	// The plane test includes .42 m of motion padding. A fish, including
	// its moving tail, fits inside a radius of .16 m at maximum scale.
	m.fish.count = 0
	m.casters.count = 0
	for pose, i in school {
		p := pose.xyz
		if intersects(p, p, view) {
			push_run(&m.fish, {u32(i), 1})
		}
		if intersects(p, p, sun) {
			push_run(&m.casters, {u32(i), 1})
		}
	}
}

// Keep each original instance number. The shader uses it for colour,
// rotation and swaying, so culling a neighbour must not change its pose.
Plant_View :: struct {
	poses: [PLANT_COUNT]Vec4,
	visible: [2 * PLANT_COUNT]u32,
	spans: [Reef_Layer][SPECIES]Range,
	count: u32,
}

Plant_Lanes :: #simd[4]f32

// One lane per instance, preserving the scalar plane test and draw order.
// Repeat the last pose in short groups and consume only the live lanes.
visible_plants :: proc(group: []Vec4, clip: [6]Vec4, eye: Vec3) -> bit_set[0 ..< 4] {
	last := len(group) - 1
	a, b := group[0], group[min(1, last)]
	c, d := group[min(2, last)], group[last]
	x := Plant_Lanes{a.x, b.x, c.x, d.x}
	y := Plant_Lanes{a.y, b.y, c.y, d.y}
	z := Plant_Lanes{a.z, b.z, c.z, d.z}
	scale := Plant_Lanes{a.w, b.w, c.w, d.w}

	dx := x - Plant_Lanes(eye.x)
	dy := y - Plant_Lanes(eye.y)
	dz := z - Plant_Lanes(eye.z)
	distance := dx * dx + dy * dy + dz * dz
	// At 67 m the shader has already shrunk the plant to zero.
	inside := intr.simd_lanes_lt(distance, Plant_Lanes(67 * 67))
	if intr.simd_reduce_or(inside) == 0 {
		return {}
	}
	width, height := Plant_Lanes(2.1) * scale, Plant_Lanes(3.1) * scale
	padding := Plant_Lanes(.42)
	for plane in clip {
		px := x + width + padding if plane.x >= 0 else x - width - padding
		py := y + height + padding if plane.y >= 0 else y - height - padding
		pz := z + width + padding if plane.z >= 0 else z - width - padding
		side := Plant_Lanes(plane.w) + Plant_Lanes(plane.x) * px +
		        Plant_Lanes(plane.y) * py + Plant_Lanes(plane.z) * pz
		inside &= intr.simd_lanes_ge(side, Plant_Lanes(0))
	}
	return intr.simd_extract_lsbs(inside)
}

prepare_plants :: proc(
	plants: ^Plant_View, world: ^Landscape, view, sun: [6]Vec4, eye: Vec3,
) {
	plants.count = 0
	for &models, layer in plants.spans {
		shadow := layer == .Shadow
		clip := sun if shadow else view
		active: [CELL_COUNT]int
		count := 0
		for &cell, i in world.cells {
			if !cell.near || !(cell.sun if shadow else cell.view) {
				continue
			}
			if !shadow && cell.cutaway != (layer == .Cutaway) {
				continue
			}
			active[count] = i
			count += 1
		}
		for &span, species in models {
			span.first = plants.count
			for i in active[:count] {
				group := world.cells[i].plants[species]
				end := group.first + group.count
				for at := group.first; at < end; at += 4 {
					poses := plants.poses[at:min(at + 4, end)]
					inside := visible_plants(poses, clip, eye)
					for lane in 0 ..< len(poses) {
						if lane in inside {
							plants.visible[plants.count] = at + u32(lane)
							plants.count += 1
						}
					}
				}
			}
			span.count = plants.count - span.first
		}
	}
}
