#+build !js

package main

import la "core:math/linalg"
import "core:os"
import "core:testing"

@(test)
atlas_symbols_lead_to_their_depth :: proc(t: ^testing.T) {
	g := wakeup()
	g.phase = .Swim
	// Unknown gifts leave a free pin in the water column.
	gifts := [3]V3{chart.manta, chart.cavern, chart.harp}
	for p in gifts {
		atlas_click(&g, atlas_point(p), {1280, 720})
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
		// 16:10 Retina window with a letterboxed atlas.
		atlas_click(g, icon * 1.25 + [2]f32{0, 50}, {1600, 1000})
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
	for i in 1 ..= BEACON_PIN {
		p := BEACON if i == BEACON_PIN else site_center(Site(i - 1))
		atlas_click(&g, atlas_point(p), {1280, 720})
		testing.expect(t, g.pin == i)
	}
}

@(test)
pearl_symbols_match_the_baked_map :: proc(t: ^testing.T) {
	bytes, err := os.read_entire_file("assets/hud.mesh", context.allocator)
	if !testing.expect(t, err == nil) {
		return
	}
	defer delete(bytes)
	data := bytes
	hud, ok := read_mesh(&data)
	if !testing.expect(t, ok) {
		return
	}
	// Count the vertices of each four-point star near its clickable centre.
	near: [PEARLS]int
	for vertex in hud.vertices {
		i := int(vertex.data.y) - 230
		if i >= 0 && i < PEARLS && la.length(vertex.position.xy - pearl_icon(i)) < 6.5 {
			near[i] += 1
		}
	}
	for count, i in near {
		testing.expectf(t, count >= 16, "Pearl %d has a displaced symbol", i)
	}
	testing.expect(t, la.length(pearl_icon(3) - atlas_point(BEACON)) > 21)
}
