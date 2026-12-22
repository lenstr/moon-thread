package main

valid_journal :: proc(snapshot: Journal) -> bool {
	book := snapshot
	if book.color < 0 || book.color > WEAVERS || book.color > 0 && !book.dyes[book.color-1] {
		return false
	}
	if (tally(book.linked[:]) == STITCHES) != book.lit[.Garden] ||
	   (tally(book.gates[:]) == GATE_COUNT) != book.lit[.Rings] ||
	   (tally(book.seals[:]) == NOTES) != book.lit[.Wreck] {
		return false
	}
	total := 0
	for lit in book.lit {
		total += int(lit)
	}
	return !book.beacon_lit || total >= LIGHTS_NEEDED
}

reset_dive :: proc(g: ^Game, book: Journal) {
	// R passes g.book itself. Copy it before replacing the entire game.
	saved := book
	g^ = wakeup()
	g.book = saved
	// Watching the ray beside the shell does not answer the two bells.
	// Preserve the opening if the journal only contains animal sightings.
	saved.met = {}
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
