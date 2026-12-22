#+build !js

package main

import sdl "deps:sdl3"

// Only explicit menu transitions change the paused state. The first
// frame after a transition neither advances time nor replays a held action.
open_menu :: proc(s: ^Session, page: Menu_Page) {
	change_menu(&s.options.menu, page)
	s.input = {}
	s.lag_ticks = 0
	s.motion.valid = false
}

cycle_menu :: proc(opt: ^Options, backwards: bool) {
	m := &opt.menu
	order := [?]UI_Action{
		.Start, .Atlas, .Guide, .Routes, .Restore if opt.replay else .Home,
		.Sound, .Fullscreen, .Visibility, .Capture, .Quit, .Dismiss,
	}
	n := len(order)
	switch m.page {
	case .Dive, .Guide:
		return
	case .Title:
		order[1], order[2], order[3], order[4] = .Routes, .Guide, .Sound, .Fullscreen
		n = 5
	case .Routes:
		order[0], order[1], order[2], order[3] = .Lagoon, .Trench, .Wander, .Dismiss
		n = 4
	case .Pause:
	}
	direction := -1 if backwards else 1
	for action, i in order[:n] {
		if action == m.focus {
			m.focus = order[(i + n + direction) % n]
			return
		}
	}
	m.focus = order[0]
}

activate_menu :: proc(s: ^Session, action: UI_Action) -> Host_Action {
	m := &s.options.menu
	#partial switch action {
	case .Start:
		open_menu(s, .Dive)
	case .Dismiss:
		switch m.page {
		case .Guide, .Routes:
			previous := m.page
			open_menu(s, .Title if m.from_title else .Pause)
			m.focus = .Guide if previous == .Guide else .Routes
		case .Pause:
			open_menu(s, .Dive)
		case .Title:
			return .Exit
		case .Dive:
		}
	case .Sound:
		return .Mute
	case .Fullscreen:
		return .Fullscreen
	case .Capture:
		open_menu(s, .Dive)
		return .Capture
	case .Visibility:
		s.options.hud = !s.options.hud
	case .Guide:
		open_menu(s, .Guide)
	case .Routes:
		open_menu(s, .Routes)
	case .Lagoon, .Trench, .Wander:
		open_menu(s, .Dive)
		if s.options.replay {
			_ = press_key(s, .P, false, false)
		}
		return press_key(s, .P, action == .Trench, action == .Wander)
	case .Atlas:
		open_menu(s, .Dive)
		return press_key(s, .TAB, false, false)
	case .Restore:
		open_menu(s, .Dive)
		return press_key(s, .P, false, false)
	case .Home:
		open_menu(s, .Dive)
		return press_key(s, .R, false, false)
	case .Quit:
		return .Exit
	}
	return .None
}

menu_key :: proc(s: ^Session, key: Key, shift, alt: bool) -> Host_Action {
	m := &s.options.menu
	#partial switch key {
	case .ESCAPE:
		return activate_menu(s, .Dismiss)
	case .RETURN, .SPACE, .E:
		return activate_menu(s, m.focus)
	case .UP, .LEFT, .W, .A:
		cycle_menu(&s.options, true)
	case .DOWN, .RIGHT, .S, .D, .TAB:
		cycle_menu(&s.options, key == .TAB && shift)
	case .P, .F3:
		if m.page == .Routes || m.page == .Title {
			return activate_menu(s, .Trench if shift else .Wander if alt else .Lagoon)
		}
		if m.page == .Pause && s.options.replay {
			return activate_menu(s, .Restore)
		}
	case .F, .M, .F2:
		return press_key(s, key, shift, alt)
	case .H:
		if m.page == .Pause {
			return activate_menu(s, .Visibility)
		}
	}
	return .None
}

window_point :: proc(window: ^sdl.Window, screen: ^Screen, x, y: f32) -> [2]f32 {
	w, h: i32
	if !sdl.GetWindowSize(window, &w, &h) {
		return {-1, -1}
	}
	return screen_point(screen, {x, y}, {f32(w), f32(h)})
}

window_input :: proc(
	s: ^Session, window: ^sdl.Window, screen: ^Screen, event: ^sdl.Event, grab: ^bool,
) -> Host_Action {
	m := &s.options.menu
	#partial switch event.type {
	case .WINDOW_FOCUS_LOST:
		grab^ = false
	case .MOUSE_MOTION:
		if m.page != .Dive {
			point := window_point(window, screen, event.motion.x, event.motion.y)
			if action := screen_hit(screen, point); action != .None {
				m.focus = action
			}
		} else if grab^ && !s.game.map_open && s.game.lens.phase == .Closed {
			s.input.look += [2]f32{-event.motion.xrel, event.motion.yrel} * .004
		}
	case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
		grab^ = false
		if event.button.down {
			point := window_point(window, screen, event.button.x, event.button.y)
			if m.page != .Dive {
				return activate_menu(s, screen_hit(screen, point))
			}
			handled, action := interface_at(screen, s, point)
			grab^ = !handled
			return action
		}
	case .MOUSE_WHEEL:
		if m.page == .Dive && !s.game.map_open && s.game.lens.phase == .Closed {
			s.input.zoom += event.wheel.y * .28
		}
	case .KEY_DOWN:
		if !event.key.repeat {
			keys := sdl.GetKeyboardState(nil)
			shift := keys[Key.LSHIFT] || keys[Key.RSHIFT]
			alt := keys[Key.LALT] || keys[Key.RALT]
			if m.page != .Dive {
				return menu_key(s, event.key.scancode, shift, alt)
			}
			if event.key.scancode == .L {
				grab^ = false
			}
			return press_key(s, event.key.scancode, shift, alt)
		}
	}
	return .None
}
