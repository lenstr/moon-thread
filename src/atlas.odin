package main

import la "core:math/linalg"
import sdl "deps:sdl3"

// The map uses the same 1280 × 720 coordinate system as tools/hud.py.
MAP_CENTER :: [2]f32{388, 343}
MAP_RADIUS :: f32(246)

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
	world := SEA_CENTER + delta * (SEA_RADIUS / MAP_RADIUS)
	closest, best := f32(9), 0
	for i in 1 ..= BEACON_PIN {
		pos := BEACON if i == BEACON_PIN else site_center(Site(i - 1))
		d := la.length(world - pos.xz)
		if d < closest {
			best, closest = i, d
		}
	}
	if best != 0 {
		g.selection = best
		set_course(g, best)
		return
	}
	// Charted shortcuts and pearls pin their depth as well. A free mark
	// represents the water column, so the swimmer can reach it at any depth.
	g.marked_depth = false
	for p, i in chart.passages {
		if g.shortcuts[i/2] && la.length(world - p.xz) < 6.5 {
			g.marker = p
			g.marked_depth = true
			set_course(g, FREE_PIN)
			return
		}
	}
	for p, i in chart.pearls {
		revealed := g.whale_song && g.sonar > 0 && la.length(g.player - p) < 70
		if (g.pearls[i] || revealed) && la.length(world - p.xz) < 4.1 {
			g.marker = p
			g.marked_depth = true
			set_course(g, FREE_PIN)
			return
		}
	}
	point_on_map := V3{world.x, g.player.y, world.y}
	point_on_map.y = max(point_on_map.y, floor_y(point_on_map) + 2.5)
	g.marker = point_on_map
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
