#+build !js

package main

import "core:testing"
import la "core:math/linalg"

@(test)
city_from_the_shell_with_one_direction :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	for riding in ([?]bool{false, true}) {
		g := wakeup()
		g.map_open = true
		atlas_key(&g, .RETURN)
		testing.expect(t, !g.map_open && g.pin == CITY_PIN)
		for p, i in chart.city.lamps {
			testing.expect(t, destination(&g) == p)
			for g.tick < 900 && g.player.x > p.x + 2.45 {
				step(&g, {move = {-1, 0, 0}, ride = riding && g.tick == 0}, false)
			}
			for _ in 0 ..< 20 {
				step(&g, {}, false)
			}
			testing.expectf(t, prompt(&g) == 167 + i, "Lamp %d out of reach from %v", i, g.player)
			step(&g, {action = true}, false)
			testing.expect(t, g.lanterns[i] && lights(&g) == 0 && g.riding == riding)
			testing.expect(t, tally(g.lanterns[:]) == i + 1)
			lighting: Frame
			place_lanterns(&lighting, &g, 0)
			testing.expect(t, lighting.lamps[i].w == 0)
			for _ in 0 ..< 60 {
				step(&g, {}, false)
			}
			place_lanterns(&lighting, &g, 0)
			testing.expect(t, lighting.lamps[i].w == 1)
		}
		testing.expect(t, g.pin == 0 && g.duet.choir == PALACE_CHOIR && g.duet.start > 0)
		testing.expect(t, la.length(g.player - chart.city.palace) < 4.5)
		book := g.book
		reset_dive(&g, book)
		testing.expect(t, valid_journal(book) && g.book == book && g.ignited == {})
		f: Frame
		place_lanterns(&f, &g, 0)
		for lamp in f.lamps {
			testing.expect(t, lamp.w == 1)
		}
	}
}

@(test)
light_the_palace_first_and_finish_after_returning :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	g := wakeup()
	g.phase = .Swim
	g.tick = 144
	g.pin = BEACON_PIN
	g.player = chart.city.lamps[2] + V3{2, 0, 0}
	step(&g, {action = true}, false)
	testing.expect(t, g.lanterns == [3]bool{false, false, true} && g.pin == BEACON_PIN)
	reset_dive(&g, g.book)
	set_course(&g, CITY_PIN)
	for i in 0 ..< 2 {
		testing.expect(t, destination(&g) == chart.city.lamps[i])
		g.player = chart.city.lamps[i] + V3{1, 0, 0}
		for _ in 0 ..< 30 {
			step(&g, {}, false)
		}
		step(&g, {action = true}, false)
	}
	testing.expect(t, tally(g.lanterns[:]) == 3 && g.pin == 0 && !g.beacon_lit)
	testing.expect(t, g.duet.start == 0 && prompt(&g) == 174)
	testing.expect(t, lights(&g) == 0 && tally(g.pearls[:]) == 0)
}
