package main

import "core:math"
import "gpu"

Menu_Page :: enum {
	Dive, Title, Pause, Guide, Routes,
}

Menu :: struct {
	page: Menu_Page,
	focus: UI_Action,
	from_title, muted, fullscreen: bool,
}

// The title pose belongs to the renderer. The player's journal, audio events
// and current position stay with the live session while the menu is open.
title_pose :: proc() -> Game {
	g := wakeup()
	for _ in 0 ..< 117 {
		step(&g, {}, true)
	}
	g.events = {}
	return g
}

title_camera :: proc(opt: ^Options, width, height: u32) {
	aspect := min(2.4, f32(width) / f32(height))
	// Match the space occupied by the buttons in CSS pixels even when
	// adaptive resolution has changed the size of the drawing buffer.
	h := opt.viewport.height if opt.viewport.touch else f32(height)
	short := ease((520 - h) / 200)
	opt.inspect = true
	opt.hud = false
	opt.debug = 0
	opt.eye = {.65, 1.81, 2.38}
	opt.target = {-.42, 1.67, 0}
	if aspect < 1.12 {
		// Leave room for both flukes on the left and the logo below.
		compact := ease((aspect - .45) / .16)
		opt.eye.z = max(4.66 + .42 * compact + .35 * ease((665 - h) / 100), 1.97 / aspect)
		opt.target.x = -.52
		opt.target.y = 1.72 - opt.eye.z * (.177 + .024 * compact)
		return
	}
	// Keep Lumi to the right of the title across landscape aspect ratios.
	opt.eye.z += .45 * max(0, 2.12 - aspect) + .47 * short
	opt.target.y += .14 * short
	bearing := math.atan2(opt.eye.x - opt.target.x, opt.eye.z)
	offset := math.atan((.465 + .032 * short) * aspect * math.tan(f32(.45)))
	opt.target.x = opt.eye.x - opt.eye.z * math.tan(bearing + offset)
}

change_menu :: proc(m: ^Menu, page: Menu_Page) {
	m.page = page
	switch page {
	case .Dive:
		m.from_title = false
		m.focus = .None
	case .Title, .Pause:
		m.from_title = page == .Title
		m.focus = .Start
	case .Routes:
		m.focus = .Lagoon
	case .Guide:
		m.focus = .Dismiss
	}
}

menu_button :: proc(
	s: ^Screen, m: Menu, action: UI_Action, icon: gpu.Icon, title: string, box: Box,
	primary := false,
) {
	s.hits[action] = box
	p := s.panel
	active := action == m.focus
	x, y := box.x + box.w * .5, box.y + box.h * .5
	edge := PEARL if primary else GOLD if active else EDGING
	fill := gpu.Ink{33, 75, 110, 255} if active else INK
	ink := PEARL
	if primary {
		ink = INK
		fill = gpu.Ink{255, 222, 150, 255} if active else GOLD
		gpu.panel_rect(p, box.x, box.y + 4, box.w, box.h, {179, 104, 57, 255}, box.h * .5)
	}
	plate(s, box, box.h * .5, fill, edge)
	size := f32(24) if primary else 18
	w := min(box.w - 60, gpu.text_width(p, size, title))
	gpu.picture(p, icon, x - w * .5 - 7, y, 29 if primary else 22, ink)
	label(s, title, x + 17, y - 1, size, ink, box.w - 60, true)
	if active {
		gpu.picture(p, .Star, box.x - 12, y, 18, GOLD)
	}
}

menu_tools :: proc(s: ^Screen, m: Menu) {
	x := s.right - 49
	y := s.top + 49
	round_button(s, .Sound, .Muted if m.muted else .Volume, x - 65, y, 52, m.focus == .Sound)
	round_button(s, .Fullscreen, .Window if m.fullscreen else .Full, x, y, 52, m.focus == .Fullscreen)
}

draw_title :: proc(s: ^Screen, m: Menu) {
	p := s.panel
	w, h := s.width, s.height
	portrait := w < h * 1.12
	// Gradient in screen coordinates. The lit reef remains visible around Lumi.
	gpu.panel_quad(p, {}, {w, h}, {4, 17, 47, 211}, -4 if portrait else -3)
	cx := w * .267
	logo := min(w * .414, h * .79)
	controls := min(434, logo * .85)
	play_y := h * .633
	if portrait {
		cx = w * .5
		logo = min(w * .75, h * .374)
		controls = min(w - 76, 434)
		play_y = h - 188
	}
	gpu.picture(p, .Title, cx, play_y - logo * .295 - 27, logo)
	x := cx - controls * .5
	menu_button(s, m, .Start, .Play, "Начать погружение", {x, play_y, controls, 68}, true)
	button := (controls - 14) * .5
	menu_button(s, m, .Routes, .Routes, "Маршруты", {x, play_y + 88, button, 54})
	menu_button(s, m, .Guide, .Keys, "Управление", {cx + 7, play_y + 88, button, 54})
	menu_tools(s, m)
}

sheet :: proc(s: ^Screen, m: Menu, title: string, symbol: gpu.Icon, w, h: f32) -> Box {
	b := Box{(s.width - w) * .5, (s.height - h) * .5, w, h}
	p := s.panel
	gpu.panel_rect(p, 0, 0, s.width, s.height, {0, 9, 33, 145})
	plate(s, b, 36, {8, 24, 55, 247}, {231, 207, 151, 221})
	gpu.picture(p, symbol, b.x + 52, b.y + 51, 52)
	label(s, title, b.x + 91, b.y + 49, 30, PEARL, w - 188)
	round_button(s, .Dismiss, .Close, b.x + w - 43, b.y + 47, 46, m.focus == .Dismiss)
	return b
}

draw_pause :: proc(s: ^Screen, opt: Options) {
	m := opt.menu
	b := sheet(s, m, "Пауза", .Pearl, 516, 436)
	x, y := b.x + 38, b.y + 103
	menu_button(s, m, .Start, .Play, "Продолжить", {x, y, 440, 62}, true)
	menu_button(s, m, .Atlas, .Compass, "Атлас", {x, y + 84, 212, 54})
	menu_button(s, m, .Guide, .Keys, "Управление", {x + 228, y + 84, 212, 54})
	menu_button(s, m, .Routes, .Routes, "Маршруты", {x, y + 154, 212, 54})
	if opt.replay {
		menu_button(s, m, .Restore, .Back, "К своей игре", {x + 228, y + 154, 212, 54})
	} else {
		menu_button(s, m, .Home, .Home, "К раковине", {x + 228, y + 154, 212, 54})
	}
	tools := [?]struct {
		action: UI_Action,
		icon: gpu.Icon,
		title: string,
	}{
		{.Sound, .Muted if m.muted else .Volume, "Звук"},
		{.Fullscreen, .Window if m.fullscreen else .Full, "Экран"},
		{.Visibility, .Eye if opt.hud else .Eye_Off, "Подсказки"},
		{.Capture, .Camera, "Снимок"},
		{.Quit, .Quit, "Выйти"},
	}
	for item, i in tools {
		cx := x + 36 + f32(i) * 92
		round_button(s, item.action, item.icon, cx, y + 255, 48, m.focus == item.action)
		label(s, item.title, cx, y + 295, 15, SEAFOAM, 86, true)
	}
}

draw_routes :: proc(s: ^Screen, m: Menu) {
	b := sheet(s, m, "Маршруты", .Beacon, 584, 465)
	p := s.panel
	routes := [?]struct {
		action: UI_Action,
		icon: gpu.Icon,
		title, detail, key: string,
	}{
		{.Lagoon, .Garden, "Свет лагуны", "Русалки, медузы и маяк", "P"},
		{.Trench, .Wreck, "Тайна впадины", "Каравелла и поющие источники", "Shift + P"},
		{.Wander, .Spiral, "За краем рифа", "Прогулка с мантой к подводной арфе", "Opt + P"},
	}
	for item, i in routes {
		box := Box{b.x + 30, b.y + 101 + f32(i) * 96, b.w - 60, 84}
		s.hits[item.action] = box
		active := item.action == m.focus
		plate(s, box, 24, {26, 64, 97, 255} if active else DEEP, GOLD if active else EDGING)
		x, y := box.x + 83, box.y + 42
		gpu.picture(p, item.icon, box.x + 41, y, 61)
		label(s, item.title, x, y - 12, 21, GOLD if active else PEARL)
		label(s, item.detail, x, y + 13, 16, SEAFOAM, box.w - 194)
		label(s, item.key, box.x + box.w - 73, y, 14, SEAFOAM, 70, true)
		gpu.picture(p, .Play, box.x + box.w - 27, y, 19, GOLD)
	}
	label(s, "Плывите сами или нажмите P, чтобы вернуться к игре", s.width / 2, b.y + 417, 16, MINT, b.w - 60, true)
}

draw_guide :: proc(s: ^Screen, m: Menu) {
	b := sheet(s, m, "Управление", .Wand, 590, 626)
	guide := [?][2]string{
		{"WASD / Стрелки", "Плыть"},
		{"Пробел / C", "Всплыть / нырнуть"},
		{"Shift / Q", "Плыть быстрее / рывок"},
		{"Мышь / Колесо", "Осмотреться / приблизить"},
		{"E / Enter", "Магия и поисковый импульс"},
		{"B / Нажать на имя", "Послушать животное"},
		{"L · 1 2 3", "Взять лупу · выбрать ответ"},
		{"Tab / X", "Атлас / снять метку"},
		{"L в атласе", "Животные · стрелки и Enter"},
		{"V / T", "Позвать манту / сменить пряжу"},
		{"N", "Сменить день и ночь"},
		{"P / R", "Показ маршрута / к раковине"},
		{"H / M / F", "Подсказки / звук / весь экран"},
		{"F1 / F2 / F4", "Режимы света / снимок / замеры"},
		{"Esc", "Пауза или назад"},
	}
	for row, i in guide {
		y := b.y + 104 + f32(i) * 34
		gpu.panel_rect(s.panel, b.x + 31, y - 15, 173, 31, {22, 56, 90, 255}, 10)
		label(s, row[0], b.x + 117, y, 17, MINT, 153, true)
		label(s, row[1], b.x + 226, y, 18, PEARL, b.w - 247)
	}
}

draw_menu :: proc(s: ^Screen, r: ^gpu.Renderer, opt: Options) {
	// Native windows can be arbitrarily narrow or short. Keep the whole
	// keyboard UI and its hit regions in the same logical space.
	scale := min(s.panel.scale, f32(r.width) / 624, f32(r.height) / 666)
	s.width, s.height = f32(r.width) / scale, f32(r.height) / scale
	s.right, s.bottom = s.width, s.height
	gpu.begin_panel(s.panel, r.width, r.height, {}, scale)
	switch opt.menu.page {
	case .Title:
		draw_title(s, opt.menu)
	case .Pause:
		draw_pause(s, opt)
	case .Guide:
		draw_guide(s, opt.menu)
	case .Routes:
		draw_routes(s, opt.menu)
	case .Dive:
	}
}
