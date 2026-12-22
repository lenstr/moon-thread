package gpu

import "core:math"

// The web baker splits the existing index ranges without duplicating any
// vertices. The two sides of a cutaway boundary must never share a batch.
BATCH_TRIANGLES :: 1024
MAX_BATCHES :: 4096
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

Mobile_View :: struct {
	index: ^Reef_Index,
	actors: Actor_Index,
	draws: [Actor_Pass]Run_List(MAX_ACTORS),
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

prepare_mobile :: proc(
	m: ^Mobile_View, world: ^Landscape, view, sun: [6]Vec4, eye: Vec3,
	school: []Vec4, models: []Matrix,
) {
	prepare_actors(m, models, view, sun)
	prepare_plants(&m.plants, world, view, sun, eye)
	m.tiles = 0
	for &list in m.reef {
		list.count = 0
	}
	for &cell, i in world.cells {
		if !cell.view && !cell.sun {
			continue
		}
		cut := cell.terrain.first + cell.terrain.count - cell.cutaway_count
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
			if dx * dx + dz * dz > 220 * 220 {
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

prepare_plants :: proc(
	plants: ^Plant_View, world: ^Landscape, view, sun: [6]Vec4, eye: Vec3,
) {
	plants.count = 0
	for &models, layer in plants.spans {
		shadow := layer == .Shadow
		clip := sun if shadow else view
		for &span, species in models {
			span.first = plants.count
			for &cell in world.cells {
				if !cell.near || !(cell.sun if shadow else cell.view) {
					continue
				}
				if !shadow && cell.cutaway != (layer == .Cutaway) {
					continue
				}
				group := cell.plants[species]
				for i in group.first ..< group.first + group.count {
					pose := plants.poses[i]
					d := pose.xyz - eye
					// At 67 m the shader has already shrunk the plant to zero.
					if d.x * d.x + d.y * d.y + d.z * d.z >= 67 * 67 {
						continue
					}
					extent := Vec3{2.1, 3.1, 2.1} * pose.w
					if intersects(pose.xyz - extent, pose.xyz + extent, clip) {
						plants.visible[plants.count] = i
						plants.count += 1
					}
				}
			}
			span.count = plants.count - span.first
		}
	}
}

// Keep the original draw order, particularly for overlapping jellyfish.
// Model zero denotes a range that must always be drawn (Lumi, sky or effects).
MAX_ACTORS :: 32
Actor_Pass :: enum {Opaque, Glass, Shadow}

Actor_Batch :: struct {
	span: Range,
	model: u32,
	radius: f32,
}

Actor_List :: struct {
	groups: [MAX_ACTORS]Actor_Batch,
	count: u32,
}

Actor_Index :: struct {
	opaque, glass: Actor_List,
}
#assert(size_of(Actor_Index) == 2 * (16 * MAX_ACTORS + 4))

prepare_actors :: proc(m: ^Mobile_View, models: []Matrix, view, sun: [6]Vec4) {
	for &list, pass in m.draws {
		list.count = 0
		actors := &m.actors.glass if pass == .Glass else &m.actors.opaque
		clip := sun if pass == .Shadow else view
		for group in actors.groups[:actors.count] {
			if group.model != 0 {
				// The scene matrices combine rotation, translation and uniform scale.
				model := &models[group.model]
				center := Vec3{model[0, 3], model[1, 3], model[2, 3]}
				scale_sq: f32
				for axis in 0 ..< 3 {
					scale_sq += model[axis, 0] * model[axis, 0]
				}
				radius := math.sqrt(scale_sq) * group.radius
				extent := Vec3{radius, radius, radius}
				if !intersects(center - extent, center + extent, clip) {
					continue
				}
			}
			push_run(&list, group.span)
		}
	}
}
