package main

import "core:math"
import la "core:math/linalg"

V3 :: [3]f32
V4 :: [4]f32
Mat4 :: matrix[4, 4]f32

ease :: proc(value: f32) -> f32 {
	t := clamp(value, 0, 1)
	return t * t * (3 - 2 * t)
}

TICK_HZ :: 60
TICK :: f32(1.0 / TICK_HZ)
STITCHES :: 3
STRINGS :: 5
JELLIES :: 18
BEACON :: V3{3, 5, -36}
WAND :: V3{0.51, 0.63, 0.84}
STAR :: V3{0.665, 0.03, -0.36}
Phase :: enum {
	Waking,
	Answer,
	Swim,
	Beacon,
	Home,
}

Input :: struct {
	move: V3,
	look: [2]f32,
	zoom: f32,
	action, fast, dash, ride: bool,
}

Sound :: enum {
	Sea, Music, Call, Star, Voice, Whale, Deep,
	Root, Second, Third, Fifth, Sixth,
}
Events :: bit_set[Sound]

Game :: struct {
	tick:        int,
	sky:         Sky_Clock,
	rest:        Rest,
	phase:       Phase,
	player:      V3,
	velocity:    V3,
	stroke:      Stroke,
	heading:     f32,
	yaw, pitch:  f32,
	radius:      f32,
	spell_ready: int,
	pulse:       f32,
	pulse_start: V3,
	swim_tick:   int,
	home_tick:   int,
	pickup_tick: int,
	using voyage: Expedition,
	demo: Demo,
	voice_tick:  int,
	repeat_tick: int,
	duet:        Duet,
	encounter:   Encounter,
	story:       Story,
	story_number: u8,
	lens:        Lens,
	events:      Events,
	school:      School,
}

wakeup :: proc() -> Game {
	g := Game{
		player = {-0.42, 1.3, 0},
		heading = -2.52,
		radius = 3.8,
		pitch = 0.115,
		repeat_tick = 40,
		duet = {yaw = {-math.PI, -math.PI}},
		voyage = {child_pos = chart.child, selection = CITY_ROW},
	}
	seed_school(&g.school)
	return g
}

jelly_pos :: proc(i: int, t: f32) -> V3 {
	if i < STITCHES {
		return chart.moons[i] + V3{0.32 * math.sin(t * 0.42 + f32(i)), 0.31 * math.sin(t * 1.4 + f32(i)), 0}
	}
	k := f32(i)
	if i >= JELLIES - WEAVERS {
		p := chart.weavers[i - (JELLIES - WEAVERS)]
		return p + V3{3.1 * math.sin(.17*t + k), 1.24 * math.cos(.53*t + k), 2.4 * math.cos(.17*t + k)}
	}
	side: f32 = 1 if i % 2 == 0 else -1
	if i == 6 {
		return {7.7 + math.sin(t * 0.21), 9.0 + math.sin(t * 0.51), -17.5}
	}
	if i == 12 {
		return {8.9 + math.cos(t * 0.36), 11 + math.sin(t * 0.72), -32.5}
	}
	return {
		side * (6.2 + 3.2 * math.sin(k * 3.7 + 0.15 * t)),
		3 + 5.2 * math.cos(k * 2.1) + 0.51 * math.sin(t + k) + 1.4 * math.sin(.28*t + k),
		-10 - f32(i - STITCHES) * 2.5 + 2.1 * math.cos(.22*t - k),
	}
}

pulse :: proc(g: ^Game) {
	g.pulse = 1
	g.pulse_start = g.player
	g.events += {.Star}
}

cast_spell :: proc(g: ^Game) {
	// Automatic pickup flashes must not put manual interactions on cooldown.
	if g.tick < g.spell_ready {
		return
	}
	switch g.phase {
	case .Waking:
		if la.length(WAND - g.player) < 1.95 {
			g.phase = .Answer
			g.pickup_tick = g.tick
		}
		return
	case .Answer:
		g.spell_ready = g.tick + 18
		pulse(g)
		g.swim_tick = g.tick
		g.phase = .Swim
		if g.beacon_lit {
			g.phase = .Home
			g.home_tick = g.tick
		} else if lights(g) >= LIGHTS_NEEDED {
			g.phase = .Beacon
		}
		g.voice_tick = g.tick + 53
		g.repeat_tick = g.tick + 255
	case .Swim, .Beacon, .Home:
		if by_bed(g) {
			begin_rest(g)
			return
		}
		g.spell_ready = g.tick + 18
		pulse(g)
		spell_near_site(g)
	}
}

constrain :: proc(g: ^Game) {
	p := &g.player
	offset := p.xz - SEA_CENTER
	d := la.length(offset)
	if d > SEA_RADIUS {
		edge := SEA_CENTER + offset * (SEA_RADIUS / d)
		p.x, p.z = edge.x, edge.y
	}
	low := floor_y(p^) + 0.87
	low += g.mount * 1.04
	if la.length(p.xz) < 1.65 {
		low += 0.41
	}
	p.y = clamp(p.y, low, SURFACE_Y - 2)
}

tick :: proc(g: ^Game, input: Input) {
	if g.lens.phase != .Closed {
		tick_lens(g)
		return
	}
	g.tick += 1
	if g.rest.active {
		rest_tick(g, input.action)
		swim_school(g)
		return
	}
	if g.tick == g.sky.until {
		g.sky.offset = (g.sky.offset + g.sky.skip) % DAY_TICKS
		g.sky.skip = 0
	}
	if g.story.actor != 0 && g.tick >= g.story.end {
		g.story = {}
	}
	defer swim_school(g)
	g.yaw += input.look.x
	g.pitch = clamp(g.pitch + input.look.y, -1.28, 1.34)
	g.radius = clamp(g.radius - input.zoom, 1.8, 9.4)
	g.pulse = max(0, g.pulse - TICK * 0.5)
	if g.tick == g.repeat_tick || g.tick == g.repeat_tick + 23 {
		g.events += {.Call}
		if g.tick > g.repeat_tick && g.phase == .Answer {
			g.repeat_tick = g.tick + 255
		}
	}
	// Calls coincide with the two giants passing the valley mouth.
	if g.tick % 2565 == 473 {
		g.events += {.Whale}
	}
	if g.tick % 5890 == 876 {
		g.events += {.Deep}
	}
	if g.tick == g.voice_tick && g.story.actor == 0 {
		g.events += {.Voice}
	}

	s, c := math.sin(g.yaw), math.cos(g.yaw)
	move := V3{c, 0, -s} * input.move.x + V3{s, 0, c} * input.move.z
	move.y = input.move.y
	move /= max(1, la.length(move))
	if input.ride {
		call_manta(g)
	}
	g.mount = clamp(g.mount + (TICK * 3.5 if g.riding else -TICK * 3.5), 0, 1)
	target_speed := edge_current(g.player, swim_velocity(g, input, move))
	response := f32(0.61) if g.dash > 0 else f32(0.14)
	g.velocity += (target_speed - g.velocity) * response
	// Smaller steps keep a dash from tunnelling through the 25 cm collision cells.
	steps := max(1, int(math.ceil(la.length(g.velocity) * TICK / 0.175)))
	for _ in 0 ..< steps {
		advance(g, TICK / f32(steps))
	}
	if (g.phase == .Waking || g.phase == .Answer) && la.length(g.player - WAND) > 3.2 {
		g.phase = .Answer
		g.pickup_tick = max(1, g.tick)
		cast_spell(g)
	}
	if g.phase == .Waking && la.length(g.player - WAND) < 1.95 && g.tick >= 64 {
		g.phase = .Answer
		g.pickup_tick = g.tick
	}
	if input.action {
		cast_spell(g)
		if g.rest.active {
			return
		}
	}
	explore(g)
	update_mermaids(g)
	advance_stroke(g)
	if la.length(move.xz) > 0.05 || (g.phase == .Swim && g.tick - g.swim_tick < 96) {
		goal: f32 = math.atan2(-move.x, -move.z) if la.length(move.xz) > 0.05 else 0
		d := goal - g.heading
		g.heading += math.atan2(math.sin(d), math.cos(d)) * 0.12
	}
}

advance :: proc(g: ^Game, dt: f32) {
	for axis in 0 ..< 3 {
		delta := g.velocity[axis] * dt
		if delta == 0 {
			continue
		}
		candidate := g.player
		candidate[axis] += delta
		probe := candidate
		probe[axis] += .35 if delta > 0 else -.35
		if blocked(probe) || blocked(candidate) {
			g.velocity[axis] = 0
		} else {
			g.player = candidate
		}
	}
	constrain(g)
}
