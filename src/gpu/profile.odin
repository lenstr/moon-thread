package gpu

import "base:intrinsics"
import w "deps:wgpu"

// GPU stages may overlap on tile renderers. Measure the full span between
// the first and last timestamps to avoid counting the overlap twice.
Timings :: struct {
	swarm_ms:  f64,
	shadow_ms: f64,
	scene_ms:  f64,
	bloom_ms:  f64,
	shafts_ms: f64,
	post_ms:   f64,
	total_ms:  f64,
}

Profile :: struct {
	supported: bool,
	pending:   bool,
	recorded:  bool,
	recorded_at: int,
	mapping:   Profile_Map,
	queries:   w.QuerySet,
	resolve:   w.Buffer,
	readback:  w.Buffer,
	marks:     [Marker]w.PassTimestampWrites,
}

Profile_Map :: enum u32 {Idle, Waiting, Ready, Failed}

Marker :: enum {
	Swarm,
	Shadow,
	Scene,
	Bloom_Begin,
	Bloom_End,
	Bloom_Clear,
	Shafts,
	Post,
}

STAMP_COUNT :: 12
TIMING_BYTES :: size_of(u64) * STAMP_COUNT

timestamps :: proc(set: w.QuerySet, start, end: u32) -> w.PassTimestampWrites {
	return {querySet = set, beginningOfPassWriteIndex = start, endOfPassWriteIndex = end}
}

// No query or readback resources are needed during regular gameplay.
profile_next_frame :: proc(r: ^Renderer) -> bool {
	p := &r.profile
	if !p.supported || p.pending || p.recorded || intrinsics.atomic_load(&p.mapping) != .Idle {
		return false
	}
	if p.queries == nil {
		p.queries = w.DeviceCreateQuerySet(r.device, &{type = .Timestamp, count = STAMP_COUNT})
		p.resolve = w.DeviceCreateBuffer(r.device, &{
			label = "Timestamp resolve",
			size = TIMING_BYTES,
			usage = {.QueryResolve, .CopySrc},
		})
		p.readback = w.DeviceCreateBuffer(r.device, &{
			label = "Timestamp readback",
			size = TIMING_BYTES,
			usage = {.CopyDst, .MapRead},
		})
		missing :: w.QUERY_SET_INDEX_UNDEFINED
		p.marks[.Swarm] = timestamps(p.queries, 0, 1)
		p.marks[.Shadow] = timestamps(p.queries, 2, 3)
		p.marks[.Scene] = timestamps(p.queries, 4, 5)
		p.marks[.Bloom_Begin] = timestamps(p.queries, 6, missing)
		p.marks[.Bloom_End] = timestamps(p.queries, missing, 7)
		p.marks[.Bloom_Clear] = timestamps(p.queries, 6, 7)
		p.marks[.Shafts] = timestamps(p.queries, 8, 9)
		p.marks[.Post] = timestamps(p.queries, 10, 11)
	}
	p.pending = !intrinsics.atomic_load(&r.failed)
	return p.pending
}

mark :: proc(r: ^Renderer, section: Marker) -> ^w.PassTimestampWrites {
	return &r.profile.marks[section] if r.profile.pending else nil
}

on_profile_map :: proc "c" (
	status: w.MapAsyncStatus, message: string, user, buffer: rawptr,
) {
	// A browser can finish an old request after the renderer has been
	// rebuilt at the same address. Only its original buffer may complete it.
	p := (^Profile)(user)
	if rawptr(p.readback) != buffer || intrinsics.atomic_load(&p.mapping) != .Waiting {
		return
	}
	state := Profile_Map.Ready if status == .Success else Profile_Map.Failed
	intrinsics.atomic_store(&p.mapping, state)
}

// On Metal a resolve encoded in the measured command buffer can return
// the previous frame. Only resolve after that submission has completed.
resolve_profile :: proc(r: ^Renderer) {
	p := &r.profile
	p.recorded = false
	encoder := w.DeviceCreateCommandEncoder(r.device)
	defer w.CommandEncoderRelease(encoder)
	w.CommandEncoderResolveQuerySet(encoder, p.queries, 0, STAMP_COUNT, p.resolve, 0)
	w.CommandEncoderCopyBufferToBuffer(encoder, p.resolve, 0, p.readback, 0, TIMING_BYTES)
	command := w.CommandEncoderFinish(encoder)
	defer w.CommandBufferRelease(command)
	w.RawQueueSubmit(r.queue, 1, &command)

	intrinsics.atomic_store(&p.mapping, .Waiting)
	w.BufferMapAsync(p.readback, {.Read}, 0, TIMING_BYTES, {
		mode = .AllowSpontaneos, callback = on_profile_map,
		userdata1 = p, userdata2 = rawptr(p.readback),
	})
}

// The frame ring in draw already waits before reusing a slot. Once a full
// ring has passed, the sampled submission is guaranteed complete. Never
// block a live frame for counters, and never reuse a buffer being mapped.
poll_profile :: proc(r: ^Renderer) -> (times: Timings, ok: bool) {
	p := &r.profile
	if p.recorded && r.submitted - p.recorded_at >= len(r.in_flight) {
		resolve_profile(r)
	}
	switch intrinsics.atomic_load(&p.mapping) {
	case .Idle, .Waiting:
		return
	case .Failed:
		intrinsics.atomic_store(&p.mapping, .Idle)
		return
	case .Ready:
		// Make the buffer available for the next measurement only after unmapping.
	}
	defer intrinsics.atomic_store(&p.mapping, .Idle)
	defer w.BufferUnmap(p.readback)

	ticks := w.BufferGetConstMappedRangeSlice(p.readback, 0, STAMP_COUNT, u64)
	when ODIN_OS == .JS {
		return decode_timings(ticks, 1)
	} else {
		return decode_timings(ticks, f64(w.QueueGetTimestampPeriod(r.queue)))
	}
}

decode_timings :: proc(ticks: []u64, period: f64) -> (times: Timings, ok: bool) {
	if len(ticks) != STAMP_COUNT || period <= 0 {
		return
	}
	for i in 0 ..< STAMP_COUNT / 2 {
		if ticks[2 * i + 1] < ticks[2 * i] {
			return
		}
	}
	if ticks[0] == 0 || ticks[11] <= ticks[0] {
		return
	}
	scale := period * 1.0e-6
	times.swarm_ms = f64(ticks[1] - ticks[0]) * scale
	times.shadow_ms = f64(ticks[3] - ticks[2]) * scale
	times.scene_ms = f64(ticks[5] - ticks[4]) * scale
	times.bloom_ms = f64(ticks[7] - ticks[6]) * scale
	times.shafts_ms = f64(ticks[9] - ticks[8]) * scale
	times.post_ms = f64(ticks[11] - ticks[10]) * scale
	times.total_ms = f64(ticks[11] - ticks[0]) * scale
	return times, true
}

release_profile :: proc(p: ^Profile) {
	if p.queries != nil {
		w.QuerySetRelease(p.queries)
	}
	if p.resolve != nil {
		w.BufferRelease(p.resolve)
	}
	if p.readback != nil {
		when ODIN_OS == .JS {
			// mapAsync can finish between two frames. Odin's browser binding
			// only creates a Wasm mapping in GetConstMappedRange, paired with
			// Unmap inside poll_profile. Discard an unread range directly.
			w.BufferDestroy(p.readback)
		} else {
			if intrinsics.atomic_load(&p.mapping) == .Ready {
				w.BufferUnmap(p.readback)
			}
		}
		w.BufferRelease(p.readback)
		p.readback = nil
	}
}

finish_sample :: proc(r: ^Renderer) {
	p := &r.profile
	if p.pending {
		p.pending = false
		p.recorded = true
		p.recorded_at = r.submitted + 1
	}
}
