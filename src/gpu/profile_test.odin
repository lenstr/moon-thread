#+build !js

package gpu

import "core:testing"
import w "deps:wgpu"

@(test)
timestamp_callbacks_belong_to_one_readback_buffer :: proc(t: ^testing.T) {
	first, second: u8
	p := Profile{mapping = .Waiting, readback = w.Buffer(rawptr(&second))}
	on_profile_map(.Success, "", &p, &first)
	testing.expect(t, p.mapping == .Waiting)
	on_profile_map(.Error, "", &p, &second)
	on_profile_map(.Success, "", &p, &second)
	testing.expect(t, p.mapping == .Failed)
	p.mapping = .Waiting
	on_profile_map(.Success, "", &p, &second)
	testing.expect(t, p.mapping == .Ready)
}

@(test)
gpu_times_use_the_span_of_overlapping_passes :: proc(t: ^testing.T) {
	ticks := [STAMP_COUNT]u64{
		100, 110, 108, 175, 120, 450, 180, 465, 401, 495, 435, 600,
	}
	times, ok := decode_timings(ticks[:], 1000)
	testing.expect(t, ok)
	testing.expect(t, abs(times.total_ms - .5) < 1e-8)
	testing.expect(t, abs(times.shafts_ms - .094) < 1e-8)
	testing.expect(t, times.scene_ms + times.bloom_ms > times.total_ms)
	_, truncated := decode_timings(ticks[:6], 1000)
	testing.expect(t, !truncated)
	ticks[7] = ticks[6] - 1
	_, reversed := decode_timings(ticks[:], 1000)
	testing.expect(t, !reversed)
}

@(test)
live_profile_never_overwrites_an_outstanding_sample :: proc(t: ^testing.T) {
	r: Renderer
	testing.expect(t, !profile_next_frame(&r))
	r.profile.supported = true
	r.profile.pending = true
	testing.expect(t, !profile_next_frame(&r))
	r.submitted = 17
	finish_sample(&r)
	testing.expect(t, r.profile.recorded_at == 18)
	for _ in r.in_flight {
		r.submitted += 1
		_, ready := poll_profile(&r)
		testing.expect(t, !ready && r.profile.recorded)
		testing.expect(t, !profile_next_frame(&r))
	}
	r.profile.recorded = false
	r.profile.mapping = .Waiting
	testing.expect(t, !profile_next_frame(&r))
	r.profile.mapping = .Failed
	_, ready := poll_profile(&r)
	testing.expect(t, !ready && r.profile.mapping == .Idle)
}
