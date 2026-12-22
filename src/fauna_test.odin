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
		testing.expectf(t, g.met[int(animal)], "Missing discovery for %v at %v", animal, g.player)
		testing.expectf(t, g.encounter.actor > 0 && species(g.encounter.actor) == animal,
		                "Wrong name for %v: actor %d", animal, g.encounter.actor)
		testing.expect(t, !g.map_open && g.lens.phase == .Closed)
		testing.expectf(t, la.length(line_of_sight(g.player, goal, 0) - goal) < .31, "Hidden: %v", animal)
		book := g.book
		toggle_story(&g)
		testing.expectf(t, speaker(&g) == 1 + int(animal), "Wrong voice for %v", animal)
		testing.expect(t, g.book == book && ANIMALS[animal].story != "")
	}
}

@(test)
discoveries_count_species_in_sight_once :: proc(t: ^testing.T) {
	g := wakeup()
	sightings := [?]int{TURTLE, HATCHLING, HATCHLING, JELLY_START, WHALE - 1, FISH_ID, FISH_ID + FISH - 1}
	for actor in sightings {
		remember_animal(&g, actor)
	}
	testing.expect(t, tally(g.met[:]) == 3)
	remember_animal(&g, OBJECTS + wild_index(.Fish))
	testing.expect(t, tally(g.met[:]) == 3)
	for actor in ([?]int{RAY, WHALE, MANTA}) {
		remember_animal(&g, actor)
	}
	for actor in OBJECTS ..< FISH_ID {
		remember_animal(&g, actor)
	}
	testing.expect(t, tally(g.met[:]) == len(Animal))
	reset_dive(&g, g.book)
	testing.expect(t, tally(g.met[:]) == len(Animal) && g.encounter == {})
}

@(test)
looking_away_or_through_a_reef_does_not_count :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	g := wakeup()
	g.phase = .Swim
	g.player = {0, 9, 0}
	f: Frame
	wild: gpu.Wild_Poses
	f.hero.xyz = g.player
	make_camera(&f, g.player, {0, 9, -5}, 1280, 720, 1, 0)
	wild[wild_index(.Crab)] = transform({0, 9, 2}, 0)
	testing.expect(t, focus_animal(&g, &f, &wild) == 0)
	wild[wild_index(.Crab)] = transform({0, 9, -3}, 0)
	testing.expect(t, focus_animal(&g, &f, &wild) == OBJECTS + wild_index(.Crab))
	word, mask := voxel({0, 9, -1}, true)
	old := word^
	defer word^ = old
	word^ |= mask
	testing.expect(t, focus_animal(&g, &f, &wild) == 0)
}

@(test)
only_offer_a_story_for_a_visible_neighbour :: proc(t: ^testing.T) {
	f: Frame
	f.hero.xyz = {0, 4, 0}
	f.model[HERO] = transform(f.hero.xyz, 0)
	make_camera(&f, {0, 4, 5}, f.hero.xyz, 1216, 684, 1, 0)
	crab := OBJECTS + wild_index(.Crab)
	testing.expect(t, hidden_by_lumi(&f, crab, {0, 4, -4}))
	testing.expect(t, hidden_by_lumi(&f, FISH_ID, {0, 4.7, -4}))
	testing.expect(t, !hidden_by_lumi(&f, WHALE, {0, 4, -4}))
	testing.expect(t, !hidden_by_lumi(&f, crab, {0, 4, 2}))
	testing.expect(t, !hidden_by_lumi(&f, crab, {-1, 4, -4}))
}

@(test)
live_encounters_exclude_the_quiz_and_replay :: proc(t: ^testing.T) {
	s := Session{game = wakeup(), restore_demo = true}
	keys: [512]bool
	_ = press_key(&s, .L, false, false)
	for _ in 0 ..< 20 {
		advance_session(&s, &keys[0], .1, false, false)
	}
	testing.expect(t, tally(s.game.met[:]) == 0 && s.game.encounter == {})
	_ = press_key(&s, .P, false, false)
	for _ in 0 ..< 90 {
		advance_session(&s, &keys[0], .1, false, false)
	}
	testing.expect(t, tally(s.game.met[:]) == 0 && s.options.replay)
	_ = press_key(&s, .P, false, false)
	for _ in 0 ..< 20 {
		advance_session(&s, &keys[0], .1, false, false)
	}
	testing.expect(t, s.game.encounter.actor == RAY && tally(s.game.met[:]) == 1)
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
