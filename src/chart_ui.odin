package main

import "core:fmt"
import "core:math"
import la "core:math/linalg"
import "gpu"

Dial :: struct {
	center: [2]f32,
	radius: f32,
}

Landmark :: struct {
	title, hint: string,
	icon: gpu.Icon,
}

LANDMARKS := [CITY_ROW]Landmark{
	{"Сад лунных медуз", "Сплетите три огонька", .Garden},
	{"Кольца прилива", "Пройдите пять арок", .Rings},
	{"Коралловые лилии", "Помогите черепашонку", .Turtles},
	{"Затонувшая каравелла", "Разбейте три печати рывком", .Wreck},
	{"Поющие источники", "Повторите мелодию", .Chimes},
	{"Дом наутилуса", "Замрите и послушайте", .Spiral},
	{"Обсерватория", "Зажгите маяк тремя огнями", .Beacon},
	{"Домик Люми", "Усните на кроватке до утра", .Moon},
	{"Город русалок", "Зажгите три жемчужины", .Palace},
}

dial_point :: proc(dial: Dial, pt: [2]f32) -> [2]f32 {
	return dial.center + (pt - MAP_CENTER) * (dial.radius / MAP_RADIUS)
}

dial_pick :: proc(dial: Dial, pt: [2]f32) -> [2]f32 {
	return MAP_CENTER + (pt - dial.center) * (MAP_RADIUS / dial.radius)
}

landmark_status :: proc(g: ^Game, i: int) -> (found, lit: bool) {
	if i + 1 == BED_ROW {
		return true, false
	}
	if i + 1 == CITY_ROW {
		count := tally(g.lanterns[:])
		return count > 0, count == LANTERNS
	}
	if i == SITES {
		return true, g.beacon_lit
	}
	return g.found[Site(i)], g.lit[Site(i)]
}

landmark_hint :: proc(g: ^Game, row: int, lit: bool) -> string {
	if row == CITY_ROW {
		hints := [?]string{
			"Зажгите три жемчужины", "Горит 1 из 3 огней",
			"Горят 2 из 3 огней", "Все три огня горят",
		}
		return hints[tally(g.lanterns[:])]
	}
	if lit {
		return "Маяк зажжён" if row == BEACON_PIN else "Огонь зажжён"
	}
	return LANDMARKS[row-1].hint
}

draw_dial :: proc(s: ^Screen, g: ^Game) {
	dial := s.dial
	p := s.panel
	c, radius := dial.center, dial.radius
	scale := radius / MAP_RADIUS
	gpu.picture(p, .Basin, c.x, c.y, radius * 2.16)
	for pos in chart.districts {
		point := dial_point(dial, atlas_point(pos))
		diameter := max(12, 19 * scale)
		gpu.panel_rect(p, point.x - diameter * .5, point.y - diameter * .5, diameter, diameter, INK, diameter * .5)
		gpu.picture(p, .Lens, point.x, point.y, diameter * .91)
	}
	for v in chart.vents {
		pt := dial_point(dial, atlas_point(v))
		gpu.panel_rect(p, pt.x - 4, pt.y - 4, 8, 8, MINT, 4)
		gpu.panel_rect(p, pt.x - 2.5, pt.y - 2.5, 5, 5, INK, 3)
	}
	for v in chart.gates[1:] {
		pt := dial_point(dial, atlas_point(v))
		gpu.panel_rect(p, pt.x - 3, pt.y - 3, 6, 6, GOLD, 3)
	}
	for v, i in chart.passages {
		if g.shortcuts[i/2] {
			pt := dial_point(dial, atlas_point(v))
			gpu.picture(p, .Glow, pt.x, pt.y, max(10, 19 * scale), MINT if i < 2 else ROSE)
		}
	}
	unlocked := [3]bool{g.manta_bond, g.crystal, tally(g.strings[:]) == STRINGS}
	for v, i in ([3]V3{chart.manta, chart.cavern, chart.harp}) {
		if unlocked[i] {
			pt := dial_point(dial, atlas_point(v))
			gpu.picture(p, .Star, pt.x, pt.y, max(9, 18 * scale), ROSE)
		}
	}
	for pearl, i in pearls(g) {
		near := g.whale_song && g.sonar > 0 && la.length(g.player - pearl.position) < 70
		if pearl.collected || near {
			pt := dial_point(dial, pearl_icon(i))
			gpu.picture(p, .Star, pt.x, pt.y, max(7, 12 * scale), GOLD if pearl.collected else MINT)
		}
	}
	here := dial_point(dial, atlas_point(g.player))
	if g.pin > 0 {
		goal := course_icon(g, destination(g))
		target := dial_point(dial, goal)
		d := target - here
		steps := clamp(int(la.length(d) / 8), 1, 100)
		for j in 1 ..< steps {
			pt := here + d * (f32(j) / f32(steps))
			gpu.panel_rect(p, pt.x - 1.4, pt.y - 1.4, 2.8, 2.8, GOLD, 2)
		}
		gpu.picture(p, .Pin, target.x, target.y - 10, 25, ROSE)
	}
	for site, i in LANDMARKS {
		pt := dial_point(dial, landmark_icon(i + 1))
		found, lit := landmark_status(g, i)
		selected := i + 1 == g.selection
		r := max(6.5, scale * 12)
		edge := GOLD if lit || selected else MINT if found else SEAFOAM
		if selected {
			gpu.panel_rect(p, pt.x - r - 4, pt.y - r - 4, 2*r + 8, 2*r + 8, GOLD, r + 4)
		}
		gpu.panel_rect(p, pt.x - r, pt.y - r, 2*r, 2*r, INK, r)
		gpu.picture(p, site.icon, pt.x, pt.y, 1.75 * r)
		if lit || found && !selected {
			gpu.picture(p, .Star, pt.x + r * .8, pt.y - r * .85, r, edge)
		}
	}
	axis := [2]f32{math.cos(g.yaw), -math.sin(g.yaw)}
	gpu.picture(p, .Arrow, here.x, here.y, max(15, 25 * scale), ROSE, axis)
	gpu.picture(p, .Arrow, here.x, here.y, max(9, 15 * scale), PEARL, axis)
}

draw_gifts :: proc(s: ^Screen, g: ^Game, x, y, width: f32) {
	p := s.panel
	earned := [?]bool{g.manta_bond, g.crystal, tally(g.strings[:]) == STRINGS, g.whale_song, g.deep_song}
	names := [?]string{"Манта", "Кристалл", "Арфа", "Песнь кита", "Дар глубин"}
	step := width / f32(len(names))
	for name, i in names {
		cx := x + (f32(i) + .5) * step
		gpu.picture(p, .Star if earned[i] else .Glow, cx, y, 15, GOLD if earned[i] else EDGING)
		label(s, name, cx, y + 16, 12, PEARL if earned[i] else SEAFOAM, step - 3, true)
	}
}

atlas_row :: proc(s: ^Screen, g: ^Game, i: int, box: Box) {
	site := LANDMARKS[i]
	s.hits[UI_Action(int(UI_Action.Garden) + i)] = box
	p := s.panel
	y := box.y + box.h * .5
	found, lit := landmark_status(g, i)
	selected := g.selection == i + 1
	if selected {
		plate(s, box, 15, {25, 67, 99, 255}, GOLD)
	} else {
		gpu.panel_rect(p, box.x + 8, box.y + box.h + 1, box.w - 16, 1, {114, 175, 217, 51})
	}
	gpu.picture(p, site.icon, box.x + 31, y, 38)
	label(s, site.title, box.x + 61, y - 10, 18, GOLD if selected else PEARL, box.w - 110)
	hint := landmark_hint(g, i + 1, lit)
	label(s, hint, box.x + 61, y + 11, 14, MINT if lit else SEAFOAM, box.w - 110)
	symbol: gpu.Icon = .Star if lit else .Pin if g.pin == landmark_pin(i + 1) else .Next
	gpu.picture(p, symbol, box.x + box.w - 25, y, 22, GOLD if lit else MINT if found else SEAFOAM)
}

atlas_header :: proc(s: ^Screen, g: ^Game, box: Box, compact: bool) {
	p := s.panel
	buf: [32]u8
	y := box.y + 32
	close_x := box.x + box.w - 32
	pearl_x := close_x - (105 if g.pin == 0 else 151)
	space := pearl_x - box.x - 30
	button_w := min(156, space)
	if space >= 268 {
		label(s, "Атлас", box.x + 14, y, 22 if compact else 28)
	}
	animals := Box{pearl_x - 20 - button_w, y - 22, button_w, 44}
	s.hits[.Wildlife] = animals
	plate(s, animals, 21, {14, 54, 91, 254}, GOLD)
	if button_w < 88 {
		gpu.picture(p, .Lens, animals.x + button_w * .5, y, 30)
	} else {
		lead := f32(0)
		if button_w >= 125 {
			gpu.picture(p, .Lens, animals.x + 23, y, 27)
			lead = 27
		}
		title := fmt.bprintf(buf[:], "Животные %d/%d", tally(g.met[:]), len(Animal))
		label(s, title, animals.x + (button_w + lead) * .5, y, 16, PEARL, button_w - lead - 15, true)
	}
	round_button(s, .Dismiss, .Close, close_x, y, 44)
	if g.pin != 0 {
		round_button(s, .Clear, .Pin_Off, close_x - 51, y, 44)
	}
	gpu.picture(p, .Pearl, pearl_x, y, 28)
	count := fmt.bprintf(buf[:], "%d / 36", tally(g.pearls[:]))
	label(s, count, pearl_x + 19, y, 15, PEARL)
}

atlas_compact :: proc(s: ^Screen, g: ^Game, box: Box) {
	portrait := box.w < box.h
	column := box
	if portrait {
		r := min(box.w * .414, (box.h - 282) / 2.18)
		s.dial = {{box.x + box.w * .5, box.y + 66 + r * 1.08}, r}
		column.y = s.dial.center.y + r * 1.08 + 4
	} else {
		r := min(box.h * .415, box.w * .222, (box.w - 270) / 2.16)
		s.dial = {{box.x + r * 1.08 + 10, box.y + box.h * .5}, r}
		column.x = s.dial.center.x + r * 1.08 + 8
		column.w = box.x + box.w - column.x
		column.y += 65
	}
	if s.dial.radius < 35 || column.w < 230 {
		return
	}
	header := Box{column.x, box.y, column.w, 62}
	atlas_header(s, g, header, true)
	draw_dial(s, g)
	p := s.panel
	cx := column.x + column.w * .5
	available := box.y + box.h - column.y
	cy := column.y + available * .31
	site := LANDMARKS[g.selection-1]
	_, lit := landmark_status(g, g.selection-1)
	star_chain(s, cx - 44, column.y + 13, 17.6, lights(g))
	if available >= 312 {
		beacon := "Для маяка нужны три огня"
		if g.beacon_lit {
			beacon = "Маяк зажжён"
		} else if lights(g) >= LIGHTS_NEEDED {
			beacon = "Можно зажечь маяк"
		}
		label(s, beacon, cx, column.y + 40, 14, SEAFOAM, column.w - 40, true)
	}
	round_button(s, .Previous, .Back, column.x + 31, cy, 44)
	round_button(s, .Next, .Next, column.x + column.w - 31, cy, 44)
	label(s, site.title, cx, cy - 10, 18, PEARL, column.w - 120, true)
	status := landmark_hint(g, g.selection, lit)
	label(s, status, cx, cy + 10, 13, MINT if lit else SEAFOAM, column.w - 115, true)
	if available >= 282 {
		target := landmark_position(g.selection)
		buf: [96]u8
		distance := int(math.round(la.length(g.player - target)))
		depth := int(math.round(SURFACE_Y - target.y))
		depth_label := fmt.bprintf(buf[:], "До места %d м  ·  Глубина %d м", distance, depth)
		label(s, depth_label, cx, column.y + available * .43, 13, MINT, column.w - 28, true)
	}
	travel := Box{column.x + 16, column.y + available * .51, column.w - 32, 46}
	s.hits[.Travel] = travel
	plate(s, travel, 23, GOLD, PEARL)
	gpu.picture(p, site.icon, travel.x + 29, travel.y + 23, 34)
	label(s, "Вернуться" if lit else "Проложить путь", cx + 9, travel.y + 22, 16, INK, travel.w - 72, true)
	if available >= 320 {
		tip := "Коснитесь карты, чтобы поставить метку" if s.touch else "Щёлкните по карте, чтобы поставить метку"
		label(s, tip, cx, travel.y + 70, 13, SEAFOAM, column.w - 30, true)
	}
	draw_gifts(s, g, column.x + 10, box.y + box.h - 36, column.w - 20)
}

draw_atlas :: proc(s: ^Screen, g: ^Game) {
	p := s.panel
	gpu.panel_rect(p, 0, 0, s.width, s.height, {0, 8, 31, 134})
	if g.guide.open {
		draw_field_guide(s, g)
		return
	}
	width, height := s.right - s.left, s.bottom - s.top
	// A browser toolbar or a floating desktop window can leave less than
	// one complete column. Fit the dial and its controls together.
	fit := max(1, min(520 / height, 540 / width), 312 / width, 302 / height)
	if fit > 1 {
		s.width *= fit
		s.height *= fit
		s.left *= fit
		s.right *= fit
		s.top *= fit
		s.bottom *= fit
		width *= fit
		height *= fit
		p.scale /= fit
	}
	compact := width < 960 || height < 630 || s.touch && width < 1100
	w := min(1112, width - (12 if compact else 76))
	h := min(636, height - 58)
	if compact {
		h = min(830, height - 12)
		if w < h {
			w = min(w, 564)
		} else {
			w = min(w, 900)
			h = min(h, 500)
		}
	}
	x, y := s.left + (width - w) * .5, s.top + (height - h) * .5
	box := Box{x, y, w, h}
	plate(s, box, 32, {7, 23, 50, 252}, {245, 207, 142, 223})
	if compact {
		atlas_compact(s, g, box)
		return
	}
	col := x + w * .535
	rw := x + w - col - 30
	left_center := (x + col) * .5
	r := min(.40 * h, (col - x - 55) / 2.16)
	s.dial = {{left_center, y + h * .49}, r}
	draw_dial(s, g)
	label(s, "Круги  ·  Источники       Звёзды  ·  Жемчужины", left_center, y + h - 26, 15, SEAFOAM, 450, true)
	heading := Box{col - 10, y + 13, rw + 25, 0}
	atlas_header(s, g, heading, false)
	star_chain(s, col + 19, y + 87, 21, lights(g))
	label(s, "Для маяка нужны три огня", col + 153, y + 87, 15, SEAFOAM)
	row_height := (h - 214) / len(LANDMARKS)
	for i in 0 ..< len(LANDMARKS) {
		atlas_row(s, g, i, {col, y + 109 + f32(i)*row_height, rw, row_height - 3})
	}
	draw_gifts(s, g, col, y + h - 82, rw)
	hint := "Стрелки и Enter  ·  Выбрать     X  ·  Снять     Tab  ·  Назад"
	if s.touch {
		hint = "Коснитесь места на карте или в списке"
	}
	label(s, hint, col + rw * .5, y + h - 25, 14, SEAFOAM, rw - 12, true)
}
