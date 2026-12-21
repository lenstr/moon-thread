package main

import "core:sys/posix"
import sdl "deps:sdl3"

cpu_ns :: proc(clock: posix.Clock) -> u64 {
	ts: posix.timespec
	status := posix.clock_gettime(clock, &ts)
	assert(status == .OK)
	return u64(ts.tv_sec) * sdl.NS_PER_SECOND + u64(ts.tv_nsec)
}

thread_ns :: proc() -> u64 {
	return cpu_ns(.THREAD_CPUTIME_ID)
}
