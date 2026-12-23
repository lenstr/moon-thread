#+build !js

package main

import "core:testing"
import "gpu"

@(test)
animal_names_have_one_unambiguous_answer :: proc(t: ^testing.T) {
	g := wakeup()
	testing.expect(t, overlapping_names(.Manta, .Ray) && overlapping_names(.Whale, .Beluga))
	for animal in Animal {
		slots: [CHOICES]bool
		for tick in 0 ..< 100 {
			g.tick = tick
			begin_question(&g, animal)
			for choice, index in g.lens.choices {
				if choice == animal {
					slots[index] = true
				}
				for previous in g.lens.choices[:index] {
					testing.expect(t, !overlapping_names(choice, previous))
				}
			}
		}
		testing.expect(t, slots == {true, true, true})
	}
}

@(test)
each_lens_round_has_three_different_answers_and_one_match :: proc(t: ^testing.T) {
	g := wakeup()
	positions: [CHOICES]bool
	for circuit in 0 ..< 3 {
		seen: [Animal]bool
		for round in 0 ..< len(Animal) {
			original := g
			open_lens(&g)
			q := &g.lens
			testing.expect(t, !seen[q.animal] && q.phase == .Arriving)
			testing.expect(t, q.solved == 0 || q.animal != original.lens.last)
			seen[q.animal] = true
			answers: [Animal]bool
			answer := -1
			for animal, i in q.choices {
				testing.expect(t, !answers[animal] && ANIMALS[animal].name != "")
				answers[animal] = true
				if animal == q.animal {
					answer = i
				}
			}
			testing.expect(t, answer >= 0)
			if answer == -1 {
				return
			}
			positions[answer] = true
			guess_animal(&g, answer)
			testing.expect(t, q.phase == .Arriving && g.events == {.Star})
			g.events = {}
			for _ in 0 ..< ARRIVAL_TICKS {
				step(&g, {}, false)
			}
			testing.expect(t, q.phase == .Asking && q.focus == -1)
			guess_animal(&g, -1)
			guess_animal(&g, CHOICES)
			testing.expect(t, g.events == {} && q.missed == {})
			for offset in 1 ..< CHOICES {
				wrong := (answer + offset) % CHOICES
				guess_animal(&g, wrong)
				testing.expect(t, q.missed[wrong] && g.events == {.Second})
				g.events = {}
				guess_animal(&g, wrong)
				testing.expect(t, g.events == {} && q.phase == .Asking)
			}
			// A player can take their time even if a dive timer was running.
			for _ in 0 ..< 3600 {
				step(&g, {action = true, dash = true, move = {1, 0, 0}}, false)
			}
			focus_answer(q, 1)
			testing.expect(t, q.focus == answer && q.shake == 0)
			guess_animal(&g, answer)
			testing.expect(t, g.events == {.Star, .Third} && q.phase == .Leaving)
			original.lens.last = q.animal
			original.lens.solved += 1
			if round == len(Animal) - 1 {
				original.lens.seen = {}
			} else {
				original.lens.seen = seen
			}
			g.events = {}
			guess_animal(&g, answer)
			testing.expect(t, g.events == {} && q.solved == circuit * len(Animal) + round + 1)
			for age in 1 ..= FAREWELL_TICKS {
				step(&g, {}, false)
				if age < FAREWELL_TICKS {
					testing.expect(t, q.phase == .Leaving)
				}
				expected: Events
				switch age {
				case 12:
					expected = {.Fifth}
				case 24:
					expected = {.Sixth}
				}
				testing.expect(t, g.events == expected)
				g.events = {}
			}
			testing.expect(t, g == original)
			step(&g, {}, false)
			g.events = {}
		}
	}
	testing.expect(t, positions == {true, true, true})
}

@(test)
lens_isolated_from_camera_atlas_and_route_controls :: proc(t: ^testing.T) {
	s := Session{game = wakeup(), restore_demo = true}
	s.game.pearls[4] = true
	s.game.yaw = .7
	s.game.pin = BEACON_PIN
	manual := s.game
	_ = press_key(&s, .P, true, false)
	s.touch.move = {1, -1, 0}
	s.input = {action = true, zoom = -1}
	_ = press_key(&s, .L, false, false)
	testing.expect(t, !s.options.replay && s.touch == {} && s.input == {})
	keys: [512]bool
	keys[Key.UP] = true
	for _ in 0 ..< 10 {
		_ = advance_session(&s, &keys[0], .1, true, false)
	}
	q := &s.game.lens
	testing.expect(t, q.phase == .Asking && q.ticks == 60)
	_, offset := sample_motion(&s.motion, &s.game, .25)
	testing.expect(t, offset == -.75)
	_ = press_key(&s, .LEFT, false, false)
	testing.expect(t, q.focus == 2)
	_ = press_key(&s, .D, false, false)
	testing.expect(t, q.focus == 0)
	_ = press_key(&s, .RETURN, false, false)
	testing.expect(t, q.missed[0] && q.phase == .Asking)
	_ = press_key(&s, .ESCAPE, false, false)
	s.game.events = {}
	testing.expect(t, s.game == manual && !s.motion.valid)
	_ = press_key(&s, .L, false, false)
	_ = press_key(&s, .TAB, false, false)
	testing.expect(t, s.game.map_open && q.phase == .Closed)
	_ = press_key(&s, .L, false, false)
	testing.expect(t, s.game.map_open && q.phase == .Closed)
}

@(test)
lens_and_cards_fit_the_view_and_use_the_visible_hit_boxes :: proc(t: ^testing.T) {
	r: gpu.Renderer
	r.overlay.em = 48
	for icon in gpu.Icon {
		r.overlay.glyphs[gpu.ICON_BASE + int(icon)] = {width = 64, height = 64}
	}
	for size in ([?][2]u32{{320, 568}, {568, 320}, {390, 844}, {768, 1024}, {844, 390}, {1360, 820}}) {
		r.width, r.height = size.x, size.y
		s := Session{game = wakeup()}
		s.options.hud = true
		f: Frame
		screen: Screen
		populate_frame(&f, &s.game, r.width, r.height, 0, true)
		draw_interface(&screen, &r, &s.game, &f, s.options)
		button := screen.hits[.Lens]
		ride := screen.hits[.Manta_Button]
		testing.expect(t, ride.w >= 44 && ride.y + ride.h < button.y)
		called, _ := interface_at(&screen, &s, {ride.x + 14, ride.y + 14})
		testing.expect(t, called && s.input.ride)
		handled, _ := interface_at(&screen, &s, {button.x + 12, button.y + 12})
		testing.expect(t, handled && s.game.lens.phase == .Arriving)
		for _ in 0 ..< 100 {
			step(&s.game, {}, false)
		}
		s.options.viewport = {width = f32(size.x), height = f32(size.y), touch = true}
		if size.x == 844 {
			s.options.viewport.insets = {0, 52, 23, 52}
		}
		populate_frame(&f, &s.game, size.x, size.y, 0, true)
		draw_interface(&screen, &r, &s.game, &f, s.options)
		radius := 1.15 * f.lens.z
		horizontal := radius * f32(size.y) / f32(size.x)
		testing.expect(t, f.lens.x - horizontal > 0 && f.lens.x + horizontal < 1)
		testing.expect(t, f.lens.y - radius > 0 && f.lens.y + radius < 1)
		testing.expect(t, f.model[STAFF] == {} && screen.hits[.Lens] == {})
		for action in ([?]UI_Action{.Answer_1, .Answer_2, .Answer_3, .Dismiss}) {
			box := screen.hits[action]
			testing.expect(t, box.w >= 44 && box.h >= 44)
			testing.expect(t, box.x >= screen.left && box.x + box.w <= screen.right)
			testing.expect(t, box.y >= screen.top && box.y + box.h <= screen.bottom)
			center := [2]f32{box.x + box.w * .5, box.y + box.h * .5}
			testing.expect(t, screen_hit(&screen, center) == action)
		}
		for action in ([?]UI_Action{.Answer_1, .Answer_2, .Dismiss}) {
			box := screen.hits[action]
			accepted, _ := interface_at(&screen, &s, {box.x + 10, box.y + 24})
			testing.expect(t, accepted)
		}
		testing.expect(t, s.game.lens.phase == .Closed && s.game.lens.solved == 1)
		populate_frame(&f, &s.game, size.x, size.y, 0, true)
		testing.expect(t, f.lens == {} && f.model[LENS] == {})
	}
}
