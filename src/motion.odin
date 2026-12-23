package main

import "core:math"
import la "core:math/linalg"

// Keep two reusable buffers outside the authoritative simulation. Discrete
// events and the journal always come from the most recent completed tick.
Motion :: struct {
	previous: Game,
	view:     Game,
	valid:    bool,
}

sample_motion :: proc(m: ^Motion, g: ^Game, fraction: f32) -> (view: ^Game, offset: f32) {
	a := &m.previous
	if g.lens.phase != .Closed {
		if m.valid && a.lens.ticks + 1 == g.lens.ticks && fraction < 1 {
			return g, fraction - 1
		}
		return g, 0
	}
	if !m.valid || a.tick + 1 != g.tick || g.map_open || fraction >= 1 {
		return g, 0
	}
	// A passage changes the entire view instantly, including the camera.
	if la.length(g.player - a.player) > 2 {
		return g, 0
	}
	b := &m.view
	b^ = g^
	b.player = math.lerp(a.player, g.player, fraction)
	b.velocity = math.lerp(a.velocity, g.velocity, fraction)
	b.ray.position = math.lerp(a.ray.position, g.ray.position, fraction)
	b.ray.velocity = math.lerp(a.ray.velocity, g.ray.velocity, fraction)
	b.ray.yaw = math.lerp(a.ray.yaw, g.ray.yaw, fraction)
	b.ray.pitch = math.lerp(a.ray.pitch, g.ray.pitch, fraction)
	b.ray.bank = math.lerp(a.ray.bank, g.ray.bank, fraction)
	beat := g.ray.beat
	if beat < a.ray.beat {
		beat += 2 * math.PI
	}
	b.ray.beat = math.lerp(a.ray.beat, beat, fraction)
	phase := g.stroke.phase
	if phase < a.stroke.phase {
		phase += 2 * math.PI
	}
	b.stroke.strength = math.lerp(a.stroke.strength, g.stroke.strength, fraction)
	b.stroke.phase = math.lerp(a.stroke.phase, phase, fraction)
	b.stroke.pitch = math.lerp(a.stroke.pitch, g.stroke.pitch, fraction)
	b.stroke.bank = math.lerp(a.stroke.bank, g.stroke.bank, fraction)
	b.stroke.lead = math.lerp(a.stroke.lead, g.stroke.lead, fraction)
	b.stroke.sweep = math.lerp(a.stroke.sweep, g.stroke.sweep, fraction)
	b.stroke.drift = math.lerp(a.stroke.drift, g.stroke.drift, fraction)
	b.heading = math.lerp(a.heading, g.heading, fraction)
	b.yaw = math.lerp(a.yaw, g.yaw, fraction)
	b.pitch = math.lerp(a.pitch, g.pitch, fraction)
	b.radius = math.lerp(a.radius, g.radius, fraction)
	b.mount = math.lerp(a.mount, g.mount, fraction)
	b.child_pos = math.lerp(a.child_pos, g.child_pos, fraction)
	b.child_yaw = math.lerp(a.child_yaw, g.child_yaw, fraction)
	if a.duet.choir == g.duet.choir {
		b.duet.yaw = math.lerp(a.duet.yaw, g.duet.yaw, fraction)
	}
	if g.pulse < a.pulse {
		b.pulse = math.lerp(a.pulse, g.pulse, fraction)
	}
	for &fish, i in b.school.fish {
		group := i / SCHOOL_SIZE
		if a.school.tile[group] != g.school.tile[group] {
			// A recycled school must never cross the screen between tiles.
			continue
		}
		old := a.school.fish[i]
		fish.position = math.lerp(old.position, fish.position, fraction)
		fish.velocity = math.lerp(old.velocity, fish.velocity, fraction)
		if fish.phase < old.phase {
			fish.phase += 2 * math.PI
		}
		fish.phase = math.lerp(old.phase, fish.phase, fraction)
	}
	return b, fraction - 1
}
