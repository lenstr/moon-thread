package main

import la "core:math/linalg"
import "gpu"

// Model IDs identify individuals. The journal stores a single entry for
// the whole species, including the two turtles and the repeating schools.
Encounter :: struct {
	actor: int,
	since: int,
	celebrate_until: int,
}

species :: proc(actor: int) -> Animal {
	switch actor {
	case TURTLE, HATCHLING:
		return .Turtle
	case RAY:
		return .Ray
	case WHALE:
		return .Whale
	case JELLY_START ..< WHALE:
		return .Jellyfish
	case MANTA:
		return .Manta
	case OBJECTS ..< FISH_ID:
		return wild_id(actor - OBJECTS)
	case FISH_ID ..< FISH_ID + FISH:
		return .Fish
	}
	unreachable()
}

actor_position :: proc(f: ^Frame, wild: ^gpu.Wild_Poses, actor: int) -> V3 {
	if actor >= FISH_ID {
		return f.school_position[actor - FISH_ID].xyz
	}
	model := &f.model[actor] if actor < OBJECTS else &wild[actor - OBJECTS]
	return {model[0, 3], model[1, 3], model[2, 3]}
}

// Prefer the specific guide target. A school does not replace the large
// butterflyfish on its own reef, nor a mother the missing hatchling.
guide_target :: proc(g: ^Game, actor: int, id: Animal) -> bool {
	if g.pin != ANIMAL_PIN && g.guide.arrival <= g.tick || g.guide.tracked != id {
		return false
	}
	if id == .Jellyfish {
		return actor == JELLY_START + STITCHES
	}
	return actor < FISH_ID && actor != TURTLE
}

// A clear path through the water can still pass through Lumi. Test the
// centre of a small animal against the head, hat and dress in the actual
// swimming pose. A whale or manta remains recognisable on either side.
hidden_by_lumi :: proc(f: ^Frame, actor: int, pos: V3) -> bool {
	if actor == WHALE || actor == MANTA || actor == TURTLE ||
	   actor < FISH_ID && ANIMALS[species(actor)].size > 1.65 {
		return false
	}
	ray := pos - f.eye_time.xyz
	depth := la.dot(ray, ray)
	if depth < .001 {
		return false
	}
	up := V3{f.model[HERO][0, 1], f.model[HERO][1, 1], f.model[HERO][2, 1]}
	for section in ([?][2]f32{{.07, .325}, {.395, .26}, {-.34, .235}}) {
		centre := f.hero.xyz - f.eye_time.xyz + up * section.x
		t := la.dot(centre, ray) / depth
		if t > 0 && t < 1 {
			offset := centre - ray * t
			if la.dot(offset, offset) < section.y * section.y {
				return true
			}
		}
	}
	return false
}

// The same projection and poses feed the name badge and the selection.
// Check cheap distance and screen bounds before tracing through the reef.
focus_animal :: proc(g: ^Game, f: ^Frame, wild: ^gpu.Wild_Poses) -> int {
	best := 0
	lowest := f32(100)
	for actor in RAY ..< FISH_ID + FISH {
		if actor == LEVIATHAN || actor >= SINGER_START && actor < OBJECTS {
			continue
		}
		if actor == MANTA && g.mount > 0 || g.phase == .Answer && actor != RAY {
			continue
		}
		p := actor_position(f, wild, actor)
		delta := p - f.hero.xyz
		d2 := la.dot(delta, delta)
		if d2 > 18 * 18 {
			continue
		}
		id := species(actor)
		reach := f32(5.4) + ANIMALS[id].size
		switch actor {
		case WHALE:
			reach = 18
		case MANTA, TURTLE:
			reach = 9
		case FISH_ID ..< FISH_ID + FISH:
			reach = 3.5
		}
		if d2 > reach * reach {
			continue
		}
		clip := f.world_clip * V4{p.x, p.y, p.z, 1}
		if clip.w < .6 || abs(clip.x) > .94 * clip.w || abs(clip.y) > .91 * clip.w {
			continue
		}
		ndc := clip.xy / clip.w
		score := la.dot(ndc, ndc) + .62 * d2 / (reach * reach)
		if guide_target(g, actor, id) {
			score -= 4
		} else if actor == RAY {
			// A companion at the shoulder should never drown out a reef
			// resident or hide the mount on a narrow screen. The atlas
			// can still deliberately select the little ray while riding.
			leaving := la.length(g.player.xz) > 3.5
			if g.riding || g.met[int(id)] && g.tick > g.encounter.celebrate_until && leaving {
				continue
			}
			score += 3
		} else if actor >= FISH_ID {
			score += .83
		}
		if g.encounter.actor == actor {
			score -= .24
		}
		if score >= lowest || hidden_by_lumi(f, actor, p) {
			continue
		}
		eye := f.eye_time.xyz
		if la.length(line_of_sight(eye, p, 0) - p) > .32 ||
		   la.length(line_of_sight(g.player, p, 0) - p) > .32 {
			continue
		}
		lowest = score
		best = actor
	}
	return best
}

remember_animal :: proc(g: ^Game, actor: int) {
	index := int(species(actor))
	if !g.met[index] {
		g.met[index] = true
		g.encounter.celebrate_until = g.tick + 158
	}
}

// A short glance counts. A single frame at the edge of the view does not.
// Sample at a fixed 10 Hz regardless of the display or interpolated renders.
notice_animal :: proc(g: ^Game, width, height: u32) {
	if width == 0 || height == 0 || g.tick % 6 != 0 ||
	   g.phase == .Waking || g.rest.active || g.map_open || g.lens.phase != .Closed {
		return
	}
	// Keep the bedside clear of the companion ray's story card.
	if by_bed(g) {
		g.encounter = {}
		return
	}
	f: Frame
	wild: gpu.Wild_Poses
	populate_frame(&f, g, width, height, 0, false, wild = &wild)
	actor := focus_animal(g, &f, &wild)
	if actor != 0 && g.encounter.actor != 0 && species(actor) == species(g.encounter.actor) {
		// Looking at another member of the same school keeps the sighting.
		g.encounter.actor = actor
	} else if actor != g.encounter.actor {
		g.encounter = {actor = actor, since = g.tick}
	}
	if g.story.actor != 0 {
		// A conversation hides the next animal's name. Give it a full
		// visible glance after the player closes the subtitle.
		g.encounter.since = g.tick
	} else if actor != 0 && g.tick - g.encounter.since >= 12 {
		remember_animal(g, actor)
	}
}
