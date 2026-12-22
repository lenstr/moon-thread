package main

import "core:fmt"
import "core:math"
import la "core:math/linalg"
import "gpu"

GUIDE_PAGES :: len(Animal) / PER_BANK
ENCOUNTER_TICKS :: 150
HABITATS := [GUIDE_PAGES]string{
	"У раковины и в лагуне", "Среди знакомых рифов",
	"Янтарные отмели", "Сад вееров", "Ледяные арки", "Лес ламинарий",
	"Синие фонари", "Жемчужные гроты", "Каменные паруса", "Луг морских лилий",
}

Field_Guide :: struct {
	open: bool,
	cursor: int,
	tracked: Animal,
	arrival: int,
}

ray_position :: proc(p, side, back: V3, swim, t: f32) -> V3 {
	bob := .14 * math.sin(t * 2.55)
	shore := V3{1.02, 1.24 + bob, .52}
	alongside := p + side * 1.48 + V3{0, bob - .29, 0} - back * (.70 + .7 * math.sin(t*.9))
	return shore + swim * (alongside - shore)
}

// Make space for the animal as the player approaches. Ease the companion
// back to the shoulder after the meeting, staying above the seabed.
ray_at_encounter :: proc(g: ^Game, pos, side: V3) -> V3 {
	if g.guide.tracked == .Ray {
		return pos
	}
	shift := f32(0)
	if g.pin == ANIMAL_PIN {
		distance := la.length(animal_position(g, g.guide.tracked) - g.player)
		shift = ease((13 - distance) / 6)
	} else if g.guide.arrival > g.tick {
		shift = ease(f32(g.guide.arrival - g.tick) / 96)
	}
	if shift == 0 {
		return pos
	}
	new_pos := pos + side * (1.19 * shift)
	new_pos.y = max(floor_y(new_pos) + .36, pos.y - .76 * shift)
	return line_of_sight(pos, new_pos, .24)
}

animal_position :: proc(g: ^Game, id: Animal) -> V3 {
	t := f32(g.tick) * TICK
	#partial switch id {
	case .Turtle:
		return g.child_pos
	case .Ray:
		swim := f32(0)
		if g.phase != .Waking && g.phase != .Answer {
			swim = ease(f32(g.tick - g.swim_tick) / 80)
		}
		c, s := math.cos(g.yaw), math.sin(g.yaw)
		return ray_position(g.player, {c, 0, -s}, {s, 0, c}, swim, t)
	case .Manta:
		if g.mount > 0 {
			return g.player - V3{0, SADDLE_HEIGHT, 0}
		}
		return chart.manta + V3{0, .21 * math.cos(1.46 * t), 0}
	case .Jellyfish:
		return jelly_pos(STITCHES, t)
	case .Whale:
		return whale_position(t)
	case:
		p, _, _, _ := wild_pose(id, t)
		return p
	}
}

follow_animal :: proc(g: ^Game, index: int) {
	g.guide.cursor = index
	g.guide.tracked = Animal(index)
	set_course(g, ANIMAL_PIN)
}

check_animal_arrival :: proc(g: ^Game) {
	id := g.guide.tracked
	p := animal_position(g, id)
	reach := max(3.2, ANIMALS[id].size + 2.4)
	if id == .Whale || id == .Manta {
		reach = 6.7
	}
	if la.length(p - g.player) <= reach && la.length(line_of_sight(g.player, p, 0) - p) < .3 {
		g.pin = 0
		g.guide.arrival = g.tick + ENCOUNTER_TICKS
		g.events += {.Third}
	}
}

guide_key :: proc(g: ^Game, key: Key) {
	guide := &g.guide
	#partial switch key {
	case .L, .ESCAPE:
		guide.open = false
	case .TAB:
		guide.open = false
		g.map_open = false
	case .X:
		set_course(g, 0)
	case .LEFT, .A:
		guide.cursor = (guide.cursor + len(Animal) - PER_BANK) % len(Animal)
	case .RIGHT, .D:
		guide.cursor = (guide.cursor + PER_BANK) % len(Animal)
	case .UP, .W:
		guide.cursor = (guide.cursor + len(Animal) - 1) % len(Animal)
	case .DOWN, .S:
		guide.cursor = (guide.cursor + 1) % len(Animal)
	case .RETURN, .SPACE, .E:
		follow_animal(g, guide.cursor)
	}
}

guide_click :: proc(g: ^Game, action: UI_Action) {
	#partial switch action {
	case .Dismiss:
		guide_key(g, .ESCAPE)
	case .Previous:
		guide_key(g, .LEFT)
	case .Next:
		guide_key(g, .RIGHT)
	case .Animal_1 ..= .Animal_5:
		start := g.guide.cursor / PER_BANK * PER_BANK
		follow_animal(g, start + int(action) - int(UI_Action.Animal_1))
	}
}

draw_animal_course :: proc(s: ^Screen, g: ^Game) -> bool {
	near := g.guide.arrival > g.tick
	if !near && g.pin != ANIMAL_PIN || g.phase == .Waking || g.phase == .Answer {
		return false
	}
	if near && g.encounter.actor != 0 && species(g.encounter.actor) == g.guide.tracked {
		return true
	}
	name := ANIMALS[g.guide.tracked].name
	buf: [128]u8
	text: string
	if near {
		text = fmt.bprintf(buf[:], "%s рядом  ·  Осмотритесь", name)
	} else {
		target := animal_position(g, g.guide.tracked)
		distance := int(math.round(la.length(g.player - target)))
		depth := int(math.round(SURFACE_Y - target.y))
		text = fmt.bprintf(buf[:], "%s  ·  %d м  ·  Глубина %d м", name, distance, depth)
	}
	compact := s.touch || s.right - s.left < 720
	em := f32(15) if compact else 19
	w := min(s.right - s.left - (24 if s.touch else 154), gpu.text_width(s.panel, em, text) + 60)
	if s.touch && s.bottom - s.top < 460 {
		w = min(w, s.right - s.left - 182)
	}
	x := (s.left + s.right) * .5
	y := s.bottom - 49
	if s.touch {
		y = s.top + (87 if s.right - s.left < 670 || s.bottom - s.top < 490 else 113)
	}
	plate(s, {x - w * .5, y - 22, w, 44}, 22, INK, MINT if near else GOLD)
	gpu.picture(s.panel, .Check if near else .Pin, x - w * .5 + 21, y, 22, MINT if near else GOLD)
	label(s, text, x + 12, y, em, PEARL, w - 51, true)
	return true
}

guide_location :: proc(s: ^Screen, g: ^Game, center: [2]f32, radius: f32) {
	dial := Dial{center, radius}
	p := s.panel
	gpu.picture(p, .Basin, center.x, center.y, 2.16 * radius)
	for pos in chart.districts {
		point := dial_point(dial, atlas_point(pos))
		gpu.picture(p, .Glow, point.x, point.y, 18, SEAFOAM)
	}
	here := dial_point(dial, atlas_point(g.player))
	goal := animal_position(g, Animal(g.guide.cursor))
	point := dial_point(dial, atlas_point(goal))
	delta := point - here
	steps := clamp(int(la.length(delta) / 9), 1, 80)
	for i in 1 ..< steps {
		dot := here + delta * (f32(i) / f32(steps))
		gpu.panel_rect(p, dot.x - 1.6, dot.y - 1.6, 3.2, 3.2, GOLD, 2)
	}
	gpu.panel_rect(p, here.x - 5, here.y - 5, 10, 10, MINT, 5)
	gpu.picture(p, .Pin, point.x, point.y - 12, 32, GOLD)
}

guide_row :: proc(s: ^Screen, g: ^Game, row: int, b: Box) {
	index := g.guide.cursor / PER_BANK * PER_BANK + row
	id := Animal(index)
	current := g.guide.cursor == index
	s.hits[UI_Action(int(UI_Action.Animal_1) + row)] = b
	plate(s, b, 15, gpu.Ink{20, 66, 104, 255} if current else INK, GOLD if current else EDGING)
	p := animal_position(g, id)
	distance := int(math.round(la.length(p - g.player)))
	depth := int(math.round(SURFACE_Y - p.y))
	buf: [96]u8
	info := fmt.bprintf(buf[:], "%d м от Люми  ·  Глубина %d м", distance, depth)
	y := b.y + b.h * .5
	start := b.x + 17
	w := b.w - 64
	if g.met[index] {
		gpu.picture(s.panel, .Check, start + 7, y, 22, MINT)
		start += 26
		w -= 26
	}
	if b.h < 55 && b.w > 385 {
		label(s, ANIMALS[id].name, start, y, 17, PEARL, w * .47)
		label(s, info, start + 5 + w * .47, y, 14, SEAFOAM, w * .53)
	} else {
		label(s, ANIMALS[id].name, start, y - 9, 17 if b.h < 56 else 20, PEARL, w)
		label(s, info, start, y + 11, 13 if b.h < 56 else 15, SEAFOAM, w)
	}
	tracked := g.pin == ANIMAL_PIN && id == g.guide.tracked
	gpu.picture(s.panel, .Pin if tracked else .Next, b.x + b.w - 25, y, 21, GOLD if current else MINT)
}

draw_field_guide :: proc(s: ^Screen, g: ^Game) {
	w := min(1010, s.right - s.left - 12)
	h := min(654, s.bottom - s.top - 12)
	wide := w >= 800 && h >= 486
	if !wide {
		w = min(w, 608)
	}
	x, y := (s.left + s.right - w) * .5, (s.top + s.bottom - h) * .5
	plate(s, {x, y, w, h}, 26, {7, 23, 50, 252}, GOLD)
	if wide {
		radius := min((h - 127) * .43, w * .21)
		center := x + w * .25
		guide_location(s, g, {center, y + h * .49}, radius)
		label(s, "Выберите животное, чтобы проложить путь", center, y + h - 36, 16, SEAFOAM, w * .44, true)
		x += w * .5
		w *= .5
	}
	short := h < 425
	round_button(s, .Dismiss, .Close, x + w - 31, y + 32, 44)
	buf: [96]u8
	page := g.guide.cursor / PER_BANK
	first := page * PER_BANK
	local := tally(g.met[first:first + PER_BANK])
	total := tally(g.met[:])
	nav_y := y + 32
	nav_w := w - 53
	if !short {
		count := fmt.bprintf(buf[:], "Встречено %d из %d", total, len(Animal))
		label(s, count, x + 20, y + 33, 22, MINT, w - 150)
		pages := fmt.bprintf(buf[:], "%d / %d", page + 1, GUIDE_PAGES)
		label(s, pages, x + w - 95, y + 33, 15, SEAFOAM, 53, true)
		nav_y += 58
		nav_w = w
	}
	round_button(s, .Previous, .Back, x + 31, nav_y, 44)
	round_button(s, .Next, .Next, x + nav_w - 31, nav_y, 44)
	area := fmt.bprintf(buf[:], "%s  ·  %d/%d", HABITATS[page], local, PER_BANK)
	label(s, area, x + nav_w * .5, nav_y - (9 if short else 0), 19, GOLD, nav_w - 119, true)
	if short {
		count := fmt.bprintf(buf[:], "Встречено %d из %d", total, len(Animal))
		label(s, count, x + nav_w * .5, nav_y + 12, 14, MINT, nav_w - 119, true)
	}
	top := nav_y + 29
	footer := f32(51) if h > 490 && !wide else 12
	height := min(91, (y + h - top - footer) / PER_BANK)
	gap := clamp(height - 44, 2, 9)
	for i in 0 ..< PER_BANK {
		guide_row(s, g, i, {x + 12, top + f32(i) * height, w - 24, height - gap})
	}
	if footer > 12 {
		label(s, "Выберите животное, чтобы проложить путь", x + w * .5, y + h - 30, 15, SEAFOAM, w - 35, true)
	}
}
