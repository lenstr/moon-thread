package main

import la "core:math/linalg"

// Map coordinates are independent of the displayed dial size and camera.
MAP_CENTER :: [2]f32{388, 343}
MAP_RADIUS :: f32(246)

// Keep the old pin identifiers independent of the order in the atlas.
BED_ROW :: BEACON_PIN + 1
CITY_ROW :: BED_ROW + 1

landmark_pin :: proc(row: int) -> int {
	if row == BED_ROW {
		return BED_PIN
	}
	return CITY_PIN if row == CITY_ROW else row
}

landmark_position :: proc(row: int) -> V3 {
	if row == BED_ROW {
		return chart.city.bed
	}
	if row == CITY_ROW {
		return chart.city.palace
	}
	return BEACON if row == BEACON_PIN else site_center(Site(row - 1))
}

landmark_icon :: proc(row: int) -> [2]f32 {
	point := atlas_point(landmark_position(row))
	if row == BED_ROW {
		// Keep the crescent clear of the jellyfish and the gate at the shell.
		point += {-6, 10}
	}
	return point
}

atlas_point :: proc(p: V3) -> [2]f32 {
	return MAP_CENTER + (p.xz - SEA_CENTER) * (MAP_RADIUS / SEA_RADIUS)
}

pearl_icon :: proc(index: int) -> [2]f32 {
	point := atlas_point(chart.pearls[index])
	for label in chart.pearl_labels {
		if index == label.index {
			return point + label.offset
		}
	}
	return point
}

course_icon :: proc(g: ^Game, goal: V3) -> [2]f32 {
	if g.pin == BED_PIN {
		return landmark_icon(BED_ROW)
	}
	if g.pin == CITY_PIN {
		return atlas_point(chart.city.palace)
	}
	if g.pin == FREE_PIN {
		if g.marked_depth {
			for pearl, i in chart.pearls {
				if g.marker == pearl {
					return pearl_icon(i)
				}
			}
		}
		return atlas_point(g.marker)
	}
	return atlas_point(goal)
}

// Check the small symbols in the same order as the layers on the map.
// Only an unlocked or currently revealed symbol can supply a precise depth.
atlas_target :: proc(g: ^Game, point: [2]f32) -> (V3, bool) {
	gifts := [?]struct {
		position: V3,
		earned: bool,
	}{
		{chart.manta, g.manta_bond},
		{chart.cavern, g.crystal},
		{chart.harp, tally(g.strings[:]) == STRINGS},
	}
	for gift in gifts {
		if gift.earned && la.length(point - atlas_point(gift.position)) <= 10 {
			return gift.position, true
		}
	}
	for p, i in chart.passages {
		if g.shortcuts[i/2] && la.length(point - atlas_point(p)) <= 10 {
			return p, true
		}
	}
	for pearl, i in pearls(g) {
		revealed := g.whale_song && g.sonar > 0 && la.length(g.player - pearl.position) < 70
		if (pearl.collected || revealed) && la.length(point - pearl_icon(i)) <= 6 {
			return pearl.position, true
		}
	}
	for p in chart.gates[1:] {
		if la.length(point - atlas_point(p)) <= 6 {
			return p, true
		}
	}
	for p in chart.vents {
		if la.length(point - atlas_point(p)) <= 5 {
			return p, true
		}
	}
	for p in chart.districts {
		if la.length(point - atlas_point(p)) <= 11 {
			return p, true
		}
	}
	return {}, false
}

set_course :: proc(g: ^Game, pin: int) {
	g.map_open = false
	g.guide.open = false
	g.guide.arrival = 0
	g.pin = pin
	if pin == 0 {
		notify(g, 48, 96)
	} else if pin == CITY_PIN {
		notify(g, 173, 144)
	} else if pin == BED_PIN {
		notify(g, 175, 186)
	} else {
		notify(g, 39, 144)
	}
}

select_chart_point :: proc(g: ^Game, p: [2]f32) {
	delta := p - MAP_CENTER
	if la.length(delta) > MAP_RADIUS {
		return
	}
	closest, best := f32(13), 0
	for i in 1 ..= len(LANDMARKS) {
		d := la.length(p - landmark_icon(i))
		if d < closest {
			best, closest = i, d
		}
	}
	if best != 0 {
		g.selection = best
		set_course(g, landmark_pin(best))
		return
	}
	g.marker, g.marked_depth = atlas_target(g, p)
	if !g.marked_depth {
		// In unmarked water the player can reach a pin at any depth.
		world := SEA_CENTER + delta * (SEA_RADIUS / MAP_RADIUS)
		g.marker = {world.x, g.player.y, world.y}
		g.marker.y = max(g.marker.y, floor_y(g.marker) + 2.5)
	}
	set_course(g, FREE_PIN)
}

atlas_key :: proc(g: ^Game, key: Key) {
	if g.guide.open {
		guide_key(g, key)
		return
	}
	#partial switch key {
	case .L:
		g.guide.open = true
	case .TAB, .ESCAPE:
		g.map_open = false
	case .UP, .LEFT, .W, .A:
		g.selection = (g.selection + len(LANDMARKS) - 2) % len(LANDMARKS) + 1
	case .DOWN, .RIGHT, .S, .D:
		g.selection = g.selection % len(LANDMARKS) + 1
	case .E, .RETURN:
		set_course(g, landmark_pin(g.selection))
	case .X:
		set_course(g, 0)
	}
}
