package main

import "core:testing"
import sdl "deps:sdl3"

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
