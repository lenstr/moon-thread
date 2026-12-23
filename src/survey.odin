#+build !js

package main

import "core:math"
import la "core:math/linalg"

// Follow a field-guide entry from the opening shell using ordinary movement,
// including currents and the real collision field. No position is written here.
survey_dive :: proc(g: ^Game, id: Animal) -> bool {
	// Let the opening spell finish before approaching the first small fish.
	for g.tick < 226 {
		step(g, {action = g.tick == 72}, false)
		g.events = {}
	}
	follow_animal(g, int(id))
	dest := animal_position(g, id)
	outward, _ := bank_axes(dest)
	approach := dest - 7 * outward
	high := f32(22)
	stops := [?]V3{
		{g.player.x, high, g.player.z},
		{approach.x, high, approach.z},
		{approach.x, max(floor_y(approach) + 2.8, dest.y + 1.4), approach.z},
	}
	leg := 0 if la.length(dest - g.player) > 25 else len(stops)
	for g.tick < 2600 && g.guide.arrival == 0 {
		goal := animal_position(g, id)
		if leg < len(stops) && la.length(stops[leg] - g.player) < 1.7 {
			leg += 1
		}
		target := stops[leg] if leg < len(stops) else goal
		delta := target - g.player
		look := goal - g.player
		yaw := math.atan2(-look.x, -look.z)
		pitch := clamp(-math.atan2(look.y - .7, max(1, la.length(look.xz))), -.69, 1.02)
		speed := min(11.6, 2.4 + la.length(delta) * 1.7)
		input := steer(g, delta, yaw, pitch, speed, 11.6)
		input.zoom = g.radius - 2.44
		step(g, input, false)
		g.events = {}
	}
	if g.guide.arrival == 0 {
		return false
	}
	// Stop, then look a little to the side. When the swimmer and the
	// subject are perfectly aligned the tip of the hat hides small animals.
	for _ in 0 ..< 46 {
		look := animal_position(g, id) - g.player
		yaw := math.atan2(-look.x, -look.z) + .58
		pitch := clamp(-math.atan2(look.y - .9, max(1, la.length(look.xz))) + .23, -.76, 1.14)
		turn := yaw - g.yaw
		delta := math.atan2(math.sin(turn), math.cos(turn))
		input := Input{look = {delta * .136, (pitch - g.pitch) * .14}, zoom = g.radius - 2.28}
		if id == .Ray {
			input.look = {}
		}
		step(g, input, false)
		notice_animal(g, 1216, 684)
		g.events = {}
	}
	return true
}

// Approach a pair through open water, using the same collision checks and
// wand as a manual dive. Face the entrance so both partners stay visible.
survey_duet :: proc(g: ^Game, index: int) -> bool {
	pair := &choirs[index]
	for g.tick < 226 {
		step(g, {action = g.tick == 72}, false)
		g.events = {}
	}
	if index != 0 {
		outward, _ := bank_axes(pair.center)
		goal := pair.center - 3.65 * outward - V3{0, .48, 0}
		yaw := math.atan2(-outward.x, -outward.z)
		high := f32(22)
		// Descend outside the crystal cave and swim under its roof.
		entrance := goal
		if la.length(pair.center - chart.cavern) < 16 {
			entrance = chart.cavern + V3{0, 0, 25}
		}
		stops := [?]V3{
			{g.player.x, high, g.player.z},
			{entrance.x, high, entrance.z},
			entrance, goal,
		}
		for target, i in stops {
			radius := f32(.47) if i == len(stops) - 1 else f32(1.3)
			for la.length(target - g.player) > radius {
				if g.tick >= 2600 {
					return false
				}
				delta := target - g.player
				speed := min(11.6, 1.65 + la.length(delta) * 1.73)
				input := steer(g, delta, yaw + .19, .035, speed, 11.6)
				input.zoom = g.radius - 2.45
				step(g, input, false)
				g.events = {}
			}
		}
	}
	for _ in 0 ..< 40 {
		step(g, {}, false)
		g.events = {}
	}
	step(g, {action = true}, false)
	return g.duet.start == g.tick && g.duet.choir == index
}
