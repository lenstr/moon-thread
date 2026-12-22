#+build !js

package main

import "core:testing"
import "gpu"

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

@(test)
title_and_pause_keep_the_player_dive :: proc(t: ^testing.T) {
	s := Session{game = wakeup(), restore_demo = true}
	s.game.pearls[4] = true
	s.game.player.z = -18
	s.options.hud = true
	original := s.game
	key :: proc(s: ^Session, code: Key) -> Host_Action {
		return menu_key(s, code, false, false)
	}

	open_menu(&s, .Title)
	testing.expect(t, title_pose().tick == 117 && title_pose().events == {})
	testing.expect(t, key(&s, .M) == .Mute && key(&s, .F) == .Fullscreen)
	_ = key(&s, .DOWN)
	_ = key(&s, .RETURN)
	testing.expect(t, s.options.menu.page == .Routes && s.options.menu.from_title)
	_ = key(&s, .ESCAPE)
	_ = key(&s, .RIGHT)
	_ = key(&s, .RETURN)
	testing.expect(t, s.options.menu.page == .Guide)
	_ = key(&s, .SPACE)
	_ = key(&s, .UP)
	_ = key(&s, .W)
	_ = key(&s, .RETURN)
	testing.expect(t, s.options.menu.page == .Dive && !s.options.menu.from_title)
	testing.expect(t, s.game == original && s.input == {})
	testing.expect(t, press_key(&s, .ESCAPE, false, false) == .Pause)
	s.input = {action = true, dash = true, look = {25, 115}}
	s.lag_ticks = .75
	open_menu(&s, .Pause)
	testing.expect(t, s.lag_ticks == 0 && s.input == {})
	_ = key(&s, .H)
	testing.expect(t, !s.options.hud)
	_ = key(&s, .DOWN)
	_ = key(&s, .RETURN)
	testing.expect(t, s.game.map_open && s.options.menu.page == .Dive)
	_ = press_key(&s, .ESCAPE, false, false)
	testing.expect(t, s.game == original)

	for route in ([?]UI_Action{.Lagoon, .Trench, .Wander}) {
		open_menu(&s, .Pause)
		_ = activate_menu(&s, .Routes)
		testing.expect(t, activate_menu(&s, route) == .Reset_Audio)
		testing.expect(t, s.options.menu.page == .Dive && s.options.replay)
		testing.expect(t, s.game.demo.deep == (route == .Trench))
		testing.expect(t, s.game.demo.wander == (route == .Wander))
		testing.expect(t, s.manual == original)
	}
	open_menu(&s, .Pause)
	_ = activate_menu(&s, .Restore)
	testing.expect(t, !s.options.replay && s.options.menu.page == .Dive && s.game == original)
}

@(test)
menu_hits_and_keyboard_actions_correspond :: proc(t: ^testing.T) {
	r: gpu.Renderer
	r.overlay.em = 48
	for icon in gpu.Icon {
		r.overlay.glyphs[gpu.ICON_BASE + int(icon)] = {width = 64, height = 64}
	}
	s: Screen
	for size in ([?][2]u32{{512, 820}, {768, 434}, {1360, 820}, {2560, 1440}}) {
		r.width, r.height = size.x, size.y
		opt: Options
		for page in ([?]Menu_Page{.Title, .Pause, .Routes, .Guide}) {
			change_menu(&opt.menu, page)
			begin_screen(&s, &r, {})
			r.overlay.count = 0
			draw_menu(&s, &r, opt)
			seen: [UI_Action]bool
			for _ in 0 ..< len(UI_Action) {
				item := opt.menu.focus
				if seen[item] {
					break
				}
				seen[item] = true
				hit := s.hits[item]
				testing.expect(t, hit.w >= 44 && hit.h >= 44)
				testing.expect(t, hit.x >= 0 && hit.y >= 0 && hit.x + hit.w <= s.width && hit.y + hit.h <= s.height)
				center := [2]f32{hit.x + hit.w * .5, hit.y + hit.h * .5}
				testing.expect(t, screen_hit(&s, center) == item)
				cycle_menu(&opt, false)
			}
			for hit, item in s.hits {
				testing.expectf(t, seen[item] == (hit.w > 0), "%v on %v", item, page)
			}
		}
	}
}

@(test)
idle_menu_only_repaints_on_demand :: proc(t: ^testing.T) {
	g := wakeup()
	state: Window_Redraw
	testing.expect(t, needs_redraw(&state, &g, 0, {}, false, true))
	remember_frame(&state, &g, 0, true, false, true)
	testing.expect(t, state.idle && !needs_redraw(&state, &g, 1, {}, false, true))
	testing.expect(t, needs_redraw(&state, &g, 2, {}, true, true))
	testing.expect(t, needs_redraw(&state, &g, 3, {}, false, false))
}

@(test)
touch_stick_and_keys_share_axes_and_clear_on_map :: proc(t: ^testing.T) {
	s := Session{game = wakeup(), restore_demo = true}
	keys: [512]bool
	s.touch = {move = {.45, 1, -.62}, fast = true}
	keys[Key.RIGHT] = true
	keys[Key.C] = true
	_ = advance_session(&s, &keys[0], 0, true, false)
	testing.expect(t, s.input.move == {1, 0, -.62} && s.input.fast)
	keys = {}
	_ = advance_session(&s, &keys[0], 1.0 / 60, true, false)
	testing.expect(t, s.input.move == s.touch.move && s.input.fast)
	_ = press_key(&s, .TAB, false, false)
	testing.expect(t, s.touch == {} && s.input == {})
	_ = press_key(&s, .ESCAPE, false, false)
	_ = press_key(&s, .P, true, false)
	s.touch = {move = {0, -.21, 0}}
	_ = advance_session(&s, &keys[0], 0, false, false)
	testing.expect(t, !s.options.replay && s.game == s.manual)
}

@(test)
portrait_camera_keeps_lumi_near_the_center :: proc(t: ^testing.T) {
	g := wakeup()
	f: Frame
	for size in ([?][2]u32{{360, 800}, {390, 844}, {768, 1024}}) {
		for swimming in ([?]bool{false, true}) {
			g.phase = .Swim if swimming else .Answer
			g.tick = 117
			populate_frame(&f, &g, size.x, size.y, 0, true)
			at := f.world_clip * V4{g.player.x, g.player.y, g.player.z, 1}
			testing.expect(t, at.w > 0 && abs(at.x / at.w) < .24)
			testing.expect(t, abs(at.y / at.w) < .35)
		}
	}
}
