package main

import la "core:math/linalg"
import sdl "deps:sdl3"

// The map uses the same 1280 × 720 coordinate system as tools/hud.py.
MAP_CENTER :: [2]f32{388, 343}
MAP_RADIUS :: f32(246)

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
	return {}, false
}

set_course :: proc(g: ^Game, pin: int) {
	g.map_open = false
	g.pin = pin
	if pin == 0 {
		notify(g, 48, 96)
	} else {
		notify(g, 39, 144)
	}
}

// Use logical window coordinates for input. This also covers a Retina window
// whose physical framebuffer can be twice as large as the pointer space.
atlas_click :: proc(g: ^Game, point, size: [2]f32) {
	if size.x <= 0 || size.y <= 0 {
		return
	}
	scale := min(size.x / 1280, size.y / 720)
	p := (point - size * .5) / scale + [2]f32{640, 360}
	if p.x >= 708 && p.x <= 1142 && p.y >= 164 && p.y < 549 {
		g.selection = 1 + int((p.y - 164) / 55)
		set_course(g, g.selection)
		return
	}
	delta := p - MAP_CENTER
	if la.length(delta) > MAP_RADIUS {
		return
	}
	closest, best := f32(13), 0
	for i in 1 ..= BEACON_PIN {
		pos := BEACON if i == BEACON_PIN else site_center(Site(i - 1))
		d := la.length(p - atlas_point(pos))
		if d < closest {
			best, closest = i, d
		}
	}
	if best != 0 {
		g.selection = best
		set_course(g, best)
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

atlas_key :: proc(g: ^Game, key: sdl.Scancode) {
	#partial switch key {
	case .TAB, .ESCAPE:
		g.map_open = false
	case .UP, .LEFT, .W, .A:
		g.selection = (g.selection + BEACON_PIN - 2) % BEACON_PIN + 1
	case .DOWN, .RIGHT, .S, .D:
		g.selection = g.selection % BEACON_PIN + 1
	case .E, .RETURN:
		set_course(g, g.selection)
	case .X:
		set_course(g, 0)
	}
}
