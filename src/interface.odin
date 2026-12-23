package main

import "core:fmt"
import "core:math"
import la "core:math/linalg"
import "gpu"

INK      :: gpu.Ink{11, 26, 57, 245}
DEEP     :: gpu.Ink{7, 18, 46, 222}
PEARL    :: gpu.Ink{255, 249, 235, 255}
GOLD     :: gpu.Ink{255, 218, 147, 255}
MINT     :: gpu.Ink{128, 242, 230, 255}
ROSE     :: gpu.Ink{255, 148, 193, 255}
SEAFOAM  :: gpu.Ink{188, 219, 242, 255}
EDGING   :: gpu.Ink{132, 213, 239, 124}
SHADOW   :: gpu.Ink{0, 11, 37, 102}

UI_Action :: enum {
	None, Atlas, Pause, Magic, Dash, Ride, Colour, Clear, Dismiss, Previous, Next, Travel,
	Garden, Rings, Turtles, Wreck, Chimes, Spiral, Beacon, Bedroom, City,
	Start, Guide, Routes, Lagoon, Trench, Wander, Restore, Home, Sound, Fullscreen, Visibility, Capture, Quit,
	Lens, Answer_1, Answer_2, Answer_3,
	Wildlife, Animal_1, Animal_2, Animal_3, Animal_4, Animal_5,
	Listen, Manta_Button, Switch_Light,
}

Viewport :: struct {
	touch: bool,
	// On touchscreens the browser supplies CSS dimensions and safe-area insets.
	width, height: f32,
	insets: [4]f32,
}

Box :: struct {
	x, y, w, h: f32,
}

Screen :: struct {
	panel: ^gpu.Overlay,
	width, height: f32,
	left, right, top, bottom: f32,
	touch: bool,
	hits: [UI_Action]Box,
	subject: Box,
	dial: Dial,
}

begin_screen :: proc(s: ^Screen, r: ^gpu.Renderer, view: Viewport) {
	w, h := f32(r.width), f32(r.height)
	scale := max(.78, min(w / 1280, h / 720))
	if w < h * 1.12 {
		scale = max(.78, min(w / 610, h / 820))
	}
	if view.touch && view.width > 0 && view.height > 0 {
		scale = min(w / view.width, h / view.height)
	}
	s^ = {
		panel = &r.overlay, width = w / scale, height = h / scale, touch = view.touch,
		left = view.insets[3], top = view.insets[0],
		right = w / scale - view.insets[1], bottom = h / scale - view.insets[2],
	}
	gpu.begin_panel(s.panel, r.width, r.height, {}, scale)
}

contains_point :: proc(rect: Box, p: [2]f32) -> bool {
	return rect.w > 0 && rect.h > 0 &&
	       p.x >= rect.x && p.x < rect.x + rect.w && p.y >= rect.y && p.y < rect.y + rect.h
}

screen_hit :: proc(s: ^Screen, point: [2]f32) -> UI_Action {
	for rect, action in s.hits {
		if contains_point(rect, point) {
			return action
		}
	}
	return .None
}

screen_point :: proc(s: ^Screen, point, size: [2]f32) -> [2]f32 {
	if size.x <= 0 || size.y <= 0 {
		return {-1, -1}
	}
	return point / size * [2]f32{s.width, s.height}
}

plate :: proc(s: ^Screen, box: Box, radius: f32, fill := DEEP, edge := EDGING) {
	p := s.panel
	gpu.panel_rect(p, box.x, box.y + 3, box.w, box.h, SHADOW, radius)
	gpu.panel_rect(p, box.x, box.y, box.w, box.h, edge, radius)
	gpu.panel_rect(p, box.x + 1.25, box.y + 1.25, box.w - 2.5, box.h - 2.5, fill, radius - 1.25)
}

round_button :: proc(
	s: ^Screen, action: UI_Action, icon: gpu.Icon, x, y, side: f32, accent := false,
) {
	box := Box{x - side * .5, y - side * .5, side, side}
	s.hits[action] = box
	plate(s, box, side * .5, INK, GOLD if accent else EDGING)
	gpu.picture(s.panel, icon, x, y, side * .5, GOLD if accent else PEARL)
}

label :: proc(
	s: ^Screen, text: string, x, y, size: f32, ink := PEARL, max_width: f32 = 0,
	center := false,
) {
	em := size
	if max_width > 0 {
		width := gpu.text_width(s.panel, size, text)
		if width > max_width {
			em *= max_width / width
		}
	}
	gpu.panel_text(s.panel, x, y + em * .34, em, ink, text, .Center if center else .Left)
}

star_chain :: proc(s: ^Screen, x, y, pitch: f32, count: int) {
	for i in 0 ..< SITES {
		px := x + f32(i) * pitch
		if i < count {
			gpu.picture(s.panel, .Star, px, y, pitch * 1.4, {255, 182, 59, 82})
			gpu.picture(s.panel, .Star, px, y, pitch * 1.03, GOLD)
		} else {
			gpu.picture(s.panel, .Glow, px, y, pitch * .86, {127, 170, 208, 222})
		}
	}
}

instruments :: proc(s: ^Screen, g: ^Game, frame: ^Frame) {
	width := s.right - s.left
	compact := width < 670 || s.bottom - s.top < 490
	margin := f32(10) if compact else 23
	side := f32(45) if compact else 58
	y := s.top + margin + side * .5
	left := s.left + margin + side * .5
	right := s.right - margin - side * .5
	p := s.panel
	buf: [32]u8
	slim := width < 368
	pearls_text := fmt.bprintf(buf[:], "%d / %d", int(frame.travel.x), PEARLS)
	if compact {
		plate(s, {left - 3, y - 21, 112 if slim else 129, 42}, 18)
		star_chain(s, left + 31, y - 8, 13 if slim else 15, lights(g))
		gpu.picture(p, .Pearl, left + 35, y + 9, 19)
		label(s, pearls_text, left + 49, y + 8, 13)
	} else {
		plate(s, {left - 2, y - 24, 268, 48}, 23)
		star_chain(s, left + 46, y, 22, lights(g))
		gpu.panel_rect(p, left + 174, y - 12, 1, 24, EDGING)
		gpu.picture(p, .Pearl, left + 196, y, 31)
		label(s, pearls_text, left + 215, y, 16, PEARL, 45)
	}
	s.hits[.Atlas] = {left - side * .5, y - side * .5, side, side}
	plate(s, s.hits[.Atlas], side * .5, INK, GOLD)
	gpu.picture(p, .Basin, left, y, side - 3)
	gpu.picture(p, .Compass, left, y, side * .56, PEARL)
	if !compact && !s.touch {
		legend := Box{left - 23, y + 36, 104, 24}
		gpu.panel_rect(p, legend.x, legend.y, legend.w, legend.h, DEEP, 12)
		label(s, "Tab  ·  Атлас", left + 29, y + 48, 14, PEARL, 94, true)
	}

	depth := int(max(0, math.round(SURFACE_Y - g.player.y)))
	depth_text := fmt.bprintf(buf[:], "%d м", depth)
	rw := f32(116) if compact else 172
	if slim {
		rw = 91
	}
	rh := f32(42) if compact else 48
	plate(s, {right - rw, y - rh * .5, rw + 3, rh}, rh * .5)
	if !slim {
		gpu.picture(p, .Wave, right - rw + 20, y, 19 if compact else 23, MINT)
	}
	depth_x := right - rw + (10 if slim else 34)
	label(s, depth_text, depth_x, y, 14 if compact else 18, PEARL, 39 if compact else 46)
	charges := 1 + int(frame.travel.x >= 3)
	for i in 0 ..< charges {
		x, py := right - 52 - f32(i) * 17, y
		if compact {
			x = right - 35
			if charges == 2 {
				py += -7.5 if i == 0 else 7.5
			}
		}
		ink := MINT if i < int(frame.travel.y) else gpu.Ink{99, 131, 171, 210}
		gpu.picture(p, .Bolt, x, py, 15 if compact else 21, ink)
	}
	round_button(s, .Pause, .Pause, right, y, side)
	light_x := right - rw - side * .5 - (5 if slim else 10)
	icon := gpu.Icon.Sun if is_night(g) else gpu.Icon.Moon
	if s.touch {
		round_button(s, .Switch_Light, icon, light_x, y, side, true)
	} else {
		draw_dive_button(s, light_x, y, side, .Switch_Light, icon, "N", GOLD)
	}
	if g.tick < g.sky.until {
		progress := 1 - f32(g.sky.until - g.tick) / SKIP_TICKS
		angle := 2 * math.PI * progress
		radius := side * .47
		gpu.picture(p, .Star, light_x + radius * math.sin(angle), y - radius * math.cos(angle), 14, GOLD)
	}
	if !s.touch {
		bottom := s.bottom - margin - side * .5
		draw_dive_button(s, right, bottom, side, .Lens, .Lens, "L", GOLD)
		draw_dive_button(s, right, bottom - side - 24, side, .Manta_Button, .Manta, "V", MINT, g.riding)
	}
}

caption_action :: proc(key: string) -> (UI_Action, gpu.Icon) {
	switch key {
	case "E":
		return .Magic, .Wand
	case "Q":
		return .Dash, .Bolt
	case "V":
		return .Ride, .Manta
	case "T":
		return .Colour, .Yarn
	case "C":
		return .None, .Dive
	case "Tab":
		return .Atlas, .Compass
	}
	return .None, .Star
}

// Break at an actual word boundary, including in the longest discovery
// messages. Slices point into static strings and never allocate in a frame.
caption_lines :: proc(
	p: ^gpu.Overlay, text: string, em, limit: f32,
) -> (lines: [6]string, n: int, longest: f32) {
	start, space := 0, 0
	width, at_space: f32
	space_width := gpu.lookup_glyph(p, ' ').advance * em / p.em
	for code, i in text {
		if code == ' ' {
			space, at_space = i, width
		}
		width += gpu.lookup_glyph(p, code).advance * em / p.em
		if width > limit && space > start && n < len(lines) - 1 {
			lines[n] = text[start:space]
			longest = max(longest, at_space)
			n += 1
			start = space + 1
			// The space itself can be the first glyph over budget. In that
			// case the new line is empty and starts after the current byte.
			width = max(0, width - at_space - space_width)
		}
	}
	lines[n] = text[start:]
	return lines, n + 1, max(longest, width)
}

draw_prompt :: proc(s: ^Screen, id: int) {
	if id <= 0 || id >= len(CAPTIONS) {
		return
	}
	msg := CAPTIONS[id]
	if msg.text == "" {
		return
	}
	p := s.panel
	compact := s.touch || s.right - s.left < 720
	em := f32(14) if compact else 19
	action, symbol := caption_action(msg.key)
	keycap := msg.key != "" && !s.touch
	leading := f32(44) if !compact else 35
	if keycap {
		leading += 24
	}
	maximum := min(790, s.right - s.left - 28)
	if !s.touch {
		maximum = min(maximum, s.right - s.left - (124 if compact else 184))
	}
	if s.touch && s.bottom - s.top < 470 {
		maximum = min(maximum, max(250, s.right - s.left - 284))
	}
	lines, n, longest := caption_lines(p, msg.text, em, maximum - leading - 34)
	w := min(maximum, longest + leading + 32)
	h := max(44, (em + 3) * f32(n) + (18 if compact else 28))
	cx := (s.left + s.right) * .5
	y := s.bottom - h - 26
	if s.touch {
		y = s.top + (65 if s.right - s.left < 670 || s.bottom - s.top < 490 else 91)
	}
	box := Box{cx - w * .5, y, w, h}
	plate(s, box, min(25, h * .5), {11, 26, 61, 249}, {255, 213, 135, 195})
	if action != .None && action != .Atlas {
		s.hits[action] = box
	}
	cy := y + h * .5
	if keycap {
		key := Box{box.x + 10, cy - 15, leading - 16, 30}
		gpu.panel_rect(p, key.x, key.y + 2, key.w, key.h, {165, 104, 57, 255}, 10)
		gpu.panel_rect(p, key.x, key.y, key.w, key.h, GOLD, 10)
		label(s, msg.key, key.x + key.w * .5, cy, 16, INK, key.w - 3, true)
	} else {
		ink := PEARL if symbol == .Wand else GOLD
		gpu.picture(p, symbol, box.x + leading * .5 + 6, cy, leading * .78, ink)
	}
	for line, i in lines[:n] {
		ty := cy + (f32(i) - f32(n - 1) * .5) * (em + 3)
		label(s, line, box.x + leading + 9, ty, em, PEARL, w - leading - 21)
	}
}

direction_marker :: proc(s: ^Screen, f: ^Frame) {
	if f.travel.w <= .05 {
		return
	}
	delta := f.goal.xyz - f.hero.xyz
	view := [2]f32{la.dot(f.right.xyz, delta), -la.dot(f.up.xyz, delta)}
	z := la.dot(f.forward.xyz, delta)
	if la.length(delta) <= 5 || z >= 0 && la.length(view) <= .27 * z {
		return
	}
	arrow := la.normalize(view + [2]f32{.001, 0})
	offset := arrow * min(1, la.length(view) / max(.1, z))
	pos := [2]f32{s.left + s.right, s.top + s.bottom} * .5
	pos += offset * [2]f32{(s.right - s.left) * .38, (s.bottom - s.top) * (.22 if s.touch else .32)}
	axis := [2]f32{-arrow.y, arrow.x}
	gpu.picture(s.panel, .Arrow, pos.x, pos.y, 30, INK, axis)
	gpu.picture(s.panel, .Arrow, pos.x, pos.y, 23, GOLD, axis)
}

draw_interface :: proc(s: ^Screen, r: ^gpu.Renderer, g: ^Game, f: ^Frame, opt: Options) {
	r.overlay.count = 0
	begin_screen(s, r, opt.viewport)
	if opt.menu.page != .Dive {
		draw_menu(s, r, opt)
	} else if g.lens.phase != .Closed {
		draw_question(s, &g.lens)
	} else if g.map_open {
		draw_atlas(s, g)
	} else if g.rest.active {
		round_button(s, .Pause, .Pause, s.right - 34, s.top + 34, 46)
		if opt.hud {
			draw_prompt(s, int(f.state.z))
		}
	} else if g.story.actor != 0 && opt.debug == 0 {
		if opt.hud {
			instruments(s, g, f)
		}
		draw_story(s, g, f, &r.wild)
	} else if opt.hud && opt.debug == 0 {
		instruments(s, g, f)
		draw_encounter(s, g, f, &r.wild)
		direction_marker(s, f)
		if !draw_animal_course(s, g) {
			draw_prompt(s, int(f.state.z))
		}
	}
}

// A click uses the rectangles from the last presented frame. This keeps
// letterboxing, Retina scaling and dynamic button widths out of the hosts.
interface_click :: proc(
	s: ^Screen, session: ^Session, point, size: [2]f32,
) -> (handled: bool, action: Host_Action) {
	return interface_at(s, session, screen_point(s, point, size))
}

interface_at :: proc(s: ^Screen, session: ^Session, at: [2]f32) -> (handled: bool, action: Host_Action) {
	g := &session.game
	target := screen_hit(s, at)
	if g.lens.phase != .Closed {
		#partial switch target {
		case .Dismiss:
			toggle_lens(session)
		case .Answer_1, .Answer_2, .Answer_3:
			guess_animal(g, int(target) - int(UI_Action.Answer_1))
		}
		return true, .None
	}
	if g.map_open {
		if g.guide.open {
			guide_click(g, target)
			return true, .None
		}
		#partial switch target {
		case .Wildlife:
			atlas_key(g, .L)
		case .Previous:
			atlas_key(g, .LEFT)
		case .Next:
			atlas_key(g, .RIGHT)
		case .Travel:
			atlas_key(g, .RETURN)
		case .Dismiss:
			atlas_key(g, .ESCAPE)
		case .Clear:
			atlas_key(g, .X)
		case .Garden, .Rings, .Turtles, .Wreck, .Chimes, .Spiral, .Beacon, .Bedroom, .City:
			g.selection = int(target) - int(UI_Action.Garden) + 1
			set_course(g, landmark_pin(g.selection))
		case .None:
			if s.dial.radius > 0 {
				select_chart_point(g, dial_pick(s.dial, at))
			}
		}
		return true, .None
	}
	#partial switch target {
	case .Listen:
		return true, press_key(session, .B, false, false)
	case .Lens:
		return true, press_key(session, .L, false, false)
	case .Atlas:
		return true, press_key(session, .TAB, false, false)
	case .Pause:
		return true, .Pause
	case .Switch_Light:
		return true, press_key(session, .N, false, false)
	case .Magic:
		return true, press_key(session, .E, false, false)
	case .Dash:
		return true, press_key(session, .Q, false, false)
	case .Ride, .Manta_Button:
		return true, press_key(session, .V, false, false)
	case .Colour:
		return true, press_key(session, .T, false, false)
	}
	if contains_point(s.subject, at) {
		return true, press_key(session, .B, false, false)
	}
	return false, .None
}
