package main

import "core:math"
import "gpu"

Animal_Card :: struct {
	name, clue, reply: string,
}

ANIMALS := [Animal]Animal_Card{
	.Turtle    = {"Черепаха", "У меня есть панцирь", "Верно! Это черепаха"},
	.Ray       = {"Скат", "Мои плавники похожи на крылья", "Верно! Это скат"},
	.Whale     = {"Кит", "Я великан и дышу воздухом", "Верно! Это кит"},
	.Jellyfish = {"Медуза", "Я похожа на зонтик со щупальцами", "Верно! Это медуза"},
	.Fish      = {"Рыбка", "У меня полоски и золотой хвост", "Верно! Это рыбка"},
}

draw_lens_button :: proc(s: ^Screen, x, y, side: f32) {
	box := Box{x - side * .5, y - side * .5, side, side}
	s.hits[.Lens] = box
	plate(s, box, side * .5, {10, 55, 87, 243}, GOLD)
	gpu.picture(s.panel, .Lens, x, y, .70 * side)
	if side >= 54 {
		gpu.panel_rect(s.panel, x - 11, y - side * .5 - 17, 22, 21, INK, 7)
		label(s, "L", x, y - side * .5 - 7, 14, GOLD, 0, true)
	}
}

answer_card :: proc(s: ^Screen, q: ^Lens, box: Box, i: int) {
	item := ANIMALS[q.choices[i]]
	wrong := q.missed[i]
	solved := q.phase == .Leaving && q.animal == q.choices[i]
	active := q.focus == i && !wrong
	muted := wrong || q.phase == .Leaving && !solved
	if q.phase == .Asking && !wrong {
		s.hits[UI_Action(int(UI_Action.Answer_1) + i)] = box
	}
	card := box
	if wrong && q.focus == i && q.shake > 0 {
		card.x += 3 * math.sin(f32(q.shake) * .79) * f32(q.shake) / SHAKE_TICKS
	}
	fill := gpu.Ink{12, 39, 78, 239}
	edge, ink := EDGING, PEARL
	if solved {
		fill, edge, ink = {10, 87, 97, 251}, MINT, MINT
	} else if muted {
		fill, edge, ink = {7, 24, 53, 200}, {117, 153, 182, 101}, {155, 181, 209, 255}
	} else if active {
		fill, edge, ink = {29, 69, 107, 251}, GOLD, GOLD
	}
	radius := min(25, card.h * .36)
	plate(s, card, radius, fill, edge)
	// All answers have the same appearance until the player makes a choice.
	x, y := card.x + card.w * .5, card.y + card.h * .5
	available := card.w - 16
	if !s.touch && card.w >= 157 {
		keys := [CHOICES]string{"1", "2", "3"}
		gpu.panel_rect(s.panel, card.x + 14, y - 14, 28, 28, {1, 16, 43, 176}, 9)
		label(s, keys[i], card.x + 28, y, 16, ink, 0, true)
		x += 16
		available -= 48
	}
	size := min(24, card.h * .39, available * .21)
	label(s, item.name, x, y, size, ink, available, true)
	if wrong || solved {
		gpu.picture(s.panel, .Check if solved else .Close, card.x + card.w - 14, card.y + 13,
		            15, MINT if solved else ROSE)
	}
}

draw_question :: proc(s: ^Screen, q: ^Lens) {
	width, height := s.right - s.left, s.bottom - s.top
	small := height < 455
	phone := width < 610
	cx := (s.left + s.right) * .5
	margin := f32(10) if phone || small else f32(22)
	side := f32(44) if phone || small else f32(52)
	round_button(s, .Dismiss, .Close, s.right - margin - side * .5, s.top + margin + side * .5, side)
	message := "Кто под лупой?"
	accent := PEARL
	if q.phase == .Leaving {
		message, accent = ANIMALS[q.animal].reply, MINT
	} else if tally(q.missed[:]) > 0 {
		message, accent = ANIMALS[q.animal].clue, GOLD
	}
	em := f32(18) if small else (22 if phone else 27)
	limit := width - 2 * (margin + side + 6)
	y := s.top + margin + side * .5
	if height > width * 1.24 {
		y = s.top + height * .151
		limit = width - 2 * margin
	}
	w := min(limit, gpu.text_width(s.panel, em, message) + 52)
	h := f32(40) if small else side + 5
	plate(s, {cx - w * .5, y - h * .5, w, h}, h * .5, INK, {138, 225, 235, 182})
	label(s, message, cx, y, em, accent, w - 24, true)

	gap := f32(9) if phone else f32(16)
	card_w := min(220, (width - 2 * margin - 2 * gap) / CHOICES)
	card_h := clamp(.15 * height, 48, 74)
	bottom := s.bottom - max(margin, height * .066)
	if height > width * 1.24 {
		card_h = min(card_h, 64)
		bottom -= height * .048
	}
	if q.phase == .Arriving {
		// Slide the cards in while the animal settles over the last few ticks.
		slide := ease((f32(q.ticks) - (ARRIVAL_TICKS - 18)) / 18)
		bottom += (1 - slide) * (s.height - bottom + card_h)
	}
	for i in 0 ..< CHOICES {
		x := cx - card_w * .5 + f32(i - 1) * (card_w + gap)
		answer_card(s, q, {x, bottom - card_h, card_w, card_h}, i)
	}
}
