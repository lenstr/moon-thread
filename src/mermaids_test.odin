#+build !js

package main

import la "core:math/linalg"
import "core:testing"

@(test)
duet_answers_the_second_spell_at_the_shell :: proc(t: ^testing.T) {
	g := wakeup()
	testing.expect(t, !can_call_mermaids(&g))
	for _ in 0 ..< 72 {
		step(&g, {}, false)
	}
	testing.expect(t, prompt(&g) == 2 && !can_call_mermaids(&g))
	step(&g, {action = true}, false)
	testing.expect(t, g.phase == .Swim && g.duet.start == 0)
	for g.tick < g.spell_ready {
		step(&g, {}, false)
	}
	testing.expect(t, prompt(&g) == 163 && CAPTIONS[prompt(&g)].key == "E")

	saved := g.book
	g.events = {}
	g.recharge[0] = 90
	step(&g, {action = true}, false)
	start := g.tick
	testing.expect(t, g.duet.start == start && g.recharge == {} && prompt(&g) == 165)
	testing.expect(t, g.events == {.Star, .Root})
	for age in 1 ..< DUET_TICKS {
		g.events = {}
		// Casting again mid-phrase must not restart the music.
		step(&g, {action = age == 54}, false)
		testing.expect(t, g.duet.start == start)
		sung := g.events & Events{.Root, .Second, .Third, .Fifth, .Sixth}
		expected: Events
		switch age {
		case 24, 120:
			expected = {.Third}
		case 48, 96:
			expected = {.Fifth}
		case 72:
			expected = {.Sixth}
		case 144:
			expected = {.Root, .Fifth}
		}
		testing.expectf(t, sung == expected, "Duet tick %d: %v", age, sung)
	}
	step(&g, {}, false)
	testing.expect(t, g.duet.start == 0 && prompt(&g) == 163)
	step(&g, {action = true}, false)
	testing.expect(t, g.duet.start == g.tick && prompt(&g) == 164)
	testing.expect(t, g.book == saved)
	reset_dive(&g, saved)
	testing.expect(t, g.duet.start == 0 && g.book == saved)
}

@(test)
duet_leaves_other_encounters_and_pinned_courses_alone :: proc(t: ^testing.T) {
	g := wakeup()
	g.phase = .Swim
	g.player = chart.mermaids[1]
	g.pin = BEACON_PIN
	step(&g, {action = true}, false)
	for _ in 0 ..< 70 {
		step(&g, {}, false)
	}
	f: Frame
	populate_frame(&f, &g, 1280, 720, 0, true)
	testing.expect(t, f.duet.w == 1 && f.travel.w == 1 && destination(&g) == BEACON)
	g.player = chart.moons[0]
	testing.expect(t, prompt(&g) == 6)
	step(&g, {action = true}, false)
	testing.expect(t, g.linked[0] && g.duet.start == 1)
	g = wakeup()
	g.phase = .Swim
	g.player = chart.moons[0]
	step(&g, {action = true}, false)
	testing.expect(t, g.linked[0] && g.duet.start == 0 && !can_call_mermaids(&g))
}

@(test)
both_mermaids_are_visible_on_the_way_out_of_the_shell :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	g := wakeup()
	for _ in 0 ..< 355 {
		step(&g, {}, true)
		if g.tick != 117 && g.tick != 355 {
			continue
		}
		for size in ([?][2]u32{{360, 800}, {390, 844}, {694, 888}, {1280, 720}}) {
			f: Frame
			populate_frame(&f, &g, size.x, size.y, 0, true)
			for i in 0 ..< SINGERS {
				head := f.model[SINGER_START + i] * V4{0, .605, -.055, 1}
				clip := f.world_clip * head
				testing.expect(t, clip.w > 0 && abs(clip.x) < .85 * clip.w && abs(clip.y) < .89 * clip.w)
				seen := line_of_sight(f.eye_time.xyz, head.xyz, 0)
				testing.expect(t, la.length(seen - head.xyz) < .1)
			}
			testing.expect(t, (f.duet.w > .9) == (g.tick == 355))
		}
	}
}
