#+build !js

package main

import "core:fmt"
import "core:math"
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

write_asset :: proc(name: string, bytes: []byte, directory := "build/web-raw") -> bool {
	path := fmt.tprintf("%s/%s", directory, name)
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

store_vectors :: proc(vertices: []gpu.Vertex) {
	for &v in vertices {
		for i in 0 ..< 3 {
			v.position[i] = transmute(f32)i32(math.round(v.position[i] * POSITION_SCALE))
			v.normal[i] = transmute(f32)i32(math.round(v.normal[i] * NORMAL_SCALE))
		}
	}
}

matches_model :: proc(original, result: []gpu.Vertex) -> bool {
	if len(original) != len(result) {
		return false
	}
	for v, i in original {
		decoded := result[i]
		if !(max_component(v.position - decoded.position) <= .5 / POSITION_SCALE &&
		     max_component(v.normal - decoded.normal) <= .5 / NORMAL_SCALE) ||
		   v.uv != decoded.uv || v.tint != decoded.tint || v.data != decoded.data {
			return false
		}
	}
	return true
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
		decoded := scratch[:len(words)]
		when T == gpu.Vertex {
			copy(decoded, words)
			model := ([^]gpu.Vertex)(raw_data(decoded))[:len(words) / components]
			store_vectors(model)
			pack_mesh_block(output, decoded, components)
		} else {
			pack_mesh_block(output, words, components)
		}
		unpack_mesh_block(decoded, output, components)
		valid: bool
		when T == gpu.Vertex {
			restore_vectors(model)
			original := ([^]gpu.Vertex)(raw_data(words))[:len(model)]
			valid = matches_model(original, model)
		} else {
			valid = slice.equal(words, decoded)
		}
		if !valid {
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
	case SINGER_START ..< SINGER_START + SINGERS:
		// The hair streams behind the shoulders and the hands pivot at each sleeve.
		return distance + .35
	case OBJECTS ..< FISH_ID:
		return distance + .18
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
			if model >= FISH_ID || list.count == gpu.MAX_ACTORS {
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

index_scene_actors :: proc(index: ^gpu.Actor_Index, b: ^Builder, scene: ^gpu.Geometry) -> bool {
	index^ = {}
	if !index_actors(&index.opaque, b, scene.world.terrain_count, scene.opaque_count) ||
	   !index_actors(&index.glass, b, scene.opaque_count, scene.indices) {
		fmt.eprintln("Invalid animated model ranges")
		return false
	}
	return true
}

// Run only in the build tool. The browser uploads these buffers directly,
// without holding every source mesh or voxelizing the rocks on the main thread.
bake_geometry :: proc(native := false) -> bool {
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
	if !index_scene_actors(&layout.actors, &builder, &layout.base) {
		return false
	}
	// Sand heights travel with the reef. Only the rock lookup and the
	// pages it actually references are needed here, including page zero.
	start :: int(offset_of(Terrain, pages))
	used := int(offset_of(Terrain, bits)) + (terrain.used + 1) * size_of(terrain.bits[0])
	if native {
		// Save the full-precision mesh before web quantization rewrites it.
		scene := Native_Scene{
			layout = layout,
			vertices = u32(len(builder.verts)),
			indices = u32(len(builder.solid)),
			plants = u32(len(builder.plants)),
			rock_pages = u32(terrain.used + 1),
		}
		return write_asset("geometry", mem.ptr_to_bytes(&scene), "build/scene") &&
		       write_asset("terrain", mem.ptr_to_bytes(&baked)[:used], "build/scene") &&
		       write_asset("vertices", mem.slice_to_bytes(builder.verts[:]), "build/scene") &&
		       write_asset("indices", mem.slice_to_bytes(builder.solid[:]), "build/scene") &&
		       write_asset("plants", mem.slice_to_bytes(builder.plants), "build/scene")
	}
	if !write_asset("terrain", mem.ptr_to_bytes(&baked)[start:used]) ||
	   !write_asset("geometry", mem.ptr_to_bytes(&layout)) ||
	   !write_vertices(builder.verts[:]) ||
	   !write_mesh("indices", builder.solid[:]) ||
	   !write_asset("plants", mem.slice_to_bytes(builder.plants)) {
		return false
	}
	return true
}

bake_web :: proc() -> bool {
	all := len(os.args) == 1
	if !all && os.args[1] == "native" {
		return bake_geometry(native = true)
	}
	if !all && os.args[1] == "geometry" {
		return bake_geometry()
	}
	if all && !bake_geometry() {
		return false
	}
	for path, i in MATERIAL_PATHS {
		name := fmt.tprintf("material-%d", i)
		if !all && os.args[1] != name {
			continue
		}
		data := gpu.bake_material(path)
		defer delete(data)
		if len(data) == 0 || !write_asset(name, data, "build/scene") {
			return false
		}
		if !all {
			return true
		}
	}
	return all
}
