#+build !js

package main

import "core:testing"

@(test)
host_controls_share_the_same_dive :: proc(t: ^testing.T) {
	s := Session{game = wakeup(), restore_demo = true}
	keys: [512]bool
	s.game.pearls[0] = true
	s.game.player.z = -4
	manual := s.game
	for route in 0 ..< 3 {
		testing.expect(t, press_key(&s, .P, route == 1, route == 2) == .Reset_Audio)
		testing.expect(t, s.options.replay && s.game.book == {})
		testing.expect(t, s.game.demo.deep == (route == 1) && s.game.demo.wander == (route == 2))
		testing.expect(t, advance_session(&s, &keys[0], 1, true, false) == 6)
		testing.expect(t, s.motion.valid && s.game.tick == 6)
		testing.expect(t, press_key(&s, .P, false, false) == .Reset_Audio)
		testing.expect(t, !s.options.replay && !s.motion.valid)
		testing.expect(t, s.game == manual)
	}
	_ = press_key(&s, .P, false, false)
	keys[Key.UP] = true
	_ = advance_session(&s, &keys[0], 0, true, false)
	testing.expect(t, s.game == manual && !s.options.replay)
	_ = press_key(&s, .P, false, true)
	_ = press_key(&s, .TAB, false, false)
	testing.expect(t, s.game.map_open && s.game.book == manual.book && !s.options.replay)
	testing.expect(t, advance_session(&s, &keys[0], 1, true, true) == 0)
	_ = press_key(&s, .DOWN, false, false)
	_ = press_key(&s, .RETURN, false, false)
	testing.expect(t, !s.game.map_open && s.game.pin == 1)
	testing.expect(t, advance_session(&s, &keys[0], 1, true, true) == 0)
}

@(test)
discrete_commands_survive_a_short_frame :: proc(t: ^testing.T) {
	s := Session{game = wakeup(), restore_demo = true}
	keys: [512]bool
	_ = press_key(&s, .Q, false, false)
	_ = press_key(&s, .E, false, false)
	s.input.look = {.5, -.2}
	s.input.zoom = -.5
	testing.expect(t, advance_session(&s, &keys[0], 1.0 / 120, true, false) == 0)
	testing.expect(t, s.input.dash && s.input.action)
	testing.expect(t, advance_session(&s, &keys[0], 1.0 / 30, true, false) == 2)
	testing.expect(t, !s.input.dash && !s.input.action && s.input.look == {} && s.input.zoom == 0)
	testing.expect(t, s.game.yaw == .5 && s.game.radius == 4.3)
	testing.expect(t, s.game.phase == .Answer)
	testing.expect(t, s.game.dash == DASH_TICKS - 1)
}
