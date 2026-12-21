package main

import "core:math"
import la "core:math/linalg"
import "core:mem"
import "core:os"
import "core:testing"
import sdl "deps:sdl3"
import "gpu"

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

@(test)
replay_to_observatory :: proc(t: ^testing.T) {
	g := wakeup()
	heard: [Sound]int
	visited: [Phase]bool
	last_count := 0
	for _ in 0 ..< 1800 {
		step(&g, {}, true)
		visited[g.phase] = true
		for event in g.events {
			heard[event] += 1
		}
		g.events = {}
		testing.expect(t, g.count >= last_count && g.count <= last_count + 1)
		last_count = g.count
	}
	for value in visited {
		testing.expect(t, value)
	}
	testing.expect(t, g.phase == .Home && prompt(&g) == 9)
	testing.expect(t, g.count == STITCHES && g.linked == [STITCHES]bool{true, true, true})
	testing.expect(t, heard[.Whale] == 1 && heard[.Deep] == 1)
	testing.expect(t, heard[.Star] == 5 && heard[.Call] == 6 && heard[.Voice] == 1)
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
	testing.expect(t, g.count == 0)
	g.player = MOONS[0]
	tick(&g, {action = true})
	testing.expect(t, g.count == 0)
	for _ in 0 ..< 135 {
		tick(&g, {action = true})
	}
	testing.expect(t, g.count == 1 && g.linked[0])
	g.player = BEACON
	g.pulse = 0
	tick(&g, {action = true})
	testing.expect(t, g.phase == .Swim && g.count == 1)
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
		valid := g.player.y >= floor_y(g.player) && la.length(g.velocity) < 6.81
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
free_swim :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	g := wakeup()
	for _ in 0 ..< 78 {
		step(&g, {}, false)
	}
	step(&g, {action = true}, false)
	for _ in 0 ..< 240 {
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
