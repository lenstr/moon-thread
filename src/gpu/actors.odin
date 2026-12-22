package gpu

import "core:math"

// Keep the original draw order, particularly for overlapping jellyfish.
// Model zero denotes a range that must always be drawn (Lumi, sky or effects).
MAX_ACTORS :: 32 + WILD_COUNT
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

Actor_View :: struct {
	index: Actor_Index,
	draws: [Actor_Pass]Run_List(MAX_ACTORS),
}

prepare_actors :: proc(
	m: ^Actor_View, models: []Matrix, view, sun: [6]Vec4, wild: []Matrix = nil,
) {
	for &list, pass in m.draws {
		list.count = 0
		actors := &m.index.glass if pass == .Glass else &m.index.opaque
		clip := sun if pass == .Shadow else view
		for group in actors.groups[:actors.count] {
			if group.model != 0 {
				// The scene matrices combine rotation, translation and uniform scale.
				index := int(group.model)
				model := &models[index] if index < len(models) else &wild[index - len(models)]
				if model[3, 3] == 0 {
					continue
				}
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
