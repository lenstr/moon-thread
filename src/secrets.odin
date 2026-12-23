package main

import "core:math"
import la "core:math/linalg"

// High over the lagoon at the beginning of the orbit, then down into the
// trench behind the aqueduct. The visual pose and the encounter share a path.
leviathan_pose :: proc(t: f32) -> (p: V3, yaw, pitch: f32) {
	angle := (t - 17.65) * .064
	s, c := math.sin(angle), math.cos(angle)
	depth := .5 - .5 * c
	p = {-33 * s, 10.8 + .6 * math.sin(t * .62) - 48 * depth * depth * depth, -96 + 52 * c}
	dy := .372 * math.cos(.62 * t) - 4.608 * depth * depth * s
	speed := V3{-2.112 * c, dy, -3.328 * s}
	yaw = math.atan2(-speed.x, -speed.z)
	pitch = math.atan2(dy, la.length(speed.xz))
	return
}

nearby_giant :: proc(g: ^Game) -> int {
	t := f32(g.tick) * TICK
	if la.length(whale_position(t) - g.player) < 8.2 {
		return 57
	}
	pos, yaw, pitch := leviathan_pose(t)
	axis := V3{-math.sin(yaw) * math.cos(pitch), math.sin(pitch), -math.cos(yaw) * math.cos(pitch)}
	delta := g.player - pos
	if la.length(delta - axis * clamp(la.dot(delta, axis), -9, 9)) < 9 {
		return 58
	}
	return 0
}

hidden_response :: proc(g: ^Game) {
	if i := weaver_nearby(g); i >= 0 {
		g.dyes[i] = true
		g.color = i + 1
		g.events += {.Second, .Sixth}
		notify(g, 157 + g.color, 207)
		return
	}
	if !g.crystal && la.length(g.player - chart.cavern) < 5.8 {
		g.crystal = true
		g.events += {.Root, .Fifth}
		notify(g, 148, 193)
		return
	}
	if gate, d := nearest(g.player, chart.passages[:]); d < 5.5 {
		if g.passage_tick > 0 && g.tick - g.passage_tick < 92 {
			return
		}
		g.shortcuts[gate / 2] = true
		target := chart.passages[gate ~ 1]
		dir := la.normalize(SEA_CENTER - target.xz)
		g.player = target + V3{dir.x, 0, dir.y} * 2.85
		g.velocity = {}
		g.dash = 0
		g.yaw = math.atan2(-dir.x, -dir.y)
		g.pitch = .18
		g.heading = g.yaw
		g.stroke = {phase = g.stroke.phase}
		g.passage_tick = g.tick
		if g.escorting {
			g.child_pos = g.player + V3{0, 0.6, 2}
		}
		pulse(g)
		notify(g, 140, 150)
		return
	}
	t := f32(g.tick) * TICK
	switch nearby_giant(g) {
	case 57:
		g.echo = whale_position(t)
		g.events += {.Whale}
		g.whale_song = true
		notify(g, 141, 235)
	case 58:
		g.echo, _, _ = leviathan_pose(t)
		g.events += {.Deep}
		g.deep_song = true
		notify(g, 142, 235)
	case:
		return
	}
	g.song_tick = g.tick
}

sonar_duration :: proc(g: ^Game) -> int {
	return 2 * SONAR_TICKS if tally(g.strings[:]) == STRINGS else SONAR_TICKS
}

Harp_String :: struct {
	struck: bool,
	last_touch: int,
}

// The journal remembers which strings have sounded. Touch times belong to this dive.
harp_strings :: proc(g: ^Game) -> #soa[]Harp_String {
	return soa_zip(struck = g.strings[:], last_touch = g.plucked[:])
}

play_harp :: proc(g: ^Game) {
	p := g.player - chart.harp
	if math.abs(p.z) > 1.26 || math.abs(p.x) > 9.5 || math.abs(p.y) > 7.7 {
		return
	}
	for &wire, i in harp_strings(g) {
		x := f32(i - 2) * 4
		if math.abs(p.x - x) > 1.25 {
			continue
		}
		if wire.last_touch == 0 || g.tick - wire.last_touch > 28 {
			g.events += {Sound(int(Sound.Root) + i)}
			if !wire.struck {
				wire.struck = true
				g.recharge = {}
				if tally(g.strings[:]) == STRINGS {
					notify(g, 154, 216)
					g.sonar = sonar_duration(g)
					pulse(g)
				}
			}
		}
		wire.last_touch = g.tick
	}
}

call_manta :: proc(g: ^Game) {
	// A ride can be the very first move. Pick up the wand exactly as
	// swimming out of the shell would, without skipping the dive state.
	if g.phase == .Waking {
		g.phase = .Answer
		g.pickup_tick = g.tick
	}
	if g.phase == .Answer {
		cast_spell(g)
	}
	if g.riding {
		g.riding = false
		notify(g, 145, 117)
	} else {
		g.manta_bond = true
		g.riding = true
		g.events += {.Root, .Third, .Fifth}
		notify(g, 144, 178)
	}
	pulse(g)
}

WEAVERS :: 4

weaver_nearby :: proc(g: ^Game) -> int {
	for owned, i in g.dyes {
		if owned {
			continue
		}
		p := jelly_pos(JELLIES - WEAVERS + i, f32(g.tick) * TICK)
		// The long tentacles can be reached from below as well as at the bell.
		delta := g.player - p
		delta.y -= clamp(delta.y, -10, 0)
		if la.length(delta) < 9.2 {
			return i
		}
	}
	return -1
}

change_yarn :: proc(g: ^Game) {
	if tally(g.dyes[:]) == 0 {
		notify(g, 162)
		return
	}
	for _ in 0 ..= WEAVERS {
		g.color = (g.color + 1) % (WEAVERS + 1)
		if g.color == 0 || g.dyes[g.color-1] {
			g.events += {.Sixth}
			notify(g, 157 + g.color)
			return
		}
	}
}
