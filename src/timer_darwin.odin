package main

import "core:sys/kqueue"
import "core:sys/posix"
import sdl "deps:sdl3"

Frame_Timer :: kqueue.KQ

open_frame_timer :: proc() -> Frame_Timer {
	queue, _ := kqueue.kqueue()
	return queue
}

close_frame_timer :: proc(timer: Frame_Timer) {
	if timer >= 0 {
		posix.close(timer)
	}
}

// Regular sleeps can be coalesced by several milliseconds. Only request
// a punctual wakeup for the remaining part of an active display interval.
// One private queue serves the whole run, with no spin at the deadline.
wait_for_frame :: proc(timer: Frame_Timer, deadline: u64) {
	now := sdl.GetTicksNS()
	if now >= deadline {
		return
	}
	if timer >= 0 {
		// NOTE_CRITICAL from <sys/event.h> is absent from Odin's Timer_Flag.
		NOTE_CRITICAL :: transmute(kqueue.Timer_Flags)u32(0x20)
		request := [1]kqueue.KEvent{{
			ident = 1,
			filter = .Timer,
			flags = {.Add, .One_Shot},
			fflags = {timer = kqueue.TIMER_FLAGS_NSECONDS + NOTE_CRITICAL},
			data = i64(deadline - now),
		}}
		event: [1]kqueue.KEvent
		count, _ := kqueue.kevent(timer, request[:], event[:], nil)
		if count == 1 && .Error not_in event[0].flags {
			return
		}
		// A signal or failed request may already have consumed the interval.
		now = sdl.GetTicksNS()
	}
	if now < deadline {
		sdl.DelayNS(deadline - now)
	}
}
