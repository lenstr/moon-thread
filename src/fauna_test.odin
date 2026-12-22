#+build !js

package main

import la "core:math/linalg"
import "core:testing"
import "gpu"

@(test)
all_fifty_animals_can_be_reached_from_the_shell :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	for animal in Animal {
		g := wakeup()
		reached := survey_dive(&g, animal)
		goal := animal_position(&g, animal)
		testing.expectf(t, reached, "%v: stopped at %v, target %v", animal, g.player, goal)
		testing.expect(t, !g.map_open && g.lens.phase == .Closed)
		testing.expectf(t, la.length(line_of_sight(g.player, goal, 0) - goal) < .31, "Hidden: %v", animal)
	}
}

@(test)
every_animal_has_a_unique_name_and_a_swimmable_home :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	testing.expect(t, len(Animal) == 50)
	for id in Animal {
		for other in Animal {
			if id != other {
				testing.expect(t, ANIMALS[id].name != ANIMALS[other].name)
			}
		}
	}
	for index in 0 ..< gpu.WILD_COUNT {
		id := wild_id(index)
		testing.expect(t, wild_index(id) == index)
		entry := &ANIMALS[id]
		testing.expect(t, entry.size > 0 && entry.pose.z > 0)
		for sample in 0 ..< 500 {
			pos, _, _, _ := wild_pose(id, f32(sample) * .17)
			above := pos.y - floor_y(pos)
			distance := la.length(pos.xz - SEA_CENTER)
			clear := above > 0 && distance < SEA_RADIUS - 5 && !blocked(pos)
			if !testing.expectf(t, clear, "%v: position %v, floor gap %.2f, radius %.2f", id, pos, above, distance) {
				break
			}
		}
	}
}

@(test)
field_guide_selects_each_live_actor_without_moving_the_player :: proc(t: ^testing.T) {
	g := wakeup()
	g.phase = .Swim
	g.tick = 420
	player := g.player
	g.map_open = true
	atlas_key(&g, .L)
	for id in Animal {
		testing.expect(t, g.map_open && g.guide.open && g.guide.cursor == int(id))
		atlas_key(&g, .RETURN)
		testing.expect(t, g.pin == ANIMAL_PIN && g.guide.tracked == id && !g.guide.open && !g.map_open)
		testing.expect(t, destination(&g) == animal_position(&g, id))
		testing.expect(t, g.book == {} && g.player == player)
		g.map_open = true
		atlas_key(&g, .L)
		atlas_key(&g, .DOWN)
	}
	testing.expect(t, g.guide.cursor == 0)
	atlas_key(&g, .ESCAPE)
	testing.expect(t, g.map_open && !g.guide.open)
	atlas_key(&g, .X)
	testing.expect(t, !g.map_open && g.pin == 0)
}
