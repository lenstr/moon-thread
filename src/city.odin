package main

import la "core:math/linalg"

LANTERNS :: 3
City :: struct {
	bed: V3,
	lamps: [LANTERNS]V3,
	palace, singers: V3,
}

// Each pearl powers its own part of the city. Players can light them
// in any order, including when they enter the hall from the open sea.
nearby_lantern :: proc(g: ^Game) -> int {
	for p, i in chart.city.lamps {
		if !g.lanterns[i] && la.length(g.player - p) < 4.5 &&
		   la.length(line_of_sight(g.player, p, 0) - p) < .15 {
			return i
		}
	}
	return -1
}

city_goal :: proc(g: ^Game) -> V3 {
	for lit, i in g.lanterns {
		if !lit {
			return chart.city.lamps[i]
		}
	}
	return chart.city.lamps[2]
}

light_lantern :: proc(g: ^Game, lamp: int) {
	g.lanterns[lamp] = true
	g.ignited[lamp] = g.tick
	count := tally(g.lanterns[:])
	if count == LANTERNS {
		if g.pin == CITY_PIN {
			g.pin = 0
		}
		if g.duet.choir == PALACE_CHOIR && la.length(g.player - chart.city.singers) < 11 {
			start_duet(g)
		} else {
			g.events += {.Root, .Third, .Fifth}
			notify(g, 174, 155)
			return
		}
	} else {
		if g.pin == 0 {
			g.pin = CITY_PIN
		}
		g.events += {.Root if count == 1 else .Third}
	}
	notify(g, 169 + count, 155)
}

place_lanterns :: proc(f: ^Frame, g: ^Game, offset: f32) {
	for p, i in chart.city.lamps {
		power := f32(0)
		if g.lanterns[i] {
			power = 1
			if g.ignited[i] > 0 {
				power = ease((f32(g.tick - g.ignited[i]) + offset) / 58)
			}
		}
		f.lamps[i] = {p.x, p.y, p.z, power}
	}
}
