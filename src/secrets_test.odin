package main

import "core:testing"

@(test)
manta_responds_only_after_a_visit :: proc(t: ^testing.T) {
	g := wakeup()
	g.phase = .Swim
	tick(&g, {ride = true})
	testing.expect(t, !g.manta_bond && !g.riding && g.banner == 155)

	g.player = chart.manta
	tick(&g, {ride = true})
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
