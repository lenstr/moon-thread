#+build !js

package main

import "core:fmt"
import "core:math"
import "core:mem"
import vmem "core:mem/virtual"
import la "core:math/linalg"
import "core:os"
import "gpu"

index_reef :: proc(reef: Mesh) {
	index_floor(reef.vertices)
	for i := 0; i < len(reef.solid); i += 3 {
		a := reef.vertices[reef.solid[i]]
		// In the static reef, material 0 is the city's glazed masonry.
		if a.data.x != 8 && a.data.x != 0 {
			continue
		}
		b := reef.vertices[reef.solid[i+1]]
		c := reef.vertices[reef.solid[i+2]]
		if la.length(a.position.xz - SEA_CENTER) < SEA_RADIUS + 17 {
			mark_triangle(a.position, b.position, c.position)
		}
	}
}

Mesh :: struct {
	vertices: []gpu.Vertex,
	solid, glass: []u32,
}

read_mesh :: proc(bytes: ^[]byte) -> (mesh: Mesh, ok: bool) {
	if len(bytes^) < 12 {
		return
	}
	counts := (^ [3]u32)(raw_data(bytes^))^
	v, s, a := int(counts[0]), int(counts[1]), int(counts[2])
	end := 12 + v * size_of(gpu.Vertex) + (s + a) * size_of(u32)
	if end > len(bytes^) || v == 0 || s % 3 != 0 || a % 3 != 0 {
		return
	}
	mesh.vertices = ([^]gpu.Vertex)(raw_data(bytes^[12:]))[:v]
	indices := ([^]u32)(raw_data(bytes^[12 + v * size_of(gpu.Vertex):]))[:s+a]
	for index in indices {
		if int(index) >= v {
			return
		}
	}
	mesh.solid = indices[:s]
	mesh.glass = indices[s:]
	bytes^ = bytes^[end:]
	return mesh, true
}

// Only used while baking the static GPU buffers at build time.
Builder :: struct {
	verts: [dynamic]gpu.Vertex,
	solid, glass: [dynamic]u32,
	plants: []V4,
}

place :: proc(b: ^Builder, mesh: Mesh, id: int) {
	base := u32(len(b.verts))
	append(&b.verts, ..mesh.vertices)
	for &vertex in b.verts[base:] {
		tag := STAFF if id == HERO && vertex.data.w == 1 else id
		vertex.data.w = f32(tag)
	}
	for i in mesh.solid {
		append(&b.solid, i + base)
	}
	for i in mesh.glass {
		append(&b.glass, i + base)
	}
}

quad :: proc(b: ^Builder, material: f32, pos: V3, size: f32, seed: f32, solid := false) {
	base := u32(len(b.verts))
	corners := [4][2]f32{{-1, -1}, {1, -1}, {1, 1}, {-1, 1}}
	for corner in corners {
		append(&b.verts, gpu.Vertex{
			position = pos, normal = {0, 1, 0}, uv = corner,
			tint = {1, 1, 1, 1}, data = {material, size, seed, 0},
		})
	}
	indices := &b.solid if solid else &b.glass
	append(indices, base, base+1, base+2, base, base+2, base+3)
}

assemble :: proc(b: ^Builder, world: ^gpu.Landscape, ocean, actors: []byte) -> bool {
	reef_data, actor_data := ocean, actors
	reef, reef_ok := read_mesh(&reef_data)
	hero, hero_ok := read_mesh(&actor_data)
	ray, ray_ok := read_mesh(&actor_data)
	jelly, jelly_ok := read_mesh(&actor_data)
	if !reef_ok || !hero_ok || !ray_ok || !jelly_ok {
		return false
	}
	reserve(&b.verts, len(reef.vertices) + len(hero.vertices) + len(ray.vertices) +
	        JELLIES * len(jelly.vertices) + gpu.SWARM_COUNT * 4 + 500000)
	reserve(&b.solid, 6 * cap(b.verts))
	reserve(&b.glass, 6 * len(jelly.vertices) * JELLIES + 200000)
	index_reef(reef)
	place(b, reef, 0)
	gpu.partition(world, b.verts[:], b.solid[:])
	if !place_file(b, "assets/whale.mesh", WHALE) {
		return false
	}
	if !place_file(b, "assets/leviathan.mesh", LEVIATHAN) {
		return false
	}
	if !place_file(b, "assets/turtle.mesh", TURTLE) || !place_file(b, "assets/turtle.mesh", HATCHLING) {
		return false
	}
	if !place_file(b, "assets/manta.mesh", MANTA) {
		return false
	}
	for path, i in ([SINGERS]string{"assets/cora.mesh", "assets/lila.mesh"}) {
		if !place_file(b, path, SINGER_START + i) {
			return false
		}
	}
	if !place_file(b, "assets/lens.mesh", LENS) {
		return false
	}
	if !load_wildlife(b) {
		return false
	}
	for i in 0 ..< JELLIES {
		place(b, jelly, JELLY_START + JELLIES - 1 - i)
	}
	place(b, ray, RAY)
	place(b, hero, HERO)
	quad(b, 11, {}, 1, 0, true)
	for i in 0 ..< 4100 {
		k := f32(i)
		p := V3{18 * math.sin(k * 83.44), 16 * math.cos(k * 37.44), 18 * math.sin(k * 54.23)}
		quad(b, 12, p, 0.007 + 0.02 * math.pow(math.sin(k * 2.76), 8), k)
	}
	for p in chart.vents {
		for i in 0 ..< 640 {
			k := f32(i)
			quad(b, 17, p, 0.037 + 0.081 * math.pow(math.sin(k * 5.23), 4), k)
		}
	}
	for i in 0 ..< 1560 {
		quad(b, 31, {SEA_CENTER.x, 0, SEA_CENTER.y}, SEA_RADIUS, f32(i))
	}
	for p, i in chart.city.lamps {
		for j in 0 ..< 96 {
			quad(b, 33, p, f32(i), f32(j))
		}
	}
	for i in 0 ..< WEAVERS {
		for j in 0 ..< 440 {
			quad(b, 30, {}, f32(i), f32(j))
		}
	}
	for i in 0 ..< 680 {
		quad(b, 27, chart.manta, 0, f32(i))
	}
	for i in 0 ..< STRINGS {
		for j in 0 ..< 103 {
			quad(b, 28, chart.harp, f32(i), f32(j))
		}
	}
	for i in 0 ..< 256 {
		quad(b, 29, chart.cavern, 0, f32(i))
	}
	for p, i in chart.passages {
		for j in 0 ..< 270 {
			quad(b, 25, p, f32(i), f32(j))
		}
	}
	for i in 0 ..< 580 {
		quad(b, 26, {}, 0, f32(i))
	}
	for i in 0 ..< MARKS {
		quad(b, 22, {}, 1, f32(i))
		for j in 0 ..< 49 {
			quad(b, 23, {}, f32(j), f32(i))
		}
	}
	for i in 0 ..< 138 {
		quad(b, 24, {}, 0, f32(i))
	}
	for i in 0 ..< gpu.SWARM_COUNT {
		quad(b, 18, {}, 0.024, f32(i))
	}
	for i in 0 ..< 380 {
		quad(b, 13, {}, 0, f32(i) / 379)
	}
	for i in 0 ..< 400 {
		quad(b, 19, {}, 0, f32(i))
	}
	quad(b, 14, {}, 0.55, 0)
	for i in 0 ..< STITCHES {
		quad(b, 15, {}, 2.25, f32(i))
	}
	quad(b, 16, BEACON, 5, 0)
	for i in 0 ..< 930 {
		quad(b, 21, BEACON, 0, f32(i))
	}
	for i in 0 ..< SINGERS {
		for j in 0 ..< 112 {
			quad(b, 32, {}, f32(i), f32(j) / 111)
		}
	}
	return true
}

load_wildlife :: proc(b: ^Builder) -> bool {
	bytes, err := os.read_entire_file("assets/wildlife.mesh", context.allocator)
	if err != nil {
		return false
	}
	defer delete(bytes)
	data := bytes
	for i in 0 ..< gpu.WILD_COUNT {
		mesh, ok := read_mesh(&data)
		if !ok || len(mesh.solid) == 0 || len(mesh.glass) != 0 {
			return false
		}
		place(b, mesh, OBJECTS + i)
	}
	return len(data) == 0
}

place_file :: proc(b: ^Builder, path: string, id: int) -> bool {
	bytes, err := os.read_entire_file(path, context.allocator)
	if err != nil {
		return false
	}
	defer delete(bytes)
	data := bytes
	mesh, ok := read_mesh(&data)
	if !ok || len(data) != 0 {
		return false
	}
	place(b, mesh, id)
	return true
}

load_grove :: proc(b: ^Builder, world: ^gpu.Landscape) -> bool {
	bytes, err := os.read_entire_file("assets/grove.mesh", context.allocator)
	if err != nil {
		return false
	}
	defer delete(bytes)
	data := bytes
	for &model, i in world.models {
		plant, valid := read_mesh(&data)
		if !valid || len(plant.glass) > 0 {
			return false
		}
		model = {u32(len(b.solid)), u32(len(plant.solid))}
		place(b, plant, FISH_ID + 1 + i)
	}
	size :: size_of([gpu.SPECIES]u32)
	if len(data) < size || (len(data) - size) % size_of(V4) != 0 {
		return false
	}
	counts := (^ [gpu.SPECIES]u32)(raw_data(data))^
	points := data[size:]
	poses := ([^]V4)(raw_data(points))[:len(points)/size_of(V4)]
	if !gpu.register_plants(world, counts, poses) {
		return false
	}
	b.plants = make([]V4, len(poses))
	copy(b.plants, poses)
	return true
}

release_builder :: proc(b: ^Builder) {
	delete(b.verts)
	delete(b.solid)
	delete(b.glass)
	delete(b.plants)
}

build_geometry :: proc(b: ^Builder, layout: ^gpu.Geometry) -> bool {
	ocean, err := os.read_entire_file("assets/reef.mesh", context.allocator)
	if err != nil {
		return false
	}
	defer delete(ocean)
	actors, actor_err := os.read_entire_file("assets/characters.mesh", context.allocator)
	if actor_err != nil {
		return false
	}
	defer delete(actors)
	fish, fish_err := os.read_entire_file("assets/fish.mesh", context.allocator)
	if fish_err != nil {
		return false
	}
	defer delete(fish)
	if !assemble(b, &layout.world, ocean, actors) {
		return false
	}
	opaque := u32(len(b.solid))
	append(&b.solid, ..b.glass[:])
	// One indexed fish mesh, drawn with a different pose per instance.
	school_bytes := fish
	school, fish_ok := read_mesh(&school_bytes)
	if !fish_ok || len(school.glass) != 0 || len(school_bytes) != 0 {
		return false
	}
	end_of_scene := u32(len(b.solid))
	place(b, school, FISH_ID)
	if !load_grove(b, &layout.world) {
		return false
	}
	layout.opaque_count = opaque
	layout.indices = end_of_scene
	layout.fish_first_index = end_of_scene
	layout.fish_index_count = u32(len(school.solid))
	layout.fish_instances = FISH
	triangles := (end_of_scene + FISH * layout.fish_index_count) / 3
	for &cell in layout.world.cells {
		for span, i in cell.plants {
			triangles += span.count * layout.world.models[i].count / 3
		}
	}
	fmt.eprintln("scene:", len(b.verts), "vertices,", triangles, "triangles before culling")
	return true
}

// Fixed-width sizes are recorded by the same baker that writes the buffers.
// No pointers, handles or platform-sized fields cross the file boundary.
Native_Scene :: struct {
	layout: Web_Geometry,
	vertices, indices, plants, rock_pages: u32,
}

terrain_mapping: []byte

unload_world :: proc() {
	terrain = {sand = &baked.sand, pages = &baked.pages, bits = baked.bits[:]}
	vmem.unmap_file(terrain_mapping)
	terrain_mapping = nil
}

load_world :: proc(r: ^gpu.Renderer) -> bool {
	scene: Native_Scene
	if !gpu.read_exact("build/scene/geometry", mem.ptr_to_bytes(&scene)) {
		return false
	}
	r.geometry = scene.layout.base
	r.actors.index = scene.layout.actors
	if scene.vertices == 0 || scene.indices % 3 != 0 || scene.indices < r.indices ||
	   scene.plants == 0 || scene.plants > gpu.PLANT_COUNT ||
	   scene.rock_pages <= 1 || scene.rock_pages > len(Rock_Masks) ||
	   r.indices <= r.opaque_count || r.world.terrain_count > r.opaque_count ||
	   r.fish_instances != FISH || r.fish_first_index != r.indices ||
	   r.fish_index_count > scene.indices - r.indices {
		return false
	}
	r.visible = new(gpu.Visible_Scene)
	r.visible.index = scene.layout.reef
	plants := r.visible.plants.poses[:scene.plants]
	if !gpu.read_exact("build/scene/plants", mem.slice_to_bytes(plants)) {
		return false
	}
	if !gpu.load_buffers(r, scene.vertices, scene.indices, plants) {
		return false
	}
	// A mapped field faults in only the collision pages visited on this route.
	data, err := vmem.map_file("build/scene/terrain", {.Read})
	if err != .None {
		return false
	}
	end := int(offset_of(Terrain, bits)) + int(scene.rock_pages) * size_of(Rock_Page)
	if len(data) != end || !bind_terrain(data[offset_of(Terrain, pages):]) {
		vmem.unmap_file(data)
		return false
	}
	terrain_mapping = data
	terrain.sand = (^Sand)(raw_data(data))
	return true
}
