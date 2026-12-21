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
	queries:   w.QuerySet,
	resolve:   w.Buffer,
	readback:  w.Buffer,
	marks:     [Marker]w.PassTimestampWrites,
}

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
	if !p.supported {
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
	p.recorded = false
	p.pending = !intrinsics.atomic_load(&r.failed)
	return p.pending
}

mark :: proc(r: ^Renderer, section: Marker) -> ^w.PassTimestampWrites {
	return &r.profile.marks[section] if r.profile.pending else nil
}

// Call only after the measured batch. On Metal, resolving timestamps inside
// the measured command buffer can return samples from the preceding frame.
read_profile :: proc(r: ^Renderer) -> (times: Timings, ok: bool) {
	p := &r.profile
	if !p.recorded {
		return
	}
	p.recorded = false
	wait_idle(r)
	encoder := w.DeviceCreateCommandEncoder(r.device)
	defer w.CommandEncoderRelease(encoder)
	w.CommandEncoderResolveQuerySet(encoder, p.queries, 0, STAMP_COUNT, p.resolve, 0)
	w.CommandEncoderCopyBufferToBuffer(encoder, p.resolve, 0, p.readback, 0, TIMING_BYTES)
	command := w.CommandEncoderFinish(encoder)
	defer w.CommandBufferRelease(command)
	w.RawQueueSubmit(r.queue, 1, &command)

	mapped := false
	w.BufferMapAsync(p.readback, {.Read}, 0, TIMING_BYTES, {
		mode = .AllowSpontaneos, callback = on_map, userdata1 = &mapped,
	})
	wait_idle(r)
	if !mapped {
		return
	}
	defer w.BufferUnmap(p.readback)

	ticks := w.BufferGetConstMappedRangeSlice(p.readback, 0, STAMP_COUNT, u64)
	for i in 0 ..< STAMP_COUNT / 2 {
		if ticks[2 * i + 1] < ticks[2 * i] {
			return
		}
	}
	if ticks[0] == 0 || ticks[11] <= ticks[0] {
		return
	}
	scale := f64(w.QueueGetTimestampPeriod(r.queue)) * 1.0e-6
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
		w.BufferRelease(p.readback)
	}
}

finish_sample :: proc(p: ^Profile) {
	if p.pending {
		p.pending = false
		p.recorded = true
	}
}
