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

TICK :: f32(1.0 / 60.0)
STITCHES :: 3
JELLIES :: 18
BEACON :: V3{3, 5, -36}
WAND :: V3{0.51, 0.63, 0.84}
STAR :: V3{0.665, 0.03, -0.36}
MOONS := [STITCHES]V3{{-1.6, 2.6, -10}, {2, 1, -18}, {-1.3, 4, -26}}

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
	action, fast: bool,
}

Sound :: enum {
	Sea, Music, Call, Star, Voice, Whale, Deep,
	Root, Second, Third, Fifth, Sixth,
}
Events :: bit_set[Sound]

Game :: struct {
	tick:        int,
	phase:       Phase,
	player:      V3,
	velocity:    V3,
	heading:     f32,
	yaw, pitch:  f32,
	radius:      f32,
	pulse:       f32,
	pulse_start: V3,
	swim_tick:   int,
	home_tick:   int,
	pickup_tick: int,
	linked:      [STITCHES]bool,
	count:       int,
	voice_tick:  int,
	repeat_tick: int,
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
	}
	seed_school(&g.school)
	return g
}

floor_y :: proc(z: f32) -> f32 {
	t := clamp((-z - 8) / 17, 0, 1)
	return -7.5 * t * t * (3 - 2 * t)
}

jelly_pos :: proc(i: int, t: f32) -> V3 {
	if i < STITCHES {
		return MOONS[i] + V3{0.32 * math.sin(t * 0.42 + f32(i)), 0.31 * math.sin(t * 1.4 + f32(i)), 0}
	}
	k := f32(i)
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

destination :: proc(g: ^Game) -> V3 {
	if g.phase == .Waking || g.phase == .Answer {
		return WAND
	}
	best := BEACON
	closest: f32 = 1e6
	for linked, i in g.linked {
		if !linked {
			p := jelly_pos(i, f32(g.tick) * TICK)
			d := la.length(p - g.player)
			if d < closest {
				best, closest = p, d
			}
		}
	}
	return best
}

pulse :: proc(g: ^Game) {
	g.pulse = 1
	g.pulse_start = g.player
	g.events += {.Star}
}

cast_spell :: proc(g: ^Game) {
	if g.pulse > 0.76 {
		return
	}
	t := f32(g.tick) * TICK
	switch g.phase {
	case .Waking:
		if la.length(WAND - g.player) < 1.95 {
			g.phase = .Answer
			g.pickup_tick = g.tick
		}
		return
	case .Answer:
		pulse(g)
		g.swim_tick = g.tick
		g.phase = .Swim
		g.voice_tick = g.tick + 53
		g.repeat_tick = g.tick + 255
	case .Swim:
		p := destination(g)
		pulse(g)
		for acquired, i in g.linked {
			if !acquired && jelly_pos(i, t) == p && la.length(p - g.player) < 3.2 {
				g.linked[i] = true
				g.count += 1
				if g.count == STITCHES {
					g.phase = .Beacon
				}
				break
			}
		}
	case .Beacon:
		pulse(g)
		if la.length(g.player - BEACON) < 4.8 {
			g.phase = .Home
			g.home_tick = g.tick
			g.repeat_tick = g.tick + 55
		}
	case .Home:
		pulse(g)
	}
}

constrain :: proc(g: ^Game) {
	p := &g.player
	grotto := clamp((-p.z - 8) * 0.25, 0, 1)
	half_width := 2.47 + ease((-p.z - 11) * 0.27) * 4.65
	p.x = clamp(p.x, -half_width, half_width)
	p.z = clamp(p.z, -32.2, 1.7)
	if g.phase == .Waking || g.phase == .Answer {
		p.z = max(p.z, -2.0)
	}
	low := floor_y(p.z) + 0.8
	if math.abs(p.x) > 3.2 {
		low = max(low, -4.1 + (math.abs(p.x) - 3.2) * 0.52)
	}
	if p.z > -1.6 {
		low += 0.47
	}
	if la.length(p.xz - BEACON.xz) < 5 {
		low = max(low, 2.55)
	}
	p.y = clamp(p.y, low, 4.5 + 6 * grotto)
}

tick :: proc(g: ^Game, input: Input) {
	g.tick += 1
	defer swim_school(g)
	g.yaw += input.look.x
	g.pitch = clamp(g.pitch + input.look.y, -0.88, 1.1)
	g.radius = clamp(g.radius - input.zoom, 1.8, 7.5)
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
	if g.tick == g.voice_tick {
		g.events += {.Voice}
	}

	s, c := math.sin(g.yaw), math.cos(g.yaw)
	move := V3{c, 0, -s} * input.move.x + V3{s, 0, c} * input.move.z
	move.y = input.move.y
	move /= max(1, la.length(move))
	speed: f32 = 6.8 if input.fast else 3.5
	g.velocity += (move * speed - g.velocity) * 0.11
	previous := g.player
	g.player += g.velocity * TICK
	constrain(g)
	// Slide against cliff sides instead of stopping all movement at once.
	for axis in 0 ..< 3 {
		delta := g.player[axis] - previous[axis]
		if delta == 0 {
			continue
		}
		probe := g.player
		probe[axis] += .35 if delta > 0 else -.35
		if blocked(probe) {
			g.player[axis] = previous[axis]
			g.velocity[axis] = 0
		}
	}
	if g.phase == .Waking && la.length(g.player - WAND) < 1.95 && g.tick >= 64 {
		g.phase = .Answer
		g.pickup_tick = g.tick
	}
	if input.action {
		cast_spell(g)
	}
	if la.length(move.xz) > 0.05 || (g.phase == .Swim && g.count == 0 && g.pulse > 0.2) {
		goal: f32 = math.atan2(-move.x, -move.z) if la.length(move.xz) > 0.05 else 0
		d := goal - g.heading
		g.heading += math.atan2(math.sin(d), math.cos(d)) * 0.12
	}
}

// Replay uses the very same movement, pickup and spell rules as live input.
pilot :: proc(g: ^Game) -> Input {
	delta := destination(g) - g.player
	if g.phase == .Waking || g.phase == .Answer {
		return Input{action = g.tick == 206}
	}
	if g.phase == .Home {
		return {}
	}
	// Pause after the first stitch to let the player see the whale.
	now := f32(g.tick)
	glance := ease((now - 466) / 85) - ease((now - 641) / 90)
	stop := ease((now - 472) / 32) - ease((now - 630) / 32)
	pitch := 0.115 - 0.39 * glance
	look := [2]f32{0, pitch - g.pitch}
	d := la.length(delta)
	reach: f32 = 4.65 if g.phase == .Beacon else 2.5
	return Input{
		move = (delta / max(1.1, d)) * (0.66 * (1 - stop)),
		look = look,
		action = d < reach,
	}
}

prompt :: proc(g: ^Game) -> int {
	switch g.phase {
	case .Waking:
		return 1
	case .Answer:
		return 2
	case .Swim:
		if la.length(destination(g) - g.player) < 3.2 {
			return 6
		}
		return 3 + g.count
	case .Beacon:
		if la.length(BEACON - g.player) < 4.8 {
			return 8
		}
		return 7
	case .Home:
		return 9
	}
	unreachable()
}
