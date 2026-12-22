#+build !js

package main

import "core:fmt"
import "core:mem"
import la "core:math/linalg"
import "core:os"
import "core:slice"
import "gpu"

MATERIAL_PATHS := [3]cstring{
	"assets/textures/knit.png",
	"assets/textures/basalt.png",
	"assets/textures/sand.png",
}

write_asset :: proc(name: string, bytes: []byte) -> bool {
	path := fmt.tprintf("build/web-raw/%s", name)
	if err := os.write_entire_file(path, bytes); err != nil {
		fmt.eprintln("Could not write", path, err)
		return false
	}
	return true
}

pack_mesh_block :: proc(packed: []byte, words: []u32, components: int) {
	rows := len(words) / components
	for column in 0 ..< components {
		plane := packed[column * 4 * rows:]
		previous: u32
		for row in 0 ..< rows {
			value := words[row * components + column]
			delta := value - previous
			code := (delta << 1) ~ (0 - (delta >> 31))
			plane[row] = u8(code)
			plane[rows + row] = u8(code >> 8)
			plane[2 * rows + row] = u8(code >> 16)
			plane[3 * rows + row] = u8(code >> 24)
			previous = value
		}
	}
}

// These buffers belong to the baker. Check every decoded block against
// the actual GPU input before reusing its storage for the compressed file.
write_mesh :: proc(name: string, values: []$T) -> bool {
	#assert(size_of(T) % size_of(u32) == 0 && MESH_BLOCK_BYTES % size_of(T) == 0)
	components :: size_of(T) / size_of(u32)
	packed := make([]byte, MESH_BLOCK_BYTES)
	defer delete(packed)
	scratch := make([]u32, MESH_BLOCK_BYTES / size_of(u32))
	defer delete(scratch)
	data := mem.slice_to_bytes(values)
	for offset := 0; offset < len(data); offset += MESH_BLOCK_BYTES {
		block := data[offset:min(offset + MESH_BLOCK_BYTES, len(data))]
		words := ([^]u32)(raw_data(block))[:len(block) / size_of(u32)]
		output := packed[:len(block)]
		pack_mesh_block(output, words, components)
		decoded := scratch[:len(words)]
		unpack_mesh_block(decoded, output, components)
		if !slice.equal(words, decoded) {
			fmt.eprintln("Invalid mesh block", name, offset)
			return false
		}
		copy(block, output)
	}
	return write_asset(name, data)
}

// Conservative local radii include fin, tail and tentacle movement in
// ocean.wgsl. All affected models use a uniform scale in the scene.
actor_radius :: proc(v: ^gpu.Vertex, model: u32) -> f32 {
	distance := la.length(v.position)
	weight := abs(v.data.y)
	switch model {
	case WHALE:
		return distance + .82 * weight
	case LEVIATHAN:
		return distance + 1.81 * weight + .22
	case TURTLE, HATCHLING:
		return distance + .51 * weight + .08
	case MANTA:
		// Maximum wing fold, tail swing and lateral movement.
		return distance + 3.5 + .14 * weight
	case:
		// The jelly's breathing scales the deformed body by at most 1.09.
		return 1.1 * (distance + .18 * weight)
	}
}

index_actors :: proc(list: ^gpu.Actor_List, b: ^Builder, first, end: u32) -> bool {
	for cursor := first; cursor < end; cursor += 3 {
		triangle := b.solid[cursor:cursor + 3]
		model := u32(b.verts[triangle[0]].data.w)
		if model < JELLY_START {
			model = 0
		}
		if list.count == 0 || list.groups[list.count - 1].model != model {
			if model >= OBJECTS || list.count == gpu.MAX_ACTORS {
				return false
			}
			group := &list.groups[list.count]
			group.model = model
			group.span.first = cursor
			list.count += 1
		}
		group := &list.groups[list.count - 1]
		group.span.count += 3
		if model != 0 {
			for i in triangle {
				v := &b.verts[i]
				if u32(v.data.w) != model {
					return false
				}
				group.radius = max(group.radius, actor_radius(v, model))
			}
		}
	}
	return true
}

// Run only in the build tool. The browser uploads these buffers directly,
// without holding every source mesh or voxelizing the rocks on the main thread.
bake_web :: proc() -> bool {
	#assert(ODIN_ENDIAN == .Little)
	layout: Web_Geometry
	builder: Builder
	defer release_builder(&builder)
	if !build_geometry(&builder, &layout.base) {
		return false
	}
	if !gpu.index_reef_batches(&layout.reef, &layout.base.world, builder.verts[:], builder.solid[:]) {
		fmt.eprintln("The reef exceeds the batch index capacity")
		return false
	}
	scene := &layout.base
	if !index_actors(&layout.actors.opaque, &builder, scene.world.terrain_count, scene.opaque_count) ||
	   !index_actors(&layout.actors.glass, &builder, scene.opaque_count, scene.indices) {
		fmt.eprintln("Invalid animated model ranges")
		return false
	}
	// Page zero is empty. The remainder of the fixed capacity is already
	// zero-initialized in WebAssembly and never read by the collision code.
	used := int(offset_of(Terrain, bits)) + (terrain.used + 1) * size_of(terrain.bits[0])
	if !write_asset("terrain", mem.ptr_to_bytes(&terrain)[:used]) ||
	   !write_asset("geometry", mem.ptr_to_bytes(&layout)) ||
	   !write_mesh("vertices", builder.verts[:]) ||
	   !write_mesh("indices", builder.solid[:]) ||
	   !write_asset("plants", mem.slice_to_bytes(builder.plants)) {
		return false
	}
	for path, i in MATERIAL_PATHS {
		data := gpu.bake_material(path)
		defer delete(data)
		if len(data) == 0 || !write_asset(fmt.tprintf("material-%d", i), data) {
			return false
		}
	}
	return true
}
