#+build !js

package main

import "core:slice"
import "core:testing"
import "gpu"

@(test)
web_instances_preserve_every_vertex :: proc(t: ^testing.T) {
	first := gpu.Vertex{position = {2, -1, 0}, data = {3, 0.125, 1, 8}}
	second := first
	second.data.w -= 1
	vertices := [?]gpu.Vertex{first, second}
	testing.expect(t, same_copies(vertices[:], 2, -1))
	testing.expect(t, !same_copies(vertices[:], 2, 1))
	testing.expect(t, !same_copies(vertices[:], 3, -1))
	vertices[1].data.y += 0.001
	testing.expect(t, !same_copies(vertices[:], 2, -1))
}

@(test)
lossless_mesh_planes :: proc(t: ^testing.T) {
	// Cover negative deltas, signed zero, wrapping, and all exponent bits.
	words := [?]u32{
		0, 0x80000000, 0xFFFFFFFF, 0x7FC00001,
		1, 0x7FFFFFFF, 0,          0x7FC00000,
		0, 0xFFFFFFFF, 0xFFFFFFFE, 0x00000001,
		2, 0,          0x12345678, 0x87654321,
	}
	packed: [size_of(words)]byte
	result: [len(words)]u32
	for stride in ([?]int{1, 4, 16}) {
		pack_mesh_block(packed[:], words[:], stride)
		unpack_mesh_block(result[:], packed[:], stride)
		testing.expect(t, slice.equal(words[:], result[:]))
		result = {}
	}
}

@(test)
material_chain_ends_at_one_texel :: proc(t: ^testing.T) {
	testing.expect(t, gpu.mip_count(1, 1) == 1)
	testing.expect(t, gpu.mip_bytes(1, 1) == 4)
	testing.expect(t, gpu.mip_count(7, 3) == 3)
	testing.expect(t, gpu.mip_bytes(7, 3) == (7 * 3 + 3 + 1) * 4)
	testing.expect(t, gpu.mip_bytes(1, 8) == (8 + 4 + 2 + 1) * 4)
}

@(test)
reef_tiles_split_only_the_cutaway_leaves :: proc(t: ^testing.T) {
	vertices := [?]gpu.Vertex{
		{position = {2, 0, 2}, data = {10, 0, 0, 0}},
		{position = {0, 2, 2}, data = {8, 0, 0, 0}},
		{position = {1, 0, 1}, data = {10, 0, 0, 0}},
		{position = {80, 2, 0}, data = {9, 0, 0, 0}},
	}
	indices := [?]u32{0, 1, 2, 3, 0, 1, 1, 3, 2, 2, 1, 0}
	world: gpu.Landscape
	gpu.partition(&world, vertices[:], indices[:])
	cell := &world.cells[gpu.cell_for(vertices[0].position)]
	testing.expect(t, cell.high.x == 80)
	testing.expect(t, gpu.terrain_span(cell, false) == gpu.Range{0, 9})
	testing.expect(t, gpu.terrain_span(cell, true).count == 0)
	cell.cutaway = true
	testing.expect(t, gpu.terrain_span(cell, false) == gpu.Range{0, 3})
	testing.expect(t, gpu.terrain_span(cell, true) == gpu.Range{3, 6})
	testing.expect(t, indices == {1, 3, 2, 0, 1, 2, 2, 1, 0, 3, 0, 1})
}

@(test)
shell_and_rim_cut_away_together :: proc(t: ^testing.T) {
	for material in ([?]f32{1, 2, 4, 8, 9}) {
		v := gpu.Vertex{data = {material, 0, 0, 0}}
		testing.expect(t, !gpu.can_cut_away(&v))
		v.data.y = -1
		testing.expect(t, gpu.can_cut_away(&v) == (material == 1 || material == 2))
	}
}

@(test)
textured_surfaces_use_the_opaque_pipeline :: proc(t: ^testing.T) {
	// The glass and nearby foliage shaders skip texture gradients. Check the
	// actual assembled index buffer whenever models or material tags change.
	b: Builder
	defer release_builder(&b)
	layout: gpu.Geometry
	if !testing.expect(t, build_geometry(&b, &layout)) {
		return
	}
	actors: gpu.Actor_Index
	testing.expect(t, index_actors(&actors.opaque, &b, layout.world.terrain_count, layout.opaque_count))
	testing.expect(t, index_actors(&actors.glass, &b, layout.opaque_count, layout.indices))
	testing.expect(t, actors.glass.count == JELLIES + 1)
	testing.expect(t, actors.glass.groups[0].model == WHALE - 1)
	testing.expect(t, actors.glass.groups[JELLIES].model == 0)
	for i := u32(0); i < u32(len(b.solid)); i += 3 {
		material := b.verts[b.solid[i]].data.x
		glass := i >= layout.opaque_count && i < layout.indices
		if (material == 6 || material >= 12) && !glass {
			testing.expect(t, false, "A jelly or sprite would bypass fs_translucent")
			return
		}
		plant := i >= layout.fish_first_index + layout.fish_index_count
		if (glass || plant) && (material == 4 || material == 8 || material == 9) {
			testing.expect(t, false, "A textured triangle would bypass material_detail")
			return
		}
	}
}

@(test)
reef_batches_preserve_cutaway_and_index_boundaries :: proc(t: ^testing.T) {
	world: gpu.Landscape
	vertices := [?]gpu.Vertex{
		{position = {-5, 1, 3}}, {position = {2, -4, 10}}, {position = {1, 2, 0}},
	}
	indices: [gpu.BATCH_TRIANGLES * 3 + 6]u32
	for &v, i in indices {
		v = u32(i % 3)
	}
	cell := &world.cells[4]
	cell.terrain = {0, len(indices)}
	cell.cutaway_count = 3
	batches: gpu.Reef_Index
	testing.expect(t, gpu.index_reef_batches(&batches, &world, vertices[:], indices[:]))
	testing.expect(t, batches.cells[4] == gpu.Range{0, 3})
	testing.expect(t, batches.batches[0].span == gpu.Range{0, len(indices) - 6})
	testing.expect(t, batches.batches[1].span == gpu.Range{len(indices) - 6, 3})
	testing.expect(t, batches.batches[2].span == gpu.Range{len(indices) - 3, 3})
	testing.expect(t, batches.batches[1].low == {-5, -4, 0})
	testing.expect(t, batches.batches[2].high == {2, 2, 10})
}

@(test)
culling_preserves_indices_and_shadow_casters :: proc(t: ^testing.T) {
	r: gpu.Renderer
	m := new(gpu.Visible_Scene)
	defer free(m)
	r.visible = m
	reef := &m.index
	cell := &r.world.cells[0]
	cell.low, cell.high = {-6, -1, 0}, {18, 1, 1}
	cell.terrain = {0, 12}
	cell.cutaway_count = 3
	reef.cells[0] = {0, 4}
	for &batch, i in reef.batches[:4] {
		batch.span = {u32(i) * 3, 3}
		batch.low, batch.high = {-.2, -.2, 0}, {.2, .2, 1}
	}
	reef.batches[2].low.x, reef.batches[2].high.x = 11, 12
	cell.plants[1] = {7, 3}
	m.plants.poses[7] = {12, 0, 0, 1}
	m.plants.poses[8] = {0, 0, 0, 1}
	m.plants.poses[9] = {17, 0, 0, 1}
	school := [?]V4{{12, 0, .5, 1}, {0, 0, .5, 1}, {1, 0, .5, 1}}
	camera: Mat4 = 1
	light := camera
	light[0, 3] = -12
	gpu.prepare_view(&r, camera, light, {}, school[:])
	testing.expect(t, m.reef[.Opaque].count == 1)
	testing.expect(t, m.reef[.Opaque].ranges[0] == gpu.Range{0, 6})
	testing.expect(t, m.reef[.Cutaway].ranges[0] == gpu.Range{9, 3})
	testing.expect(t, m.reef[.Shadow].ranges[0] == gpu.Range{6, 3})
	testing.expect(t, m.fish.count == 1 && m.fish.ranges[0] == gpu.Range{1, 2})
	testing.expect(t, m.casters.count == 1 && m.casters.ranges[0] == gpu.Range{0, 1})
	testing.expect(t, m.plants.count == 2)
	testing.expect(t, m.plants.visible[m.plants.spans[.Cutaway][1].first] == 8)
	testing.expect(t, m.plants.visible[m.plants.spans[.Shadow][1].first] == 7)
	gpu.prepare_view(&r, light, camera, {}, school[:])
	testing.expect(t, m.reef[.Cutaway].count == 0)
	testing.expect(t, m.reef[.Opaque].ranges[0] == gpu.Range{6, 3})
	testing.expect(t, m.plants.visible[m.plants.spans[.Cutaway][1].first] == 7)
	testing.expect(t, m.fish.count == 1 && m.fish.ranges[0] == gpu.Range{0, 1})
}

@(test)
moving_models_keep_scale_shadow_and_glass_order :: proc(t: ^testing.T) {
	m := new(gpu.Actor_View)
	defer free(m)
	actors := &m.index.glass
	actors.count = 4
	actors.groups[0] = {span = {100, 6}, model = 1, radius = .6}
	actors.groups[1] = {span = {106, 9}, model = 2, radius = .6}
	actors.groups[2] = {span = {115, 3}, model = 3, radius = .6}
	actors.groups[3] = {span = {118, 3}, model = 0}
	m.index.opaque = actors^
	models := [?]Mat4{
		1, transform({6, 0, .5}, .4, .25, 10.74),
		transform({12, 0, .5}, 0), transform({0, 0, .5}, 0),
	}
	view: Mat4 = 1
	light := view
	light[0, 3] = -12
	gpu.prepare_actors(m, models[:], gpu.planes(view), gpu.planes(light))
	glass := &m.draws[.Glass]
	testing.expect(t, glass.count == 2)
	testing.expect(t, glass.ranges[0] == gpu.Range{100, 6})
	testing.expect(t, glass.ranges[1] == gpu.Range{115, 6})
	sun := &m.draws[.Shadow]
	testing.expect(t, sun.count == 2)
	testing.expect(t, sun.ranges[0] == gpu.Range{100, 15})
	testing.expect(t, sun.ranges[1] == gpu.Range{118, 3})
	models[1] = transform({6, 0, .5}, 0)
	gpu.prepare_actors(m, models[:], gpu.planes(view), gpu.planes(light))
	testing.expect(t, glass.count == 1 && glass.ranges[0] == gpu.Range{115, 6})
}

@(test)
reef_packet_requires_whole_surfaces :: proc(t: ^testing.T) {
	// A lossless patch with one vertex and sixteen zero deltas.
	packet: [3 + 16]u32
	packet[1] = 1
	packet[2] = size_of(gpu.Vertex)
	data := ([^]byte)(&packet)[:size_of(packet)]
	target := [1]gpu.Vertex{{position = {1, 2, 3}}}
	testing.expect(t, unpack_reef(target[:], data) == 1)
	testing.expect(t, target[0] == gpu.Vertex{})
	for length in 0 ..< len(data) {
		testing.expect(t, unpack_reef(target[:], data[:length]) == 0)
	}
	packet[1] = 2
	testing.expect(t, unpack_reef(target[:], data) == 0)
	packet[1] = 1
	for shape in ([?]Reef_Shape{.Rock, .Bulb, .Tube, .Petal, .Kelp, .Cap, .Sand}) {
		packet[0] = u32(shape)
		testing.expect(t, unpack_reef(target[:], data) == 0)
	}
	packet[0] = 0xFFFF_FFFF
	testing.expect(t, unpack_reef(target[:], data) == 0)
}

@(test)
plant_lanes_match_scalar_bounds_and_fade_distance :: proc(t: ^testing.T) {
	poses := [?]V4{
		{0, 0, 0, 1}, {6, 0, 0, .2}, {66.99, 0, 0, 1}, {67, 0, 0, 1},
		{-1, 0, 0, .4}, {.1, 0, -4, 1}, {0, 2, 0, .1},
	}
	for scale in ([?]f32{1, .01}) {
		camera: Mat4 = 1
		camera[0, 0] = scale
		clip := gpu.planes(camera)
		for first in 0 ..< len(poses) {
			group := poses[first:min(first + 4, len(poses))]
			mask := gpu.visible_plants(group, clip, {})
			for pose, lane in group {
				p := pose.xyz
				extent := V3{2.1, 3.1, 2.1} * pose.w
				near := p.x * p.x + p.y * p.y + p.z * p.z < 67 * 67
				expected := near && gpu.intersects(p - extent, p + extent, clip)
				testing.expect(t, (lane in mask) == expected)
			}
		}
	}
}
