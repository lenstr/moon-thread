package main

import "core:math"
import la "core:math/linalg"
import "gpu"

// Keep the speaker independent of the next fish that happens to swim by.
// The whole line stays readable even when its recording is unavailable.
STORY_TICKS :: 11 * TICK_HZ
Story :: struct {
	actor, start, end: int,
	unavailable: bool,
}

speaker :: proc(g: ^Game) -> int {
	if g.story.actor == 0 {
		return 0
	}
	return 1 + int(species(g.story.actor))
}

toggle_story :: proc(g: ^Game) {
	if g.story.actor != 0 {
		g.story = {}
		return
	}
	actor := g.encounter.actor
	if actor == 0 || g.map_open || g.lens.phase != .Closed {
		return
	}
	remember_animal(g, actor)
	// A quick stop and replay can arrive between two rendered frames.
	g.story_number = g.story_number % 255 + 1
	g.story = {actor = actor, start = g.tick, end = g.tick + STORY_TICKS}
}

// Turn the actual swimmer towards Lumi, then ease it back into its route.
// Bottom dwellers stay planted and giants tilt without sweeping across her.
greet_lumi :: proc(f: ^Frame, wild: ^gpu.Wild_Poses, g: ^Game, offset: f32) {
	actor := g.story.actor
	if actor == 0 || wild == nil {
		return
	}
	age := f32(g.tick - g.story.start) + offset
	pos := actor_position(f, wild, actor)
	delta := f.hero.xyz - pos
	near := ease((21 - la.length(delta)) / 9)
	hello := near * ease(age / 30) * ease((240 - age) / 95)
	if hello <= 0 {
		return
	}
	nod := math.sin(age * .126) * hello
	if actor >= FISH_ID {
		// The school keeps steering. Only its speaker rises and looks over.
		i := actor - FISH_ID
		f.school_position[i].y += hello * .16 + nod * .05
		v := &f.school_motion[i]
		if la.length(delta.xz) > .05 {
			goal := math.atan2(delta.x, delta.z)
			yaw := math.atan2(v.x, v.z)
			a := yaw + .91 * math.sin(goal - yaw) * hello
			v.xz = la.length(v.xz) * [2]f32{math.sin(a), math.cos(a)}
		}
		v.y += nod * .25
		return
	}
	if actor == MANTA && g.mount > 0 {
		return
	}
	model := &f.model[actor] if actor < OBJECTS else &wild[actor - OBJECTS]
	id := species(actor)
	if actor == WHALE || actor == MANTA {
		model^ *= la.matrix4_rotate_f32(.056 * nod, {1, 0, 0})
		return
	}
	if id == .Jellyfish {
		model^ *= la.matrix4_scale_f32({1 + .055 * nod, 1 - .04 * nod, 1 + .055 * nod})
		return
	}
	if la.length(delta.xz) < .05 {
		return
	}
	yaw := math.atan2(model[0, 2], model[2, 2])
	goal := math.atan2(-delta.x, -delta.z)
	difference := goal - yaw
	turn := 1.24 * math.sin(difference)
	benthic := ANIMALS[id].habit == .Bottom
	limit := f32(.34) if benthic else f32(1.09)
	weight := clamp(turn, -limit, limit) * hello
	model^ *= la.matrix4_rotate_f32(weight, {0, 1, 0})
	if !benthic {
		model^ *= la.matrix4_rotate_f32(.13 * nod, {1, 0, 0})
		model[1, 3] += .11 * hello + .047 * nod
	}
}
