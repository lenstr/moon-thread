#+build !js

package gpu

import "core:testing"
import w "deps:wgpu"

// Run independently of the CPU-only tests. A real device executes the same
// compute pipeline and uniforms used by the game. No window is required.
Fish_Poses :: [SWARM_COUNT][4]f32

sample_swarm :: proc(
	r: ^Renderer, staging: w.Buffer, output: ^Fish_Poses,
	time: f32, hero, pulse: [4]f32,
) -> bool {
	// Frame prefix in vec4 units, including the opening mat4.
	frame: [14][4]f32
	frame[4].w = time
	frame[8] = hero
	frame[11] = pulse
	w.QueueWriteBuffer(r.queue, r.uniforms, 0, &frame, size_of(frame))
	encoder := w.DeviceCreateCommandEncoder(r.device)
	defer w.CommandEncoderRelease(encoder)
	swarm_pass(r, encoder)
	w.CommandEncoderCopyBufferToBuffer(encoder, r.swarm.poses, 0, staging, 0, SWARM_BYTES)
	command := w.CommandEncoderFinish(encoder)
	defer w.CommandBufferRelease(command)
	w.RawQueueSubmit(r.queue, 1, &command)

	mapped := false
	w.BufferMapAsync(staging, {.Read}, 0, SWARM_BYTES, {
		mode = .AllowSpontaneos, callback = on_map, userdata1 = &mapped,
	})
	wait_idle(r)
	if !mapped {
		return false
	}
	defer w.BufferUnmap(staging)
	output^ = (^Fish_Poses)(w.RawBufferGetConstMappedRange(staging, 0, SWARM_BYTES))^
	return true
}

@(test)
swarm_reacts_and_rewinds :: proc(t: ^testing.T) {
	r: Renderer
	defer destroy(&r)
	if !testing.expect(t, setup_device(&r)) {
		return
	}
	r.uniforms = w.DeviceCreateBuffer(r.device, &{
		size = UNIFORM_BYTES, usage = {.Uniform, .CopyDst},
	})
	if !testing.expect(t, setup_swarm(&r)) {
		return
	}
	staging := w.DeviceCreateBuffer(r.device, &{
		size = SWARM_BYTES, usage = {.MapRead, .CopyDst},
	})
	defer w.BufferRelease(staging)

	base := new(Fish_Poses)
	defer free(base)
	current := new(Fish_Poses)
	defer free(current)
	time :: 7.5
	hero := [4]f32{0, 3, -15, 2}
	pulse := [4]f32{0, 3, -15, 0.4}
	testing.expect(t, sample_swarm(&r, staging, base, time, {}, {}))
	testing.expect(t, sample_swarm(&r, staging, current, time + 1.0 / 60.0, {}, {}))
	deep, west, east, south: bool
	for pose, i in base^ {
		testing.expect(t, pose.xyz != current[i].xyz)
		testing.expect(t, abs(pose.w) <= 3.1416)
		testing.expect(t, abs(pose.x) < 160 && pose.y > -65 && pose.y < 24 && abs(pose.z + 72) < 172)
		deep = deep || pose.y < -41
		west = west || pose.x < -100
		east = east || pose.x > 100
		south = south || pose.z > 40
	}

	testing.expect(t, deep && west && east && south)
	testing.expect(t, sample_swarm(&r, staging, current, time, hero, {}))
	testing.expect(t, current^ != base^)
	avoidance := new(Fish_Poses)
	defer free(avoidance)
	testing.expect(t, sample_swarm(&r, staging, avoidance, time, hero, pulse))
	testing.expect(t, current^ != avoidance^)
	testing.expect(t, sample_swarm(&r, staging, current, time, {}, {}))
	testing.expect(t, current^ == base^)
}
