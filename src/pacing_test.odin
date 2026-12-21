#+build !js

package main

import "core:testing"
import sdl "deps:sdl3"

@(test)
frame_timer_waits_only_for_the_remaining_interval :: proc(t: ^testing.T) {
	timer := open_frame_timer()
	defer close_frame_timer(timer)
	when ODIN_OS == .Darwin {
		testing.expect(t, timer >= 0)
	}
	wait_for_frame(timer, 0)
	for _ in 0 ..< 3 {
		deadline := sdl.GetTicksNS() + sdl.NS_PER_MS
		wait_for_frame(timer, deadline)
		testing.expect(t, sdl.GetTicksNS() >= deadline)
	}
	when ODIN_OS == .Darwin {
		// Exhaustion of file descriptors must not disable the rate limit.
		deadline := sdl.GetTicksNS() + sdl.NS_PER_MS
		wait_for_frame(-1, deadline)
		testing.expect(t, sdl.GetTicksNS() >= deadline)
	}
}

@(test)
display_modes_preserve_fractional_rates :: proc(t: ^testing.T) {
	mode := sdl.DisplayMode{
		refresh_rate = 60,
		refresh_rate_numerator = 60000,
		refresh_rate_denominator = 1001,
	}
	testing.expect(t, mode_interval(&mode) == 1001.0 / 60000)
	mode.refresh_rate_denominator = 0
	testing.expect(t, mode_interval(&mode) == 1.0 / 60)
	testing.expect(t, mode_interval(&sdl.DisplayMode{}) == 0)
	testing.expect(t, mode_interval(nil) == 0)
}

@(test)
frame_deadlines_track_screen_changes_without_drift :: proc(t: ^testing.T) {
	clock: Frame_Clock
	now := u64(sdl.NS_PER_SECOND)
	rates := [?]u64{120, 60, 120, 75, 144}
	for hz, i in rates {
		display := sdl.DisplayID(1 + i % 2)
		period := (sdl.NS_PER_SECOND + hz / 2) / hz
		testing.expect(t, set_display(&clock, display, period))
		testing.expect(t, clock.next_frame == 0)
		start := now
		for frame in 0 ..< hz {
			// A repeated mode event and a late wakeup must not add another wait.
			testing.expect(t, !set_display(&clock, display, period))
			schedule_frame(&clock, now)
			testing.expect(t, clock.next_frame == start + (frame + 1) * period)
			now = clock.next_frame + (frame % 3) * 100_000
		}
		now = clock.next_frame
		testing.expect(t, abs(i64(now - start) - sdl.NS_PER_SECOND) <= i64(hz / 2))
	}
	now += 3 * sdl.NS_PER_SECOND
	schedule_frame(&clock, now)
	testing.expect(t, clock.next_frame == now + clock.period)
	testing.expect(t, set_display(&clock, 0, 0))
	schedule_frame(&clock, now)
	testing.expect(t, clock.next_frame == 0)
}

@(test)
map_redraws_only_after_changes_or_for_capture :: proc(t: ^testing.T) {
	g := wakeup()
	g.map_open = true
	state: Window_Redraw
	testing.expect(t, needs_redraw(&state, &g, 0, {}, false))
	remember_frame(&state, &g, 0, true, false)
	for i in 1 ..= 120 {
		testing.expect(t, !needs_redraw(&state, &g, u64(i) * sdl.NS_PER_MS, {}, false))
	}
	testing.expect(t, needs_redraw(&state, &g, 0, {}, true))
	atlas_key(&g, .DOWN)
	testing.expect(t, needs_redraw(&state, &g, 0, {}, false))
	remember_frame(&state, &g, 0, true, false)
	testing.expect(t, !needs_redraw(&state, &g, 0, {}, false))
	// Resize and expose invalidate the retained map.
	state = {}
	testing.expect(t, needs_redraw(&state, &g, 0, {}, false))
	remember_frame(&state, &g, 0, true, false)
	atlas_key(&g, .TAB)
	testing.expect(t, needs_redraw(&state, &g, 0, {}, false))
}

@(test)
missed_present_retries_and_never_caches_a_blank_map :: proc(t: ^testing.T) {
	g := wakeup()
	state: Window_Redraw
	testing.expect(t, !needs_redraw(&state, &g, 0, {.HIDDEN}, false))
	testing.expect(t, !needs_redraw(&state, &g, 0, {.MINIMIZED}, false))
	testing.expect(t, !needs_redraw(&state, &g, 0, {.OCCLUDED}, false))
	testing.expect(t, needs_redraw(&state, &g, 0, {.OCCLUDED}, true))
	g.map_open = true
	remember_frame(&state, &g, 0, false, false)
	testing.expect(t, state.idle && !needs_redraw(&state, &g, 1, {}, false))
	testing.expect(t, needs_redraw(&state, &g, state.retry_at, {}, false))
	remember_frame(&state, &g, 0, true, true)
	testing.expect(t, needs_redraw(&state, &g, 1, {}, false))
}
