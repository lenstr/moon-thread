package main

import "core:math"
import la "core:math/linalg"

SINGERS :: 2
DUET_BEAT :: 24
DUET_TICKS :: 8 * DUET_BEAT
DUET_NOTES := [?]Events{{.Root}, {.Third}, {.Fifth}, {.Sixth}, {.Fifth}, {.Third}, {.Root, .Fifth}}

// Keep the performance in the current dive. A replay has its own clock,
// headings and notes, with no changes to the saved atlas.
Duet :: struct {
	start: int,
	yaw: [SINGERS]f32,
}

can_call_mermaids :: proc(g: ^Game) -> bool {
	if g.phase == .Waking || g.phase == .Answer || g.duet.start > 0 {
		return false
	}
	_, distance := nearest(g.player, chart.mermaids[:])
	return distance < 5
}

start_duet :: proc(g: ^Game) {
	g.duet.start = g.tick
	if g.recharge != {} {
		g.recharge = {}
		notify(g, 165, DUET_TICKS)
	} else {
		notify(g, 164, DUET_TICKS)
	}
}

update_mermaids :: proc(g: ^Game) {
	for &angle, i in g.duet.yaw {
		delta := g.player - chart.mermaids[i]
		distance_sq := la.dot(delta, delta)
		if distance_sq > 22 * 22 || la.dot(delta.xz, delta.xz) < .35 * .35 {
			continue
		}
		// Take the short turn even when Lumi crosses the +/- pi seam.
		goal := math.atan2(-delta.x, -delta.z)
		turn := math.atan2(math.sin(goal - angle), math.cos(goal - angle))
		angle += clamp(turn * .095, -.058, .058)
	}
	if g.duet.start == 0 {
		return
	}
	age := g.tick - g.duet.start
	if age >= DUET_TICKS {
		g.duet.start = 0
		return
	}
	beat := age / DUET_BEAT
	if age % DUET_BEAT == 0 && beat < len(DUET_NOTES) {
		g.events += DUET_NOTES[beat]
	}
}

place_mermaids :: proc(f: ^Frame, g: ^Game, time, offset: f32) {
	f.duet = {}
	if g.duet.start > 0 {
		age := max(0, f32(g.tick - g.duet.start) + offset)
		beat_time := age / DUET_BEAT
		beat := int(beat_time)
		if beat < len(DUET_NOTES) {
			phase := beat_time - f32(beat)
			accent := ease(phase * 5) * ease((1 - phase) * 1.4)
			f.duet[beat % SINGERS] = accent
			if beat == len(DUET_NOTES) - 1 {
				f.duet.xy = {accent, accent}
			}
		}
		f.duet.z = age / DUET_TICKS
		f.duet.w = ease(age / 26) * ease((DUET_TICKS - age) / 39)
	}
	for home, i in chart.mermaids {
		phase := time * 1.58 + 2.4 * f32(i)
		side := f32(1 - 2 * i)
		accent := f.duet[i]
		p := home + V3{.155 * math.sin(.51 * phase), .116 * math.cos(phase), .14 * math.sin(phase)}
		p += V3{side * .22, .12, .24} * f.duet.w
		p.y += .19 * accent
		look := g.duet.yaw[i] + .093 * math.sin(phase)
		pitch := clamp((g.player.y - p.y) * .049, -.22, .21) + .036 * math.sin(phase)
		roll := .06 * math.cos(.8 * phase) + side * (.14 * accent - .058)
		f.model[SINGER_START + i] = transform(p, look, pitch) * la.matrix4_rotate_f32(roll, {0, 0, 1})
	}
}
