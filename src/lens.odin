package main

// A round has its own clock. The dive, its timers, camera and discoveries
// stay exactly where the player left them, including during the opening call.
Animal :: enum {Turtle, Ray, Whale, Jellyfish, Fish}
Lens_Phase :: enum {Closed, Arriving, Asking, Leaving}
CHOICES :: 3
ARRIVAL_TICKS :: 39
FAREWELL_TICKS :: 151
SHAKE_TICKS :: 22

Lens :: struct {
	phase: Lens_Phase,
	ticks, solved, departure: int,
	seen: [Animal]bool,
	last: Animal,
	animal: Animal,
	choices: [CHOICES]Animal,
	missed: [CHOICES]bool,
	focus, shake: int,
}

open_lens :: proc(g: ^Game) {
	q := &g.lens
	// Choose from the remaining animals at the instant the player lifts
	// the lens. Avoid repeats even where two groups of five meet.
	available: [len(Animal)]Animal
	count := 0
	for animal in Animal {
		if q.seen[animal] || (q.solved > 0 && q.last == animal) {
			continue
		}
		available[count] = animal
		count += 1
	}
	begin_question(g, available[(g.tick + q.solved) % count])
}

begin_question :: proc(g: ^Game, animal: Animal) {
	q := &g.lens
	turn := q.solved
	correct := (turn * 2 + g.tick / 17 + 1) % CHOICES
	start := (g.tick / 7 + turn) % (len(Animal) - 1)
	q.phase = .Arriving
	q.animal = animal
	q.focus = -1
	q.choices[correct] = q.animal
	for i in 1 ..< CHOICES {
		offset := 1 + (start + i - 1) % (len(Animal) - 1)
		q.choices[(correct + i) % CHOICES] = Animal((int(animal) + offset) % len(Animal))
	}
	g.events += {.Star}
}

close_lens :: proc(g: ^Game) {
	q := &g.lens
	q^ = {solved = q.solved, seen = q.seen, last = q.last}
}

guess_animal :: proc(g: ^Game, choice: int) {
	q := &g.lens
	if q.phase != .Asking || choice < 0 || choice >= CHOICES || q.missed[choice] {
		return
	}
	q.focus = choice
	if q.choices[choice] != q.animal {
		q.missed[choice] = true
		q.shake = SHAKE_TICKS
		g.events += {.Second}
		return
	}
	q.solved += 1
	q.last = q.animal
	q.seen[q.animal] = true
	if q.solved % len(Animal) == 0 {
		q.seen = {}
	}
	q.phase = .Leaving
	q.departure = q.ticks
	q.shake = 0
	g.events += {.Star, .Third}
}

focus_answer :: proc(q: ^Lens, step: int) {
	if q.phase != .Asking {
		return
	}
	if q.focus < 0 {
		q.focus = CHOICES - 1 if step > 0 else 0
	}
	q.shake = 0
	for _ in 0 ..< CHOICES {
		q.focus = (q.focus + step + CHOICES) % CHOICES
		if !q.missed[q.focus] {
			return
		}
	}
}

tick_lens :: proc(g: ^Game) {
	q := &g.lens
	q.ticks += 1
	q.shake = max(0, q.shake - 1)
	switch q.phase {
	case .Arriving:
		if q.ticks >= ARRIVAL_TICKS {
			q.phase = .Asking
		}
	case .Leaving:
		switch q.ticks - q.departure {
		case 12:
			g.events += {.Fifth}
		case 24:
			g.events += {.Sixth}
		case FAREWELL_TICKS:
			close_lens(g)
		}
	case .Asking, .Closed:
	}
}
