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

// Fixed input, independent of the resulting trajectory. The camera pans
// during the last coast so camera-relative motion is easy to spot.
swim_manoeuvres :: proc(age: int) -> Input {
	input := Input{action = age == 68, zoom = 1.56 if age == 160 else 0}
	switch {
	case age < 82:
	case age < 174:
		input.move = {0, 1, -.62}
	case age < 249:
		input.move = {0, 0, -1}
	case age < 321:
		input.move = {1, 0, 0}
	case age < 399:
		input.move = {-1, 0, 0}
	case age < 487:
	case age < 547:
		input.move = {1, -.53, -1}
		input.fast = true
	case age < 603:
		input.move = {1, .6, 0}
		input.dash = age == 555
	case age < 697:
		input.look.x = .024
	}
	return input
}

// From the shell follow the first block, turn through the open arch and
// use the same wand action as a player. No teleport or journal writes.
bedroom_step :: proc(g: ^Game, metrics: ^Performance = nil) {
	if g.tick == 0 {
		set_course(g, BED_PIN)
	}
	if g.tick < 80 || g.rest.active || g.pin == 0 {
		step(g, {action = g.tick == 68}, false, metrics)
		return
	}
	target := bedroom_goal(g)
	delta := target - g.player
	input := steer(g, delta, 0, .09, 5.2, 11.6)
	if g.tick < 145 {
		input.move = {0, .48, 0}
	}
	input.zoom = g.radius - 2.14
	input.action = by_bed(g) && la.length(delta) < .7
	step(g, input, false, metrics)
}

// The street doubles as a reproducible route from the shell. Approach
// every light using normal input and wait to see the windows wake up.
city_step :: proc(g: ^Game, metrics: ^Performance = nil) {
	if g.tick == 0 {
		set_course(g, CITY_PIN)
	}
	if g.tick == 160 {
		switch_light(g)
	}
	count := tally(g.lanterns[:])
	if g.tick < 80 || count == LANTERNS {
		step(g, {action = g.tick == 68}, false, metrics)
		return
	}
	goal := chart.city.lamps[count]
	goal.x += 2.45
	goal.z = 0
	goal.y += .35
	delta := goal - g.player
	pitch := f32(-.10) if count < 2 else .025
	input := steer(g, delta, math.PI / 2, pitch, 5.6, 11.6)
	input.zoom = g.radius - 2.52
	if g.tick < 145 {
		input.move = {0, .51, 0}
	} else if count > 0 && g.tick - g.ignited[count-1] < 94 {
		input.move = {}
	} else if la.length(delta) < .64 {
		input.action = true
	}
	step(g, input, false, metrics)
}

// Approach a pair through open water, using the same collision checks and
// wand as a manual dive. Face the entrance so both partners stay visible.
survey_duet :: proc(g: ^Game, index: int) -> bool {
	if index == PALACE_CHOIR {
		for g.tick < 1200 && g.duet.start == 0 {
			g.events = {}
			city_step(g)
		}
		return g.duet.start == g.tick && g.duet.choir == index && tally(g.lanterns[:]) == LANTERNS
	}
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
