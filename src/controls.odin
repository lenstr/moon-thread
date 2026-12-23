package main

// Desktop and browser send physical keys. The host owns the window and
// audio device. Changing the dive, route or atlas stays in the simulation.
Session :: struct {
	game, manual: Game,
	options: Options,
	input: Input,
	touch: Touch_Input,
	motion: Motion,
	lag_ticks: f64,
	restore_demo: bool,
}

Touch_Input :: struct {
	move: V3,
	fast: bool,
}

Host_Action :: enum {
	None, Pause, Exit, Fullscreen, Mute, Capture, Reset_Audio, Statistics,
}

keyboard_movement :: proc(keys: [^]bool) -> V3 {
	forward := keys[Key.W] || keys[Key.UP]
	back := keys[Key.S] || keys[Key.DOWN]
	left := keys[Key.A] || keys[Key.LEFT]
	right := keys[Key.D] || keys[Key.RIGHT]
	return {
		f32(int(right) - int(left)),
		f32(int(keys[Key.SPACE]) - int(keys[Key.C])),
		f32(int(back) - int(forward)),
	}
}

leave_demo :: proc(s: ^Session) {
	if s.options.replay && s.restore_demo {
		s.motion.valid = false
		s.game = s.manual
		s.options.replay = false
	}
}

toggle_lens :: proc(s: ^Session) {
	leave_demo(s)
	s.options.replay = false
	s.motion.valid = false
	s.lag_ticks = 0
	s.input = {}
	s.touch = {}
	if s.game.lens.phase == .Closed {
		s.game.story = {}
		open_lens(&s.game)
	} else {
		close_lens(&s.game)
	}
}

lens_key :: proc(s: ^Session, key: Key) {
	q := &s.game.lens
	#partial switch key {
	case .ESCAPE, .L:
		toggle_lens(s)
	case .LEFT, .UP, .A, .W:
		focus_answer(q, -1)
	case .RIGHT, .DOWN, .D, .S:
		focus_answer(q, 1)
	case ._1, ._2, ._3:
		guess_animal(&s.game, int(key) - int(Key._1))
	case .E, .RETURN, .SPACE:
		if q.focus < 0 || q.missed[q.focus] {
			focus_answer(q, 1)
		} else {
			guess_animal(&s.game, q.focus)
		}
	}
}

press_key :: proc(s: ^Session, key: Key, shift, alt: bool) -> Host_Action {
	g := &s.game
	if key == .F4 {
		s.options.stats = !s.options.stats
		return .Statistics
	}
	if key == .F2 {
		return .Capture
	}
	if g.map_open {
		atlas_key(g, key)
		return .None
	}
	if g.rest.active {
		#partial switch key {
		case .ESCAPE, .E, .RETURN, .M, .F, .R, .H, .TAB, .P, .F3:
		case:
			return .None
		}
	}
	if g.lens.phase != .Closed {
		#partial switch key {
		case .R, .TAB, .P, .F3:
			toggle_lens(s)
		case .F, .M:
		case:
			lens_key(s, key)
			return .None
		}
	}
	#partial switch key {
	case .B:
		if !s.options.replay {
			toggle_story(g)
		}
	case .L:
		toggle_lens(s)
	case .TAB:
		leave_demo(s)
		g.story = {}
		s.motion.valid = false
		g.map_open = true
		s.options.debug = 0
		s.input = {}
		s.touch = {}
	case .X:
		set_course(g, 0)
	case .ESCAPE:
		if g.story.actor != 0 {
			g.story = {}
			return .None
		}
		return .Pause
	case .E, .RETURN:
		s.input.action = true
	case .Q:
		s.input.dash = true
	case .T:
		if !s.options.replay {
			change_yarn(g)
		}
	case .V:
		s.input.ride = true
	case .N:
		switch_light(g)
	case .R:
		leave_demo(s)
		s.options.replay = false
		s.motion.valid = false
		reset_dive(g, g.book)
		notify(g, 46)
		s.input = {}
		s.touch = {}
		return .Reset_Audio
	case .F:
		return .Fullscreen
	case .H:
		s.options.hud = !s.options.hud
	case .M:
		return .Mute
	case .F1:
		s.options.debug = (s.options.debug + 1) % 5
	case .F3, .P:
		g.story = {}
		s.motion.valid = false
		s.options.replay = !s.options.replay
		if s.options.replay {
			s.manual = g^
			g^ = wakeup()
			g.demo.deep = shift
			g.demo.wander = alt
		} else {
			g^ = s.manual
		}
		s.input = {}
		s.touch = {}
		return .Reset_Audio
	}
	return .None
}

// Consume discrete actions exactly once, even when an animation frame
// advances several ticks or the display refreshes faster than the simulation.
advance_session :: proc(
	s: ^Session, keys: [^]bool, seconds: f64, smooth, was_on_map: bool,
	metrics: ^Performance = nil,
	width: u32 = 1280, height: u32 = 720,
) -> int {
	g := &s.game
	input := &s.input
	input.move = {}
	if g.lens.phase != .Closed {
		input^ = {}
	} else if !g.map_open {
		input.move = keyboard_movement(keys) + s.touch.move
		for &axis in input.move {
			axis = clamp(axis, -1, 1)
		}
	}
	input.fast = s.touch.fast || keys[Key.LSHIFT] || keys[Key.RSHIFT]
	if input.move != {} || input.action || input.dash || input.ride ||
	   input.look != {} || input.zoom != 0 {
		leave_demo(s)
		s.options.replay = false
	}
	s.lag_ticks += clamp(seconds, 0, .1) * TICK_HZ
	if g.map_open || was_on_map {
		s.lag_ticks = 0
	}
	if !smooth || g.map_open {
		s.motion.valid = false
	}
	ticks := 0
	for s.lag_ticks >= 1 {
		if smooth && s.lag_ticks < 2 {
			s.motion.previous = g^
			s.motion.valid = true
		}
		step(g, input^, s.options.replay, metrics)
		if !s.options.replay {
			notice_animal(g, width, height)
		}
		ticks += 1
		input.action = false
		input.dash = false
		input.ride = false
		input.look = {}
		input.zoom = 0
		s.lag_ticks -= 1
	}
	return ticks
}
