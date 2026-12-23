#+build !js

package main

import la "core:math/linalg"
import "core:testing"
import "gpu"

@(test)
atlas_symbols_lead_to_their_depth :: proc(t: ^testing.T) {
	g := wakeup()
	g.phase = .Swim
	// Unknown gifts leave a free pin in the water column.
	gifts := [3]V3{chart.manta, chart.cavern, chart.harp}
	for p in gifts {
		select_chart_point(&g, atlas_point(p))
		testing.expect(t, g.pin == FREE_PIN && !g.marked_depth)
	}
	g.crystal, g.manta_bond = true, true
	g.shortcuts = {true, true}
	for &struck in g.strings {
		struck = true
	}
	for &collected in g.pearls {
		collected = true
	}

	check :: proc(t: ^testing.T, g: ^Game, icon: [2]f32, target: V3) {
		g.map_open = true
		dial := Dial{{172, 350}, 128}
		select_chart_point(g, dial_pick(dial, dial_point(dial, icon)))
		testing.expect(t, !g.map_open && g.pin == FREE_PIN && g.marked_depth)
		testing.expectf(t, destination(g) == target, "At %v wanted %v, got %v", icon, target, destination(g))
		testing.expect(t, course_icon(g, destination(g)) == icon)
	}
	for p, i in chart.pearls {
		check(t, &g, pearl_icon(i), p)
	}
	groups := [?][]V3{chart.vents[:], chart.gates[1:], chart.passages[:], gifts[:]}
	for group in groups {
		for p in group {
			check(t, &g, atlas_point(p), p)
		}
	}
	for i in 1 ..= len(LANDMARKS) {
		p := landmark_position(i)
		select_chart_point(&g, atlas_point(p))
		testing.expect(t, g.pin == landmark_pin(i))
		select_chart_point(&g, landmark_icon(i))
		testing.expect(t, g.pin == landmark_pin(i))
	}
}

@(test)
dial_coordinates_match_points_at_any_scale :: proc(t: ^testing.T) {
	for radius in ([?]f32{96, 142, 246, 400}) {
		dial := Dial{{431, 256}, radius}
		for _, i in chart.pearls {
			symbol := pearl_icon(i)
			restored := dial_pick(dial, dial_point(dial, symbol))
			testing.expect(t, la.length(restored - symbol) < .001)
		}
	}
	testing.expect(t, la.length(pearl_icon(3) - atlas_point(BEACON)) > 21)
	testing.expect(t, la.length(pearl_icon(2) - landmark_icon(BED_ROW)) > 21)
	testing.expect(t, la.length(landmark_icon(1) - landmark_icon(BED_ROW)) > 23)
}

@(test)
map_controls_match_the_dial_on_phone_and_desktop :: proc(t: ^testing.T) {
	r: gpu.Renderer
	r.overlay.em = 48
	for icon in gpu.Icon {
		r.overlay.glyphs[gpu.ICON_BASE + int(icon)] = {width = 64, height = 64}
	}
	for size in ([?][2]u32{{320, 568}, {390, 844}, {667, 375}, {852, 393}, {1280, 720}}) {
		r.width, r.height = size.x, size.y
		s: Screen
		session := Session{game = wakeup()}
		g := &session.game
		g.map_open = true
		pixels := [2]f32{f32(size.x), f32(size.y)}
		view := Viewport{touch = size.x != 1280, width = pixels.x, height = pixels.y}
		begin_screen(&s, &r, view)
		draw_atlas(&s, g)
		testing.expect(t, s.dial.radius > 80)
		testing.expect(t, s.hits[.Dismiss].w >= 44)
		for a, action in s.hits {
			if a.w == 0 {
				continue
			}
			testing.expect(t, a.x >= 0 && a.y >= 0 && a.x + a.w <= s.width && a.y + a.h <= s.height)
			for b, other in s.hits {
				if b.w > 0 && action < other {
					separate := a.x + a.w <= b.x || b.x + b.w <= a.x ||
					            a.y + a.h <= b.y || b.y + b.h <= a.y
					testing.expectf(t, separate, "%v: %v overlaps %v", size, action, other)
				}
			}
		}
		for row in 1 ..= len(LANDMARKS) {
			g.map_open = true
			pt := dial_point(s.dial, landmark_icon(row))
			interface_click(&s, &session, 2 * pt, 2 * pixels)
			testing.expect(t, !g.map_open && g.pin == landmark_pin(row))
		}
		r.overlay.count = 0
	}
}

@(test)
sprite_kind_is_independent_of_pixel_scale :: proc(t: ^testing.T) {
	p: gpu.Overlay
	p.glyphs[gpu.ICON_BASE] = {width = 128, height = 128}
	for scale in ([?]f32{.78, .95, 1, 2, 3}) {
		gpu.begin_panel(&p, 1280, 720, {}, scale)
		gpu.picture(&p, .Basin, 64, 64, 80)
		testing.expect(t, p.quads[p.count-1].shape.z == -2)
	}
}
