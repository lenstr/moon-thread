#+build !js

package main

import "core:testing"

@(test)
manta_answers_the_first_move_and_returns_after_dismount :: proc(t: ^testing.T) {
	g := wakeup()
	tick(&g, {ride = true})
	testing.expect(t, g.phase == .Swim && g.pickup_tick == 1 && g.swim_tick == 1)
	testing.expect(t, g.banner == 144 && !g.met[int(Animal.Manta)])
	testing.expect(t, g.riding && g.manta_bond && g.mount > 0 && g.mount < 1)
	for _ in 0 ..< 20 {
		tick(&g, {})
	}
	testing.expect(t, g.mount == 1)
	reset_dive(&g, g.book)
	testing.expect(t, !g.riding && g.mount == 0 && g.manta_bond)
	tick(&g, {ride = true})
	testing.expect(t, g.riding && g.player != chart.manta)
	tick(&g, {ride = true})
	testing.expect(t, !g.riding && g.manta_bond)
}

@(test)
harp_rings_once_per_crossing :: proc(t: ^testing.T) {
	g := wakeup()
	g.phase = .Swim
	g.tick = 100
	g.player = chart.harp + V3{0, 0, 2}
	play_harp(&g)
	testing.expect(t, tally(g.strings[:]) == 0 && g.events == {})
	for i in 0 ..< STRINGS {
		g.player = chart.harp + V3{f32(i - 2) * 4, 0, 0}
		g.events = {}
		play_harp(&g)
		testing.expect(t, Sound(int(Sound.Root) + i) in g.events)
		testing.expect(t, tally(g.strings[:]) == i + 1)
		g.events = {}
		for _ in 0 ..< 45 {
			g.tick += 1
			play_harp(&g)
		}
		testing.expect(t, g.events == {})
	}
	testing.expect(t, g.sonar == 2 * SONAR_TICKS)
	g.tick += 30
	play_harp(&g)
	testing.expect(t, g.events == {.Sixth})
}

@(test)
harp_remembers_notes_but_resets_glow :: proc(t: ^testing.T) {
	g := wakeup()
	g.tick = 100
	g.player = chart.harp
	play_harp(&g)

	frame: Frame
	populate_frame(&frame, &g, 1280, 720, 0, true)
	middle_string :: 1 << (STRINGS / 2)
	testing.expect(t, frame.harp.w == middle_string && frame.accents.x == middle_string)

	reset_dive(&g, g.book)
	populate_frame(&frame, &g, 1280, 720, 0, true)
	testing.expect(t, frame.harp.w == middle_string && frame.accents.x == 0)
}

@(test)
crystal_stays_lit_after_returning_to_the_shell :: proc(t: ^testing.T) {
	g := wakeup()
	g.phase = .Swim
	g.player = chart.cavern + V3{0, 7, 0}
	expedition := g.book
	hidden_response(&g)
	testing.expect(t, g.book == expedition)
	g.player = chart.cavern
	testing.expect(t, prompt(&g) == 147)
	spell_near_site(&g)
	testing.expect(t, g.crystal && g.banner == 148 && lights(&g) == 0)
	g.events = {}
	hidden_response(&g)
	testing.expect(t, g.events == {})
	reset_dive(&g, g.book)
	frame: Frame
	populate_frame(&frame, &g, 1280, 720, 0, true)
	testing.expect(t, g.crystal && frame.gifts.z == 1)
}
