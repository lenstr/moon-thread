package main

import "core:fmt"
import "core:math"
import la "core:math/linalg"
import "core:os"
import "gpu"

HERO :: 1
STAFF :: 2
RAY :: 3
JELLY_START :: 4
WHALE :: JELLY_START + JELLIES
LEVIATHAN :: WHALE + 1
TURTLE :: LEVIATHAN + 1
HATCHLING :: TURTLE + 1
MANTA :: HATCHLING + 1
OBJECTS :: MANTA + 1
MARKS :: PEARLS + GATE_COUNT + 2 * NOTES + 3
FISH_ID :: OBJECTS

// Frame layout shared with ocean.wgsl. All members start on a vec4 boundary.
Frame :: struct {
	world_clip: Mat4,
	eye_time:   V4,
	right:      V4,
	up:         V4,
	forward:    V4,
	hero:       V4,
	star:       V4,
	goal:       V4,
	pulse:      V4,
	state:      V4,
	linked:     V4,
	model:      [OBJECTS]Mat4,
	light_clip: Mat4,
	school_position: [FISH]V4,
	school_motion: [FISH]V4,
	marks: [MARKS]V4,
	travel, compass, atlas, discoveries, motion: V4,
	secrets, echo, gifts, harp, accents: V4,
	map_icons: V4,
}
#assert(size_of(Frame) <= gpu.UNIFORM_BYTES)

transform :: proc(p: V3, yaw: f32, pitch: f32 = 0, scale: f32 = 1) -> Mat4 {
	return la.matrix4_translate_f32(p) *
	       la.matrix4_rotate_f32(yaw, {0, 1, 0}) *
	       la.matrix4_rotate_f32(pitch, {1, 0, 0}) *
	       la.matrix4_scale_f32({scale, scale, scale})
}

make_camera :: proc(f: ^Frame, eye, target: V3, width, height: u32, fov: f32, time: f32) {
	forward := la.normalize(target - eye)
	right := la.normalize(la.cross(forward, V3{0, 1, 0}))
	up := la.cross(right, forward)
	f.eye_time = {eye.x, eye.y, eye.z, time}
	f.right = {right.x, right.y, right.z, f32(width)}
	f.up = {up.x, up.y, up.z, f32(height)}
	f.forward = {forward.x, forward.y, forward.z, math.tan(fov * 0.5)}
	near, far := f32(0.055), f32(320)
	projection: Mat4
	projection[0, 0] = f32(height) / f32(width) / f.forward.w
	projection[1, 1] = 1 / f.forward.w
	projection[2, 2] = far / (near - far)
	projection[2, 3] = near * projection[2, 2]
	projection[3, 2] = -1
	f.world_clip = projection * la.matrix4_look_at_f32(eye, target, {0, 1, 0})
}

populate_frame :: proc(
	f: ^Frame, g: ^Game, width, height: u32, mode: int, hud: bool, offset: f32 = 0,
) {
	t := (f32(g.tick) + offset) * TICK
	waking := g.phase == .Waking || g.phase == .Answer
	sway := 0.048 * math.sin(t * 1.65)
	p := g.player + V3{0, sway, 0}
	p.y -= 0.155 * (1 - ease((t - 0.21) * 1.15))
	a := g.yaw
	side := V3{math.cos(a), 0, -math.sin(a)}
	back := V3{math.sin(a), 0, math.cos(a)}
	swim := ease((f32(g.tick - g.swim_tick) + offset) / 80) if !waking else f32(0)
	finale := ease((f32(g.tick - g.home_tick) + offset) / 152) if g.phase == .Home else f32(0)
	follow_camera(f, g, side, back, swim, finale, width, height, t)
	f.light_clip = shadow_camera(p)
	f.model[0] = la.matrix4_translate_f32({})
	// A wide loop over the valley, well above the smaller fish.
	whale_angle := (t - 9.65) * 0.147
	whale_center := whale_position(t)
	whale_yaw := math.atan2(-10.8 * math.cos(whale_angle), 6.05 * math.sin(whale_angle))
	f.model[WHALE] = transform(whale_center, whale_yaw, 0.06 * math.cos(t*0.69))
	deep, drift, pitch := leviathan_pose(t)
	f.model[LEVIATHAN] = transform(deep, drift, pitch)
	tilt := clamp(g.velocity.y * 0.09 - la.length(g.velocity.xz) * 0.115, -0.75, 0.45)
	tilt += (-.31 - tilt) * ease(g.mount)
	f.model[HERO] = transform(p, g.heading, tilt + 0.045 * math.sin(t * 1.7))
	place_manta(f, g, p, t)
	f.accents.w = f32(gpu.ray_spacing(width, height))
	f.model[STAFF] = f.model[HERO]
	pickup := ease((f32(g.tick - g.pickup_tick) + offset) / 38) if g.pickup_tick > 0 else f32(0)
	if pickup < 1 {
		hand := (f.model[HERO] * V4{STAR.x, STAR.y, STAR.z, 1}).xyz
		pos := WAND + (hand - WAND) * pickup
		pos.y += 0.70 * math.sin(pickup * math.PI)
		yaw := 1.25 + pickup * (g.heading + 2 * math.PI - 1.25)
		f.model[STAFF] = transform(pos, yaw, -0.18 * (1 - pickup) + tilt * pickup)
		f.model[STAFF] *= la.matrix4_translate_f32(-STAR)
	}
	bob := 0.14 * math.sin(t * 2.55)
	shore := V3{1.02, 1.24 + bob, 0.52}
	alongside := p + side * 1.48 + V3{0, bob - 0.29, 0} - back * (0.70 + 0.7 * math.sin(t*0.9))
	ray := shore + swim * (alongside - shore)
	ray_yaw := -3.65 * (1 - swim) + g.heading * swim
	f.model[RAY] = transform(ray, ray_yaw + math.sin(t * 1.9) * 0.17, 0.065 * math.sin(t * 3.2), 1.04)
	mother := chart.mother + V3{1.8 * math.sin(.32*t), .56 * math.sin(.81*t), .94 * math.sin(.51*t)}
	f.model[TURTLE] = transform(mother, 2.26 + .43 * math.sin(.32*t), .09 * math.cos(t), 2.35)
	f.model[HATCHLING] = transform(g.child_pos, g.child_yaw, -.12 + .085 * math.sin(2*t), .85)
	f.hero = {p.x, p.y, p.z, f32(g.phase)}
	f.star = f.model[STAFF] * V4{STAR.x, STAR.y, STAR.z, 1}
	f.star.w = g.pulse
	next := destination(g)
	f.goal = {next.x, next.y, next.z, finale}
	if g.map_open {
		f.map_icons.xy = atlas_point(g.player)
		f.map_icons.zw = course_icon(g, next)
	}
	f.pulse = {g.pulse_start.x, g.pulse_start.y, g.pulse_start.z, g.pulse}
	caption := prompt(g) if (hud || g.map_open) && mode == 0 else 0
	f.state = {f32(mode), f32(lights(g)), f32(caption), la.length(g.velocity)}
	f.linked = {
		f32(int(g.linked[0])), f32(int(g.linked[1])), f32(int(g.linked[2])), swim,
	}

	for i in 0 ..< JELLIES {
		k := f32(i)
		size := f32(0.55) + 0.4 * (1 + math.sin(k * 14.2))
		if i < STITCHES {
			size = 2.48
		} else if i >= JELLIES - WEAVERS {
			size = 10.74
		}
		f.model[JELLY_START + i] = transform(jelly_pos(i, t), k + t * 0.14, 0.13 * math.cos(k + t), size)
	}
	prepare_exploration(f, g)
	for fish, i in g.school.fish {
		f.school_position[i].xyz = fish.position
		f.school_position[i].w = fish.scale
		f.school_motion[i].xyz = fish.velocity
		f.school_motion[i].w = fish.phase
	}
}

place_manta :: proc(f: ^Frame, g: ^Game, hero: V3, time: f32) {
	wake := ease(g.mount)
	f.accents = {}
	f.gifts = {f32(int(g.manta_bond)), wake, f32(int(g.crystal)), f32(tally(g.strings[:]))}
	if !g.manta_bond {
		perch := chart.manta + V3{0, .21 * math.cos(1.46 * time), 0}
		f.model[MANTA] = transform(perch, -.79 + .18 * math.sin(time * .71))
	} else if wake > 0 {
		pos := hero - V3{0, 1.11, 0}
		pitch := clamp(.027 * g.velocity.y, -.29, .29)
		f.model[MANTA] = transform(pos, g.heading, pitch, wake)
		side := V3{math.cos(g.heading), 0, -math.sin(g.heading)} * 3.94
		for i in 0 ..< 2 {
			edge := pos - side if i == 0 else pos + side
			wing := line_of_sight(pos, edge, .15)
			f.accents[1 + i] = 1 - ease(la.length(wing - pos) / 3.94)
		}
	} else {
		f.model[MANTA] = transform(hero, 0, 0, 0)
	}
}

pack_mark :: proc(position: V3, done: bool) -> V4 {
	return {position.x, position.y, position.z, f32(int(done))}
}

pack_marks :: proc(output: []V4, positions: ^[$N]V3, flags: ^[N]bool) {
	marks := soa_zip(position = positions[:], done = flags[:])
	for mark, i in marks {
		output[i] = pack_mark(mark.position, mark.done)
	}
}

prepare_exploration :: proc(f: ^Frame, g: ^Game) {
	SEAL_START :: PEARLS + GATE_COUNT
	CHIME_START :: SEAL_START + NOTES
	pack_marks(f.marks[:PEARLS], &chart.pearls, &g.pearls)
	pack_marks(f.marks[PEARLS:SEAL_START], &chart.gates, &g.gates)
	pack_marks(f.marks[SEAL_START:CHIME_START], &chart.seals, &g.seals)
	for p, i in chart.chimes {
		played := g.lit[.Chimes]
		for j in 0 ..< g.tune {
			played = played || i == SONG[j]
		}
		f.marks[CHIME_START + i] = pack_mark(p, played)
	}
	f.marks[MARKS - 3] = pack_mark(chart.conch, g.lit[.Spiral])
	f.marks[MARKS - 2] = pack_mark(g.child_pos, g.lit[.Turtles] || g.escorting)
	f.marks[MARKS - 1] = pack_mark(chart.mother, g.lit[.Turtles])
	total := tally(g.pearls[:])
	charges := int(g.recharge[0] == 0) + int(total >= 3 && g.recharge[1] == 0)
	hint := ease(f32(g.sonar) / 58)
	if g.pin != 0 || g.escorting {
		hint = 1
	}
	f.travel = {f32(total), f32(charges), f32(g.dash) / DASH_TICKS, hint}
	f.compass = {g.yaw, g.lift, f32(g.quiet) / 165, f32(g.pin)}
	f.atlas = {f32(int(g.map_open)), f32(g.selection), 0, f32(g.color)}
	for owned, i in g.dyes {
		if owned {
			f.atlas.z += f32(int(1) << uint(i))
		}
	}
	f.discoveries = {}
	for site in Site {
		weight := f32(int(1) << uint(site))
		if g.lit[site] {
			f.discoveries.x += weight
		}
		if g.found[site] {
			f.discoveries.y += weight
		}
	}
	f.discoveries.z = f32(int(g.escorting))
	f.discoveries.w = f32(g.tune)
	f.secrets = {
		f32(int(g.shortcuts[0])), f32(int(g.shortcuts[1])),
		f32(int(g.whale_song)), f32(int(g.deep_song)),
	}
	gain := ease(1 - f32(g.tick - g.song_tick) / 270) if g.song_tick > 0 else f32(0)
	f.echo = {g.echo.x, g.echo.y, g.echo.z, gain}
	f.motion = {g.velocity.x, g.velocity.y, g.velocity.z, f32(g.sonar) / f32(sonar_duration(g))}
	f.harp = {chart.harp.x, chart.harp.y, chart.harp.z, 0}
	for wire, i in harp_strings(g) {
		bit := f32(int(1) << uint(i))
		if wire.struck {
			f.harp.w += bit
		}
		if wire.last_touch > 0 && wire.last_touch + 45 > g.tick {
			f.accents.x += bit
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

// Only used while baking the static GPU buffers on scene load.
Builder :: struct {
	verts: [dynamic]gpu.Vertex,
	solid, glass: [dynamic]u32,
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
	return true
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

load_grove :: proc(b: ^Builder, r: ^gpu.Renderer) -> bool {
	bytes, err := os.read_entire_file("assets/grove.mesh", context.allocator)
	if err != nil {
		return false
	}
	defer delete(bytes)
	data := bytes
	for &model, i in r.world.models {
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
	return gpu.register_plants(r, counts, poses)
}

load_world :: proc(r: ^gpu.Renderer) -> bool {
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
	b: Builder
	defer delete(b.verts)
	defer delete(b.solid)
	defer delete(b.glass)
	if !assemble(&b, &r.world, ocean, actors) {
		return false
	}
	if !place_file(&b, "assets/hud.mesh", 0) {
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
	place(&b, school, FISH_ID)
	if !load_grove(&b, r) {
		return false
	}
	gpu.upload(r, b.verts[:], b.solid[:], opaque)
	r.indices = end_of_scene
	r.fish_first_index = end_of_scene
	r.fish_index_count = u32(len(school.solid))
	r.fish_instances = FISH
	triangles := (end_of_scene + FISH * r.fish_index_count) / 3
	for &cell in r.world.cells {
		for span, i in cell.plants {
			triangles += span.count * r.world.models[i].count / 3
		}
	}
	fmt.eprintln("scene:", len(b.verts), "vertices,", triangles, "triangles before culling")
	return true
}

shadow_camera :: proc(p: V3) -> Mat4 {
	center := p + V3{0, 0, -4}
	sun := center + V3{0.353, 0.842, -0.408} * 42
	ortho: Mat4
	ortho[0, 0] = 1.0 / 14
	ortho[1, 1] = 1.0 / 14
	ortho[2, 2] = -1.0 / 85
	ortho[3, 3] = 1
	return ortho * la.matrix4_look_at_f32(sun, center, {0, 1, 0})
}
