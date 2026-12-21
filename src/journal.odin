package main

reset_dive :: proc(g: ^Game, book: Journal) {
	// R passes g.book itself. Copy it before replacing the entire game.
	saved := book
	g^ = wakeup()
	g.book = saved
	if saved != {} {
		if saved.lit[.Turtles] {
			g.child_pos = chart.mother + V3{4.6, 0, 0}
		}
		g.phase = .Answer
		g.pickup_tick = 1
		cast_spell(g)
		notify(g, 47)
	}
}
