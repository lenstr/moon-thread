#+build !js

package main

import "core:fmt"
import sdl "deps:sdl3"

when ODIN_OS != .Darwin {
	Frame_Timer :: struct {}

	open_frame_timer :: proc() -> Frame_Timer {
		return {}
	}

	close_frame_timer :: proc(timer: Frame_Timer) {}

	wait_for_frame :: proc(timer: Frame_Timer, deadline: u64) {
		if now := sdl.GetTicksNS(); now < deadline {
			sdl.DelayNS(deadline - now)
		}
	}
}

Frame_Clock :: struct {
	display:    sdl.DisplayID,
	period:     u64,
	next_frame: u64,
	next_query: u64,
}

mode_interval :: proc(mode: ^sdl.DisplayMode) -> f64 {
	if mode == nil {
		return 0
	}
	if mode.refresh_rate_numerator > 0 && mode.refresh_rate_denominator > 0 {
		return f64(mode.refresh_rate_denominator) / f64(mode.refresh_rate_numerator)
	}
	if mode.refresh_rate > 0 {
		return 1 / f64(mode.refresh_rate)
	}
	return 0
}

display_period :: proc(window: ^sdl.Window, display: sdl.DisplayID) -> u64 {
	seconds: f64
	when ODIN_OS == .Darwin {
		seconds = screen_interval(window)
	}
	if seconds <= 0 && display != 0 {
		seconds = mode_interval(sdl.GetCurrentDisplayMode(display))
		if seconds <= 0 {
			seconds = mode_interval(sdl.GetDesktopDisplayMode(display))
		}
	}
	if seconds > 0 && seconds <= 1 {
		return u64(seconds * sdl.NS_PER_SECOND + .5)
	}
	// No known rate, e.g. while disconnecting a screen. FIFO is still enabled.
	return 0
}

set_display :: proc(clock: ^Frame_Clock, display: sdl.DisplayID, period: u64) -> bool {
	if clock.display == display && clock.period == period {
		return false
	}
	clock.display = display
	clock.period = period
	clock.next_frame = 0
	return true
}

refresh_display :: proc(clock: ^Frame_Clock, window: ^sdl.Window, now: u64, trace: bool) {
	if now < clock.next_query {
		return
	}
	// Some changes to a variable refresh mode don't move or resize the window.
	clock.next_query = now + sdl.NS_PER_SECOND
	display := sdl.GetDisplayForWindow(window)
	period := display_period(window, display)
	if set_display(clock, display, period) && trace {
		hz := sdl.NS_PER_SECOND / f64(period) if period > 0 else f64(0)
		fmt.eprintf("Window display=%d refresh=%.3f Hz period=%d ns\n", display, hz, period)
	}
}

// Keep absolute deadlines across normal scheduler jitter. A blocking
// acquire/present already consumes time in this interval. Never wait a
// second interval on top of it or accumulate debt after a long pause.
schedule_frame :: proc(clock: ^Frame_Clock, now: u64) {
	if clock.period == 0 {
		clock.next_frame = 0
		return
	}
	if clock.next_frame == 0 || now > clock.next_frame + clock.period / 2 {
		clock.next_frame = now
	}
	clock.next_frame += clock.period
}

Window_Redraw :: struct {
	idle:           bool,
	map_on_screen:  bool,
	menu_on_screen: bool,
	selection:      int,
	guide:          Field_Guide,
	retry_at:       u64,
}

needs_redraw :: proc(
	state: ^Window_Redraw, g: ^Game, now: u64, flags: sdl.WindowFlags, capture: bool,
	in_menu := false,
) -> bool {
	if capture {
		return true
	}
	if .HIDDEN in flags || .MINIMIZED in flags || .OCCLUDED in flags || now < state.retry_at {
		return false
	}
	if in_menu {
		return !state.menu_on_screen
	}
	return !g.map_open || !state.map_on_screen || state.selection != g.selection || state.guide != g.guide
}

remember_frame :: proc(
	state: ^Window_Redraw, g: ^Game, now: u64, presented, reconfigure: bool, in_menu := false,
) {
	state^ = {}
	if reconfigure {
		return
	}
	if !presented {
		// SDL may still report a visible window when Metal has no drawable.
		// Expose and restore events cancel this fallback immediately.
		state.retry_at = now + 125 * sdl.NS_PER_MS
		state.idle = true
		return
	}
	state.menu_on_screen = in_menu
	state.map_on_screen = !in_menu && g.map_open
	state.selection = g.selection
	state.guide = g.guide
	state.idle = g.map_open || in_menu
}
