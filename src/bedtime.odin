package main

import "core:math"
import la "core:math/linalg"

// Rest changes the sun, never the number of ticks played. The original
// swimming position stays clear of the furniture for the return swim.
Rest :: struct {
	active: bool,
	age: int,
	phase: f32,
}

SETTLE :: 78
DAWN_START :: 180
WAKE_START :: 294
REST_TICKS :: 360
MORNING :: DAY_TICKS * 4 / 5

bedroom_goal :: proc(g: ^Game) -> V3 {
	bed := chart.city.bed
	if abs(g.player.z) < 5 && abs(g.player.x - bed.x) > .72 {
		// First turn onto the avenue, then swim through the front arch.
		return {bed.x, bed.y + 1.24, 0}
	}
	return bed + V3{0, .88, 2.08}
}

by_bed :: proc(g: ^Game) -> bool {
	p := chart.city.bed
	delta := g.player - p
	if delta.y < -.48 || delta.y > 2.24 || delta.z < -1.32 || la.length(delta.xz) > 3.05 {
		return false
	}
	target := p + V3{0, .68, 0}
	return la.length(line_of_sight(g.player, target, 0) - target) < .15
}

begin_rest :: proc(g: ^Game) {
	phase := solar_phase(g)
	g.rest = {active = true, phase = phase}
	g.sky = {}
	g.story = {}
	g.encounter = {}
	g.riding = false
	g.dash = 0
	g.velocity = {}
	g.lift, g.pulse, g.sonar = 0, 0, 0
	g.until_tick = g.tick
	if g.pin == BED_PIN {
		g.pin = 0
	}
	g.events += {.Root, .Fifth}
}

sleep_phase :: proc(g: ^Game, offset: f32) -> f32 {
	age := max(0, f32(g.rest.age) + offset)
	start := g.rest.phase
	// An evening nap can begin after midnight. Do not rewind the sky.
	if start >= .75 {
		start -= 1
	}
	night := max(.5, start)
	dusk := ease(age / SETTLE)
	morning := ease((age - DAWN_START) / (WAKE_START - DAWN_START))
	time := math.lerp(math.lerp(start, night, dusk), f32(MORNING) / DAY_TICKS, morning)
	return time + 1 if time < 0 else time
}

sleep_caption :: proc(g: ^Game) -> int {
	age := g.rest.age
	switch {
	case age < SETTLE:
		return 177
	case age < DAWN_START:
		return 178
	case age < WAKE_START:
		return 179
	case:
		return 180
	}
}

rest_tick :: proc(g: ^Game, action: bool) {
	g.mount = max(0, g.mount - 3.5 * TICK)
	advance_stroke(g)
	g.rest.age += 1
	if action && g.rest.age >= SETTLE && g.rest.age < DAWN_START {
		g.rest.age = DAWN_START
	}
	age := g.rest.age
	if age == WAKE_START {
		g.events += {.Third, .Sixth}
	}
	if age >= REST_TICKS {
		g.sky.offset = (MORNING + DAY_TICKS - g.tick % DAY_TICKS) % DAY_TICKS
		g.rest = {}
		g.spell_ready = g.tick + 18
		notify(g, 180, 90)
	}
}

// Move the camera along an arc instead of interpolating through Lumi's
// head when entering from the far side. Widen it on a portrait screen.
bed_camera :: proc(f: ^Frame, g: ^Game, amount: f32, width, height: u32) {
	center := chart.city.bed + V3{-.12, .59, 0}
	eye := f.eye_time.xyz
	arm := max(.4, la.length(eye - g.player))
	aim := math.lerp(eye + arm * f.forward.xyz, center, amount)
	angle := math.atan2(f.forward.x, -f.forward.z) * (1 - amount)
	tilt := math.lerp(-math.asin(clamp(f.forward.y, -1, 1)), .37, amount)
	back := V3{-math.sin(angle) * math.cos(tilt), math.sin(tilt), math.cos(angle) * math.cos(tilt)}
	aspect := f32(width) / f32(height)
	distance := math.lerp(arm, 3.84 + 1.12 * ease(1.38 - aspect), amount)
	span := max(.45, 2.47 / (distance * aspect))
	fov := 2 * math.atan(math.lerp(f.forward.w, min(1.38, span), amount))
	make_camera(f, aim + distance * back, aim, width, height, fov, f.eye_time.w)
}

pose_rest :: proc(f: ^Frame, g: ^Game, width, height: u32, offset: f32) {
	age := max(0, f32(g.rest.age) + offset)
	amount := ease(age / SETTLE) * ease((REST_TICKS - age) / (REST_TICKS - WAKE_START))
	bed_camera(f, g, amount, width, height)
	t := f.eye_time.w
	bed := chart.city.bed
	breath := math.sin(t * 2.4)
	head := bed + V3{-.67, .73 + .018 * breath, .05}
	pose := math.lerp(f.hero.xyz, head, amount)
	pose.y += .48 * math.sin(amount * math.PI)
	turn := math.atan2(math.sin(math.PI - g.heading), math.cos(math.PI - g.heading))
	yaw := g.heading + turn * amount
	tilt := (g.stroke.pitch + .045 * math.sin(t * 1.7)) * (1 - amount)
	f.hero.xyz = pose
	f.bedtime = {bed.x, bed.y, bed.z, amount}
	f.model[HERO] = la.matrix4_translate_f32(pose) *
	                 la.matrix4_rotate_f32(-.59 * amount, {1, 0, 0}) *
	                 la.matrix4_rotate_f32(yaw, {0, 1, 0}) *
	                 la.matrix4_rotate_f32(tilt, {1, 0, 0}) *
	                 la.matrix4_rotate_f32(-1.28 * amount, {0, 0, 1})
	// Set the wand beside the quilt. Its star stays on as a reading light.
	star := math.lerp(f.star.xyz, bed + V3{1.38, .92, -.52}, amount)
	f.model[STAFF] = transform(star, yaw, tilt) * la.matrix4_translate_f32(-STAR)
	f.star.xyz = star
	f.travel.w *= 1 - amount
	f.model[RAY][0,3] = math.lerp(f.model[RAY][0,3], bed.x + 1.62, amount)
	f.model[RAY][1,3] = math.lerp(f.model[RAY][1,3], bed.y + 1.47 + .09 * breath, amount)
	f.model[RAY][2,3] = math.lerp(f.model[RAY][2,3], bed.z - .84, amount)
}
