#+build !js

package main

import "core:slice"
import "core:testing"
import "gpu"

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
