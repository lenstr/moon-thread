package main

import "core:fmt"
import "core:math"
import la "core:math/linalg"
import "gpu"

// Keep one name anchored to the animal, above or below the silhouette.
// Only the label moves inside the safe area. The dots still point at it.
draw_encounter :: proc(s: ^Screen, g: ^Game, f: ^Frame, wild: ^gpu.Wild_Poses) {
	actor := g.encounter.actor
	if actor == 0 {
		return
	}
	pos := actor_position(f, wild, actor)
	clip := f.world_clip * V4{pos.x, pos.y, pos.z, 1}
	if clip.w <= .5 || abs(clip.x) > clip.w || abs(clip.y) > clip.w {
		return
	}
	at := (clip.xy * [2]f32{.5, -.5} / clip.w + .5) * [2]f32{s.width, s.height}
	id := species(actor)
	name := ANIMALS[id].name
	fresh := g.encounter.celebrate_until > g.tick
	short := s.bottom - s.top < 470
	em := f32(16) if s.touch || short else f32(19)
	w := min(s.right - s.left - 20, max(gpu.text_width(s.panel, em, name) + 56, 154 if fresh else 98))
	h := f32(58) if fresh && !short else f32(44)
	clearance := f32(.57) * max(.68, ANIMALS[id].size)
	if actor >= FISH_ID {
		clearance = .11
	} else if actor == WHALE {
		clearance = 1.65
	} else if actor == TURTLE || actor == MANTA {
		clearance = 1.15
	}
	gap := clamp(clearance * s.height / (2 * clip.w * f.forward.w), 14, s.height * .18)
	top := s.top + (118 if s.touch else 98)
	bottom := s.bottom - (158 if s.touch else 114)
	if short {
		top, bottom = s.top + 61, s.bottom - 65
	}
	x := clamp(at.x, s.left + 10 + w * .5, s.right - 10 - w * .5)
	y := at.y - gap - h - 15
	below := at.y + gap + 15
	// In portrait a badge at the companion's usual shoulder height can
	// cover Lumi's face. Use open water below the animal instead.
	hero := f.world_clip * V4{f.hero.x, f.hero.y, f.hero.z, 1}
	face := (hero.xy * [2]f32{.5, -.5} / max(.1, hero.w) + .5) * [2]f32{s.width, s.height}
	head := .42 * s.height / (2 * max(.1, hero.w) * f.forward.w)
	overlaps := abs(x - face.x) < w * .5 + head && abs(y + h * .5 - face.y) < h * .5 + head
	if y < top || overlaps && below + h < bottom {
		y = below
	}
	y = clamp(y, top, max(top, bottom - h))
	box := Box{x - w * .5, y, w, h}
	edge := GOLD if fresh else MINT
	anchor := [2]f32{clamp(at.x, box.x + 14, box.x + w - 14), clamp(at.y, y, y + h)}
	to := at - anchor
	length := la.length(to)
	if length > gap {
		direction := to / length
		for i := f32(6); i < length - gap; i += 7 {
			point := anchor + direction * i
			gpu.panel_rect(s.panel, point.x - 1.5, point.y - 1.5, 3, 3, edge, 1.5)
		}
	}
	plate(s, box, 21, INK, edge)
	middle := y + h * .5
	icon := gpu.Icon.Check if g.met[int(id)] else gpu.Icon.Eye
	if fresh {
		icon = .Star
	}
	beat := 1 + .11 * math.sin(f.eye_time.w * 7) if fresh else f32(1)
	gpu.picture(s.panel, icon, box.x + 22, middle, 23 * beat, edge)
	two_lines := fresh && !short
	label(s, name, x + 12, middle - (10 if two_lines else 0), em, PEARL, w - 47, true)
	if two_lines {
		buf: [48]u8
		count := fmt.bprintf(buf[:], "Встречено %d/%d", tally(g.met[:]), len(Animal))
		label(s, count, x + 12, middle + 11, 14, GOLD, w - 44, true)
	}
}
