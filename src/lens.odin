package main

// A round has its own clock. The dive, its timers, camera and discoveries
// stay exactly where the player left them, including during the opening call.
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
	// the lens. Avoid repeats even between two full circuits of the ocean.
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

// A broad name like "Скат" can fit a manta too. Avoid making a player
// choose between two true descriptions of the same animal.
overlapping_names :: proc(a, b: Animal) -> bool {
	if a == b {
		return true
	}
	first, second := min(a, b), max(a, b)
	#partial switch first {
	case .Ray:
		return second == .Manta || second == .Sawfish
	case .Whale:
		return second == .Beluga || second == .Narwhal || second == .Orca || second == .Dolphin
	case .Dolphin:
		return second == .Orca
	case .SeaSnail:
		return second == .SeaBunny
	}
	return false
}

// Keep replays deterministic without making the two distractors consecutive
// neighbours in the field guide. A draw never touches the world simulation.
question_draw :: proc(seed: ^u32, count: int) -> int {
	seed^ = seed^ * 1664525 + 1013904223
	return int(seed^ >> 16) % count
}

begin_question :: proc(g: ^Game, animal: Animal) {
	q := &g.lens
	seed := 1 + u32(g.tick) + 71 * u32(q.solved) + 1879 * u32(animal)
	correct := question_draw(&seed, CHOICES)
	q.phase = .Arriving
	q.animal = animal
	q.focus = -1
	q.choices[correct] = q.animal
	for slot in 0 ..< CHOICES {
		if slot == correct {
			continue
		}
		available: [len(Animal)]Animal
		count := 0
		for candidate in Animal {
			compatible := !overlapping_names(animal, candidate)
			for previous in q.choices[:slot] {
				if overlapping_names(previous, candidate) {
					compatible = false
				}
			}
			if compatible {
				available[count] = candidate
				count += 1
			}
		}
		q.choices[slot] = available[question_draw(&seed, count)]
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
