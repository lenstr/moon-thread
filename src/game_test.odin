#+build !js

package main

import "core:math"
import la "core:math/linalg"
import "core:mem"
import "core:os"
import "core:testing"
import sdl "deps:sdl3"
import "gpu"

@(test)
light_grid_covers_physical_pixels :: proc(t: ^testing.T) {
	sizes := [?][2]u32{
		{320, 180}, {1216, 684}, {1920, 1080}, {1931, 1097}, {2560, 1440},
		{1441, 2561}, {3456, 2234}, {3839, 2159}, {3840, 2160}, {6016, 3384},
	}
	g := wakeup()
	for size in sizes {
		frame: Frame
		populate_frame(&frame, &g, size.x, size.y, 0, true)
		spacing := u32(frame.accents.w)
		grid := gpu.ray_grid(size.x, size.y)
		for extent, axis in size {
			testing.expect(t, (grid[axis] - 1) * spacing < extent)
			testing.expect(t, grid[axis] * spacing >= extent)
		}
	}
	testing.expect(t, gpu.ray_grid(3840, 2160) == [2]u32{960, 540})
	testing.expect(t, gpu.ray_grid(320, 180) == [2]u32{320, 180})
	frame: Frame
	populate_frame(&frame, &g, 769, 1357, 0, true, mobile = true)
	testing.expect(t, frame.accents.w == 3)
	testing.expect(t, gpu.ray_grid(769, 1357, true) == [2]u32{257, 453})
}

@(test)
keyboard_directions :: proc(t: ^testing.T) {
	held :: proc(codes: ..sdl.Scancode) -> V3 {
		keys: [512]bool // SDL_SCANCODE_COUNT
		for code in codes {
			keys[code] = true
		}
		return keyboard_movement(raw_data(keys[:]))
	}

	bindings := [?]struct {
		letter, arrow: sdl.Scancode,
		direction: V3,
	}{
		{.W, .UP,    { 0, 0, -1}},
		{.S, .DOWN,  { 0, 0,  1}},
		{.A, .LEFT,  {-1, 0,  0}},
		{.D, .RIGHT, { 1, 0,  0}},
	}
	for binding in bindings {
		testing.expect(t, held(binding.letter) == binding.direction)
		testing.expect(t, held(binding.arrow) == binding.direction)
		testing.expect(t, held(binding.letter, binding.arrow) == binding.direction)
	}

	testing.expect(t, held(.UP, .LEFT) == held(.W, .A))
	testing.expect(t, held(.W, .RIGHT, .SPACE) == V3{1, 1, -1})
	testing.expect(t, held(.DOWN, .A, .C) == V3{-1, -1, 1})
	testing.expect(t, held(.W, .DOWN, .A, .RIGHT) == V3{})
}

// Always use the authored collision geometry for the two reference journeys.
// The built-in CPU test runner uses a single thread.
load_test_reef :: proc(t: ^testing.T) -> bool {
	if terrain.used != 0 {
		return true
	}
	bytes, err := os.read_entire_file("assets/reef.mesh", context.allocator)
	if !testing.expect(t, err == nil) {
		return false
	}
	defer delete(bytes)
	data := bytes
	reef, ok := read_mesh(&data)
	if !testing.expect(t, ok) {
		return false
	}
	index_reef(reef)
	return testing.expect(t, terrain.used > 0 && terrain.used < len(terrain.bits))
}

@(test)
replay_to_observatory :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	for route in 0 ..< 2 {
		g := wakeup()
		g.demo.deep = route == 1
		heard: [Sound]int
		visited: [Phase]bool
		previous := 0
		for _ in 0 ..< 5550 {
			step(&g, {}, true)
			visited[g.phase] = true
			for event in g.events {
				heard[event] += 1
			}
			g.events = {}
			testing.expect(t, lights(&g) >= previous && lights(&g) <= previous + 1)
			previous = lights(&g)
		}
		for value in visited {
			testing.expect(t, value)
		}
		for lit, site in g.lit {
			testing.expectf(t, lit == (int(site) / 3 == route), "route %d, site %v", route, site)
		}
		testing.expect(t, g.phase == .Home && g.beacon_lit && lights(&g) == 3)
		testing.expect(t, heard[.Whale] >= 1 && heard[.Deep] >= 1)
		testing.expect(t, heard[.Star] >= 5 && heard[.Call] >= 6 && heard[.Voice] == 1)
	}
}

@(test)
two_bells_and_reply :: proc(t: ^testing.T) {
	g := wakeup()
	for i in 1 ..= 80 {
		tick(&g, {})
		testing.expect(t, (.Call in g.events) == (i == 40 || i == 63))
		g.events = {}
	}
	testing.expect(t, g.phase == .Answer)
	tick(&g, {action = true})
	testing.expect(t, .Star in g.events && g.phase == .Swim)
	g.events = {}
	for _ in 0 ..< 53 {
		tick(&g, {})
	}
	testing.expect(t, g.events == {.Voice})
}

@(test)
no_distant_or_duplicate_pickup :: proc(t: ^testing.T) {
	g := wakeup()
	g.phase = .Swim
	tick(&g, {action = true})
	testing.expect(t, tally(g.linked[:]) == 0)
	g.player = chart.moons[0]
	tick(&g, {action = true})
	testing.expect(t, tally(g.linked[:]) == 0)
	for _ in 0 ..< 135 {
		tick(&g, {action = true})
	}
	testing.expect(t, tally(g.linked[:]) == 1 && g.linked[0])
	g.player = BEACON
	g.pulse = 0
	tick(&g, {action = true})
	testing.expect(t, g.phase == .Swim && tally(g.linked[:]) == 1)
}

@(test)
bounded_simulation_and_frame_storage :: proc(t: ^testing.T) {
	g := wakeup()
	scratch: Scratch
	mem.arena_init(&scratch.arena, scratch.bytes[:])
	context.temp_allocator = mem.arena_allocator(&scratch.arena)
	for i in 0 ..< 10000 {
		step(&g, {move = {1, -1, -1}, fast = true, look = {0.003, -0.02}}, i < 1800)
		f := new(Frame, context.temp_allocator)
		populate_frame(f, &g, 1280, 720, 0, true)
		valid := g.player.y >= floor_y(g.player) && la.length(g.velocity) < 27.1
		valid = valid && f.forward.w > 0 && !math.is_nan(f.world_clip[0, 0])
		testing.expect(t, valid)
		free_all(context.temp_allocator)
	}
	// An aligned allocation can include a few bytes of leading padding.
	testing.expect(t, scratch.arena.peak_used >= size_of(Frame))
	testing.expect(t, scratch.arena.peak_used < size_of(Frame) + mem.DEFAULT_ALIGNMENT)
}

@(test)
bad_mesh :: proc(t: ^testing.T) {
	bytes: [128]byte
	data := bytes[:]
	_, ok := read_mesh(&data)
	testing.expect(t, !ok)
	bytes[0] = 1
	bytes[4] = 3
	bytes[12 + size_of(gpu.Vertex)] = 1
	_, ok = read_mesh(&data)
	testing.expect(t, !ok)
}

@(test)
sound_mix :: proc(t: ^testing.T) {
	m: Mixer
	samples := [2]i16{5000, -5000}
	for &clip in m.sounds {
		clip.samples = samples[:]
	}
	reset_mix(&m)
	play_events(&m, {.Call, .Star, .Voice})
	mix_samples(&m)
	testing.expect(t, m.out[0] > m.out[2] && m.out[2] > 0 && m.out[3] < 0)
	testing.expect(t, m.voices[0].playing && m.voices[1].playing && !m.voices[2].playing)
	m.muted = true
	mix_samples(&m)
	testing.expect(t, m.out == {})
}

@(test)
school_scatter :: proc(t: ^testing.T) {
	still := wakeup()
	normal := still
	magic := still
	visitor := still
	center := still.school.position[0]
	magic.pulse_start = center
	magic.pulse = .9
	visitor.player = center
	for _ in 0 ..< 20 {
		step(&still, {}, false)
		step(&normal, {}, false)
		step(&magic, {}, false)
		step(&visitor, {}, false)
	}
	testing.expect(t, still.school.position == normal.school.position)
	testing.expect(t, still.school.velocity == normal.school.velocity)
	testing.expect(t, still.school.position != magic.school.position)
	testing.expect(t, still.school.velocity != visitor.school.velocity)
	testing.expect(t, still.school.position[FISH-1] == magic.school.position[FISH-1])
	for velocity in magic.school.velocity {
		testing.expect(t, la.length(velocity) < 5.21)
	}
}

@(test)
school_frame_matches_simulation :: proc(t: ^testing.T) {
	g := wakeup()
	step(&g, {}, false)
	frame: Frame
	populate_frame(&frame, &g, 1280, 720, 0, true)
	for fish, i in g.school.fish {
		pose := frame.school_position[i]
		motion := frame.school_motion[i]
		testing.expect(t, pose.xyz == fish.position && pose.w == fish.scale)
		testing.expect(t, motion.xyz == fish.velocity && motion.w == fish.phase)
	}
}

@(test)
free_swim :: proc(t: ^testing.T) {
	g := wakeup()
	if !load_test_reef(t) {
		return
	}
	for _ in 0 ..< 78 {
		step(&g, {}, false)
	}
	step(&g, {action = true}, false)
	for _ in 0 ..< 155 {
		step(&g, {move = {0, 0, -1}, fast = true}, false)
	}
	testing.expect(t, g.player.z < -20)
	for _ in 0 ..< 80 {
		step(&g, {move = {0, -1, 0}}, false)
	}
	testing.expect(t, g.player.y < -1)
	for _ in 0 ..< 140 {
		step(&g, {move = {0, 1, 0}}, false)
	}
	testing.expect(t, g.player.y > 2)
}

@(test)
pearls_in_open_water :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	for p, i in chart.pearls {
		testing.expectf(t, la.length(p.xz - SEA_CENTER) < SEA_RADIUS, "Outside boundary: %d", i)
		testing.expectf(t, p.y - floor_y(p) > .86 && !blocked(p), "Buried: %d at %v", i, p)
		// Try paths from clear water above the find, including a bend under an arch.
		arrived := false
		for j in 0 ..< 25 {
			a := f32(j) * 2.4
			radius := f32(j % 7) * 1.24
			near := p + V3{radius * math.cos(a), .5, radius * math.sin(a)}
			surface := V3{near.x, 23, near.z}
			if line_of_sight(surface, near, 0) != near || line_of_sight(near, p, 0) != p {
				continue
			}
			g := wakeup()
			g.phase = .Swim
			g.player = near
			for _ in 0 ..< 160 {
				delta := p - g.player
				tick(&g, {move = delta / max(1, la.length(delta))})
				if g.pearls[i] {
					arrived = true
					break
				}
			}
			if arrived {
				break
			}
		}
		testing.expectf(t, arrived, "No approach to pearl %d at %v", i, p)
	}
}

@(test)
curiosity_rewards :: proc(t: ^testing.T) {
	g := wakeup()
	g.phase = .Home
	g.velocity = {}
	swim_velocity(&g, {dash = true}, {1, 0, 0})
	testing.expect(t, g.dash == DASH_TICKS)
	g.dash = 0
	swim_velocity(&g, {dash = true}, {1, 0, 0})
	testing.expect(t, g.dash == 0)
	for p, i in chart.pearls {
		g.player = p
		collect_pearls(&g)
		collect_pearls(&g)
		testing.expect(t, tally(g.pearls[:]) == i + 1)
		if i == 2 {
			swim_velocity(&g, {dash = true}, {1, 0, 0})
			testing.expect(t, g.dash == DASH_TICKS)
			g.dash = 0
		}
	}
	g.player = {20, 10, 0}
	testing.expect(t, swim_velocity(&g, {fast = true}, {1, 0, 0}).x > 17)
	testing.expect(t, prompt(&g) == 32)
}

@(test)
exploration_marks_follow_journal :: proc(t: ^testing.T) {
	g := wakeup()
	g.player = chart.pearls[PEARLS - 1]
	collect_pearls(&g)
	g.player = chart.gates[0]
	visit_gates(&g)
	g.player = chart.seals[1]
	break_seals(&g)

	reset_dive(&g, g.book)
	frame: Frame
	prepare_exploration(&frame, &g)
	pearl := frame.marks[PEARLS - 1]
	gate := frame.marks[PEARLS]
	seal := frame.marks[PEARLS + GATE_COUNT + 1]
	testing.expect(t, pearl.xyz == chart.pearls[PEARLS - 1] && pearl.w == 1)
	testing.expect(t, gate.xyz == chart.gates[0] && gate.w == 1)
	testing.expect(t, seal.xyz == chart.seals[1] && seal.w == 1)
	testing.expect(t, frame.marks[0].w == 0 && frame.marks[PEARLS + 1].w == 0)
	testing.expect(t, frame.marks[PEARLS + GATE_COUNT].w == 0)
}

@(test)
order_and_wrong_note :: proc(t: ^testing.T) {
	g := wakeup()
	g.phase = .Swim
	g.player = chart.chimes[1]
	spell_near_site(&g)
	testing.expect(t, g.tune == 0 && !g.lit[.Chimes])
	for i in SONG {
		g.player = chart.chimes[i]
		spell_near_site(&g)
	}
	testing.expect(t, lights(&g) == 1 && g.lit[.Chimes])
	g.player = chart.conch
	for _ in 0 ..< 165 {
		listen(&g)
	}
	for p in chart.gates {
		g.player = p
		visit_gates(&g)
	}
	testing.expect(t, lights(&g) == 3 && g.phase == .Beacon)
	g.player = BEACON
	spell_near_site(&g)
	testing.expect(t, g.phase == .Home)
	for p in chart.moons {
		g.player = p
		spell_near_site(&g)
	}
	testing.expect(t, g.phase == .Home && lights(&g) == 4 && g.beacon_lit)
}

@(test)
atlas_waypoints :: proc(t: ^testing.T) {
	session := Session{game = wakeup()}
	g := &session.game
	g.phase = .Swim
	g.map_open = true
	atlas_key(g, .DOWN)
	testing.expect(t, g.selection == 1)
	atlas_key(g, .RETURN)
	testing.expect(t, g.pin == 1 && !g.map_open)
	testing.expect(t, destination(g) == site_goal(g, .Garden))
	g.map_open = true
	s := Screen{width = 1280, height = 720, dial = {{388, 343}, 246}}
	s.hits[.Wreck] = {700, 330, 400, 50}
	interface_click(&s, &session, {1800, 712}, {2560, 1440})
	testing.expect(t, g.pin == 4 && destination(g) == site_goal(g, .Wreck))
	g.map_open = true
	interface_click(&s, &session, {388, 343}, {1280, 720})
	testing.expect(t, g.pin == FREE_PIN && destination(g).xz == SEA_CENTER)
	g.map_open = true
	atlas_key(g, .X)
	testing.expect(t, g.pin == 0 && !g.map_open)
}

@(test)
journal_round_trip :: proc(t: ^testing.T) {
	temp := Archive{
		path = "build/test-atlas.json",
		pending = "build/test-atlas.pending",
		writable = true,
	}
	defer os.remove(temp.path)
	defer os.remove(temp.pending)
	book: Journal
	book.pearls[0] = true
	book.pearls[PEARLS - 1] = true
	book.met[int(Animal.Ray)] = true
	book.met[int(Animal.SeaSnake)] = true
	book.gates[1] = true
	book.manta_bond = true
	book.crystal = true
	book.strings[3] = true
	book.dyes[2] = true
	book.color = 3
	book.whale_song = true
	book.deep_song = true
	book.shortcuts[1] = true
	book.found[.Rings] = true
	book.lit[.Chimes] = true
	book.lit[.Turtles] = true
	book.lit[.Spiral] = true
	testing.expect(t, save_journal(&temp, book))
	book.beacon_lit = true
	testing.expect(t, save_journal(&temp, book))
	restored, ok := read_journal(temp.path)
	testing.expect(t, ok && restored == book)
	g := wakeup()
	reset_dive(&g, restored)
	testing.expect(t, lights(&g) == 3 && g.phase == .Home && g.pearls[0])
	testing.expect(t, tally(g.met[:]) == 2 && g.met[int(Animal.SeaSnake)])
	testing.expect(t, os.write_entire_file(temp.path, `{"manta_bond":true,"color":0}`) == nil)
	older, readable := read_journal(temp.path)
	testing.expect(t, readable && older.manta_bond && tally(older.met[:]) == 0)
	testing.expect(t, os.write_entire_file(temp.path, "{") == nil)
	_, ok = read_journal(temp.path)
	testing.expect(t, !ok)
	book.lit[.Rings] = true
	testing.expect(t, !valid_journal(book))
}

@(test)
two_way_passages :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	for entry, i in chart.passages {
		g := wakeup()
		g.phase = .Swim
		approach := la.normalize(SEA_CENTER - entry.xz)
		g.player = entry + V3{approach.x, 0, approach.y} * 12
		before := g.player
		for _ in 0 ..< 90 {
			if prompt(&g) == 56 {
				break
			}
			tick(&g, {move = {-approach.x, 0, -approach.y}, fast = true})
		}
		testing.expectf(t, prompt(&g) == 56, "Passage %d blocked from %v at %v", i, before, g.player)
		tick(&g, {action = true})
		exit := chart.passages[i ~ 1]
		testing.expectf(t, la.length(g.player - exit) < 3, "Did not arrive at %d: %v", i, g.player)
		testing.expect(t, !blocked(g.player) && g.shortcuts[i / 2] && lights(&g) == 0)
		tick(&g, {action = true})
		testing.expect(t, la.length(g.player - exit) < 3)
		for _ in 0 ..< 160 {
			tick(&g, {})
		}
		tick(&g, {action = true})
		testing.expectf(t, la.length(g.player - entry) < 3 && !blocked(g.player), "Return from %d at %v", i, g.player)
	}
}

@(test)
songs_of_the_two_giants :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	g := wakeup()
	g.phase = .Swim
	g.tick = 561
	g.player = whale_position(f32(g.tick) * TICK) - V3{0, 4, 0}
	testing.expect(t, prompt(&g) == 57 && !blocked(g.player))
	tick(&g, {action = true})
	testing.expect(t, g.whale_song && !g.deep_song && .Whale in g.events)
	testing.expect(t, prompt(&g) == 141 && g.sonar == SONAR_TICKS)
	frame: Frame
	populate_frame(&frame, &g, 1280, 720, 0, true)
	testing.expect(t, frame.echo.w == 1 && frame.secrets.z == 1)
	g.tick = 1110
	g.pulse = 0
	keeper, _, _ := leviathan_pose(f32(g.tick) * TICK)
	g.player = keeper + V3{0, 5, 0}
	testing.expect(t, prompt(&g) == 58 && !blocked(g.player))
	tick(&g, {action = true})
	testing.expect(t, g.whale_song && g.deep_song && .Deep in g.events)
	testing.expect(t, prompt(&g) == 142 && lights(&g) == 0)
	velocity := swim_velocity(&g, {dash = true}, {0, 0, -1})
	testing.expect(t, la.length(velocity) > 34)
	g.shortcuts[0] = true
	reset_dive(&g, g.book)
	testing.expect(t, g.whale_song && g.deep_song && g.shortcuts[0])
	testing.expect(t, g.dash == 0 && g.song_tick == 0 && g.player == wakeup().player)
}

@(test)
ocean_boundaries_and_camera :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	g := wakeup()
	g.phase = .Swim
	g.tick = 500
	for i in 0 ..< 72 {
		a := 2 * math.PI * f32(i) / 72
		direction := V3{math.sin(a), 0, math.cos(a)}
		g.player = V3{0, 34, -72} + direction * (SEA_RADIUS + 3)
		constrain(&g)
		testing.expect(t, math.abs(la.length(g.player.xz - SEA_CENTER) - SEA_RADIUS) < .001)
		testing.expect(t, g.player.y == SURFACE_Y - 2)
		g.player.y = -200
		constrain(&g)
		testing.expect(t, g.player.y >= floor_y(g.player) + .86)
	}
	frame: Frame
	occluded, invalid := 0, 0
	for p in chart.pearls {
		g.player = p
		for i in 0 ..< 48 {
			g.yaw = 2 * math.PI * f32(i) / 16
			g.pitch = f32((i / 16) - 1) * .85
			populate_frame(&frame, &g, 1920, 1080, 0, true)
			eye := frame.eye_time.xyz
			testing.expectf(t, !blocked(eye) && eye.y >= floor_y(eye),
			                "Camera %v buried at pearl %v, view %d", eye, p, i)
			invalid += int(math.is_nan(frame.world_clip[0, 0]))
			occluded += int(la.length(line_of_sight(p, eye, 0) - eye) > .05)
		}
	}
	testing.expectf(t, invalid == 0 && occluded == 0,
	                "Camera at pearls: invalid=%d occluded=%d", invalid, occluded)
}

@(test)
off_the_chart :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	g := wakeup()
	g.demo.wander = true
	heard: [Sound]int
	blocked_ticks := 0
	for _ in 0 ..< 5400 {
		step(&g, {}, true)
		blocked_ticks += int(blocked(g.player))
		for event in g.events {
			heard[event] += 1
		}
		g.events = {}
	}
	testing.expectf(t, g.demo.leg == len(TRIP), "Stuck on leg %d at %v", g.demo.leg, g.player)
	testing.expectf(t, blocked_ticks == 0, "In rock for %d ticks", blocked_ticks)
	testing.expect(t, g.phase == .Swim && lights(&g) == 0 && tally(g.pearls[:]) == 5)
	testing.expect(t, g.manta_bond && g.riding && g.crystal && g.shortcuts[0])
	testing.expect(t, g.color == 2 && g.dyes[1])
	testing.expect(t, tally(g.strings[:]) == STRINGS && sonar_duration(&g) == 2 * SONAR_TICKS)
	for count, id in heard {
		if id >= .Root {
			testing.expectf(t, count != 0, "Missing note %v", id)
		}
	}
	reset_dive(&g, g.book)
	testing.expect(t, g.crystal && g.manta_bond && !g.riding && tally(g.strings[:]) == STRINGS)
	tick(&g, {ride = true})
	testing.expect(t, g.riding)
	rapid := swim_velocity(&g, {fast = true}, {1, 0, 0})
	tick(&g, {ride = true})
	regular := swim_velocity(&g, {fast = true}, {1, 0, 0})
	testing.expect(t, rapid.x > 1.5 * regular.x && !g.riding)
}

@(test)
bells_have_distinct_pitches :: proc(t: ^testing.T) {
	samples: [4096]i16
	for &sample, i in samples {
		sample = i16((i % 31) * 389)
	}
	last := 0
	for i in 0 ..< STRINGS {
		sound := Sound(int(Sound.Root) + i)
		one: Mixer
		one.sounds[.Call].samples = samples[:]
		play_events(&one, {sound})
		split := one
		mix_samples(&one, 960)
		mix_samples(&split, 735)
		mix_samples(&split, 225)
		testing.expect(t, one.voices[2].cursor > last)
		testing.expect(t, one.voices == split.voices)
		testing.expect(t, one.out[959] == split.out[224] && one.out[959] != 0)
		last = one.voices[2].cursor
	}
}

// A clear geometric sightline is necessary even when the player turns the
// camera. Sample the shallow and middle water layers independently of replays.
visible_landmarks :: proc(point: V3) -> int {
	seen := 0
	look :: proc(p, target: V3, reach: f32) -> int {
		if la.length(target - p) > reach {
			return 0
		}
		return int(la.length(line_of_sight(p, target, 0) - target) < .3)
	}
	for q in chart.pearls {
		seen += look(point, q, 38)
	}
	for q in chart.weavers {
		seen += look(point, q, 74)
	}
	for q in chart.passages {
		seen += look(point, q, 86)
	}
	for q in chart.districts {
		seen += look(point, q, 78)
	}
	for q in chart.gates {
		seen += look(point, q, 77)
	}
	landmarks := [?]V3{
		BEACON, chart.child, chart.mother, chart.moons[0], chart.conch,
		chart.harp, chart.manta + V3{0, 10, 0}, chart.seals[2], chart.chimes[1],
	}
	for q in landmarks {
		seen += look(point, q, 78)
	}
	return seen
}

@(test)
landmark_coverage :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	heights := [?]f32{1, 17}
	for height in heights {
		samples, gaps, multiple := 0, 0, 0
		grid := int(SEA_RADIUS) / 10
		for x in -grid ..= grid {
			for z in -grid ..= grid {
				p := V3{f32(x * 10), height, f32(z * 10 - 72)}
				if la.length(p.xz - SEA_CENTER) > SEA_RADIUS - 7 || floor_y(p) > height - 1 || blocked(p) {
					continue
				}
				n := visible_landmarks(p)
				samples += 1
				multiple += int(n >= 2)
				gaps += int(n == 0)
			}
		}
		// Occlusion of a centre is expected immediately behind a column or
		// among the branches of the lantern tree. Preserve sheltered pockets.
		testing.expect(t, samples >= 1000)
		testing.expectf(t, gaps * 30 < samples, "%d of %d points without a landmark at y=%v", gaps, samples, height)
		testing.expectf(t, multiple * 100 > samples * 85, "Only %d choices at y=%v", multiple, height)
	}
}

@(test)
weavers_and_knit :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	g := wakeup()
	g.phase = .Swim
	for p, i in chart.weavers {
		g.player = p + V3{0, 5, 0}
		g.tick = (i + 1) * 600
		testing.expectf(t, !blocked(g.player) && prompt(&g) == 156, "Blocked weaver at %v", g.player)
		tick(&g, {action = true})
		testing.expect(t, g.color == i + 1 && g.dyes[i] && lights(&g) == 0)
	}
	for i in 0 ..= WEAVERS {
		change_yarn(&g)
		testing.expect(t, g.color == i && valid_journal(g.book))
	}
	g.dyes[WEAVERS - 1] = false
	testing.expect(t, !valid_journal(g.book))
	g.color = WEAVERS + 1
	testing.expect(t, !valid_journal(g.book))
}

@(test)
charged_current_and_dash :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	g := wakeup()
	g.phase = .Swim
	for p in chart.vents {
		g.player = p
		testing.expect(t, water_current(&g, {}).y > 8)
		testing.expect(t, water_current(&g, {0, -1, 0}).y < .01)
	}
	// The mounted, upgraded dash is the fastest possible approach.
	// Head into one of the stone sides of the geode from its centre.
	g.player = chart.cavern
	g.manta_bond = true
	g.riding = true
	g.deep_song = true
	for i in 0 ..< 46 {
		step(&g, {move = {1, 0, 0}, fast = true, dash = i == 0}, false)
		testing.expect(t, !blocked(g.player))
	}
	testing.expect(t, g.player.x > chart.cavern.x + 1 && g.player.x < chart.cavern.x + 9)
}

// Exercise the actual interaction for each visit. The end-to-end replays
// separately check swimming between these scenes on the authored terrain.
complete_encounter :: proc(g: ^Game, site: Site) {
	switch site {
	case .Garden:
		for p in chart.moons {
			g.player = p
			spell_near_site(g)
		}
	case .Rings:
		for p in chart.gates {
			g.player = p
			visit_gates(g)
		}
	case .Turtles:
		g.player = g.child_pos
		spell_near_site(g)
		g.child_pos = chart.mother
		swim_turtle(g)
	case .Wreck:
		g.dash = 1
		for p in chart.seals {
			g.player = p
			explore(g)
		}
		g.dash = 0
	case .Chimes:
		for i in SONG {
			g.player = chart.chimes[i]
			spell_near_site(g)
		}
	case .Spiral:
		g.player = chart.conch
		for _ in 0 ..< 165 {
			listen(g)
		}
	}
}

@(test)
every_order_of_three_lights :: proc(t: ^testing.T) {
	orders := 0
	for a in 0 ..< SITES {
		for b in 0 ..< SITES {
			for c in 0 ..< SITES {
				if a == b || b == c || a == c {
					continue
				}
				g := wakeup()
				g.phase = .Swim
				complete_encounter(&g, Site(a))
				complete_encounter(&g, Site(b))
				testing.expect(t, lights(&g) == 2 && g.phase == .Swim)
				complete_encounter(&g, Site(c))
				testing.expect(t, lights(&g) == 3 && g.phase == .Beacon)
				g.player = BEACON
				spell_near_site(&g)
				testing.expect(t, g.phase == .Home && valid_journal(g.book))
				orders += 1
			}
		}
	}
	testing.expect(t, orders == 120)
}

@(test)
aim_at_a_discovery :: proc(t: ^testing.T) {
	g := wakeup()
	g.phase = .Swim
	g.whale_song = true
	g.sonar = SONAR_TICKS
	point := chart.pearls[4]
	g.player = point + V3{0, 20, 0}
	click := pearl_icon(4)
	select_chart_point(&g, click)
	testing.expect(t, g.pin == FREE_PIN && g.marked_depth && destination(&g) == point)
	explore(&g)
	testing.expect(t, g.pin == FREE_PIN)
	g.player = point
	explore(&g)
	testing.expect(t, g.pin == 0 && g.pearls[4] && g.pulse == 1)
	g.sonar = 0
	tick(&g, {action = true})
	testing.expect(t, g.sonar == SONAR_TICKS)
	p := chart.passages[1]
	g.shortcuts[0] = true
	select_chart_point(&g, atlas_point(p))
	testing.expect(t, g.marked_depth && destination(&g) == p)
}

@(test)
outer_current :: proc(t: ^testing.T) {
	for angle in 0 ..< 72 {
		a := 2 * math.PI * f32(angle) / 72
		outward := V3{math.sin(a), 0, math.cos(a)}
		center := V3{SEA_CENTER.x, 0, SEA_CENTER.y}
		start := center + outward * (SEA_RADIUS - 12)
		edge := center + outward * SEA_RADIUS
		fast := outward * 34.5
		testing.expect(t, edge_current(start, fast) == fast)
		testing.expect(t, la.dot(edge_current(edge, fast), outward) < 0)
		testing.expect(t, la.dot(edge_current(edge, -fast), outward) < -34)
		testing.expect(t, edge_current(edge, {0, 5, 0}).y == 5)
	}
}
