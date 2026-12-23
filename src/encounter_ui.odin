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
	if clip.w <= .5 || abs(clip.x) > clip.w || abs(clip.y) > clip.w || hidden_by_lumi(f, actor, pos) {
		return
	}
	at := (clip.xy * [2]f32{.5, -.5} / clip.w + .5) * [2]f32{s.width, s.height}
	id := species(actor)
	name := ANIMALS[id].name
	fresh := g.encounter.celebrate_until > g.tick
	short := s.bottom - s.top < 470
	em := f32(16) if s.touch || short else f32(19)
	key_w := f32(0) if s.touch else f32(36)
	name_width := max(gpu.text_width(s.panel, em, name), 115 if fresh else 69)
	w := min(s.right - s.left - 20, name_width + 56 + key_w)
	h := f32(48) if short else f32(57)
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
		// On touch screens the action prompt takes up to two lines
		// under the depth meter, even in landscape.
		top = s.top + (124 if s.touch else 61)
		bottom = s.bottom - 65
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
	if short && s.touch && y + h > s.bottom - 210 {
		// Keep the interactive name between the two thumb zones.
		padding := min(158, (s.right - s.left - w) * .5)
		x = clamp(x, s.left + padding + w * .5, s.right - padding - w * .5)
	}
	box := Box{x - w * .5, y, w, h}
	s.hits[.Listen] = box
	target := clamp(gap, 24, 76)
	s.subject = {at.x - target, at.y - target, 2 * target, 2 * target}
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
	beat := 1 + .11 * math.sin(f.eye_time.w * 7) if fresh else f32(1)
	gpu.picture(s.panel, .Volume, box.x + 22, middle, 24 * beat, edge)
	if !s.touch {
		gpu.panel_rect(s.panel, box.x + w - 38, middle - 13, 26, 26, GOLD, 8)
		label(s, "B", box.x + w - 25, middle, 17, INK, 0, true)
	}
	text_x := x + 12 - key_w * .5
	text_w := w - 47 - key_w
	label(s, name, text_x, middle - 9, em, PEARL, text_w, true)
	buf: [56]u8
	action := "Слушать"
	if fresh {
		action = fmt.bprintf(buf[:], "Слушать  ·  %d/%d", tally(g.met[:]), len(Animal))
		gpu.picture(s.panel, .Star, box.x + 9, box.y + 3, 19, GOLD)
	}
	label(s, action, text_x, middle + 11, 14, edge, text_w, true)
}

draw_story :: proc(s: ^Screen, g: ^Game, f: ^Frame, wild: ^gpu.Wild_Poses) {
	actor := g.story.actor
	entry := &ANIMALS[species(actor)]
	pos := actor_position(f, wild, actor)
	clip := f.world_clip * V4{pos.x, pos.y, pos.z, 1}
	age := f32(g.tick - g.story.start) * TICK
	if clip.w > .5 && age < 3.8 {
		// A little arc of rising sparks follows the speaker, even in a shoal.
		at := (clip.xy * [2]f32{.5, -.5} / clip.w + .5) * [2]f32{s.width, s.height}
		for i in 0 ..< 7 {
			k := f32(i)
			life := (age - k * .22) / 2.4
			if life <= 0 || life >= 1 {
				continue
			}
			x := at.x + (27 + 22 * life) * math.cos(2.4 * k + life)
			y := at.y - 16 - 76 * life
			size := (18 + k) * math.sin(math.PI * life)
			gpu.picture(s.panel, .Glow, x, y, size, GOLD if i % 2 == 0 else MINT)
		}
	}
	width := s.right - s.left
	compact := s.touch || width < 720
	short := s.bottom - s.top < 470
	em := f32(16) if compact else f32(21)
	w := min(672, width - (20 if compact else 214))
	// In landscape, tuck the story between the stick and the swim
	// controls. In portrait the free band is above the swimmer.
	// Match the edges and control diameters in web/touch.css. Account
	// for the lens moving to the left of the wand on very short screens.
	edge := clamp(s.width * .032, 14, 36)
	button := clamp(s.height * .126, 46, 56)
	stick_end := s.left + edge + clamp(s.height * .31, 100, 132) + 10
	swim_start := s.right - edge - 2.33 * button - 22
	if s.height <= 300 {
		swim_start -= button + 12
	}
	between := s.touch && short && swim_start - stick_end >= 192
	if between {
		w = min(w, swim_start - stick_end)
		em = 14
	} else if s.touch && short && s.height <= 375 {
		// In a narrow split view, leave the last column for the lens.
		w -= edge + button
		em = 14
	}
	lines, count, longest := caption_lines(s.panel, entry.story, em, w - 34)
	w = min(w, max(280, longest + 40))
	line_h := em + 4
	h := 59 + line_h * f32(count)
	x := (s.left + s.right - w) * .5
	y := s.bottom - h - 24
	if between {
		x = (stick_end + swim_start - w) * .5
		y = s.bottom - h - 10
	} else if s.touch {
		if short && s.height <= 375 {
			x = s.left + 10
		}
		y = s.top + (65 if short || width < 670 else 91)
	}
	plate(s, {x, y, w, h}, 23, {7, 25, 55, 246}, GOLD)
	round_button(s, .Listen, .Close, x + w - 25, y + 25, 44)
	icon := gpu.Icon.Muted if g.story.unavailable else gpu.Icon.Volume
	gpu.picture(s.panel, icon, x + 27, y + 24, 22, GOLD)
	label(s, entry.name, x + 48, y + 24, em + 1, GOLD, w - 104)
	for line, i in lines[:count] {
		label(s, line, x + 17, y + 48 + line_h * (f32(i) + .5), em, PEARL, w - 34)
	}
}
