package gpu

import "base:intrinsics"
import w "deps:wgpu"

SWARM_COUNT :: 32 * 1024
SWARM_BYTES :: SWARM_COUNT * size_of([4]f32)
SWARM_WORKGROUP :: 64
#assert(SWARM_COUNT % SWARM_WORKGROUP == 0)

Swarm :: struct {
	poses:    w.Buffer,
	pipeline: w.ComputePipeline,
	group:    w.BindGroup,
}

setup_swarm :: proc(r: ^Renderer) -> bool {
	source := w.ShaderSourceWGSL{
		chain = {sType = .ShaderSourceWGSL},
		code = #load("swarm.wgsl", string),
	}
	module := w.DeviceCreateShaderModule(
		r.device, &{label = "Fish WGSL", nextInChain = &source.chain},
	)
	if module == nil {
		return false
	}
	defer w.ShaderModuleRelease(module)
	if intrinsics.atomic_load(&r.failed) {
		return false
	}

	s := &r.swarm
	s.pipeline = w.DeviceCreateComputePipeline(r.device, &{
		label = "Fish schools",
		compute = {module = module, entryPoint = "simulate"},
	})
	if intrinsics.atomic_load(&r.failed) {
		return false
	}
	layout := w.ComputePipelineGetBindGroupLayout(s.pipeline, 0)
	defer w.BindGroupLayoutRelease(layout)
	s.poses = w.DeviceCreateBuffer(r.device, &{
		label = "Fish positions and headings",
		size = SWARM_BYTES,
		usage = {.Storage, .CopySrc},
	})
	entries := [?]w.BindGroupEntry{
		{binding = 0, buffer = r.uniforms, size = UNIFORM_BYTES},
		{binding = 1, buffer = s.poses, size = SWARM_BYTES},
	}
	s.group = w.DeviceCreateBindGroup(r.device, &{
		label = "Fish simulation",
		layout = layout,
		entries = raw_data(entries[:]),
		entryCount = len(entries),
	})
	return !intrinsics.atomic_load(&r.failed)
}

release_swarm :: proc(s: ^Swarm) {
	if s.group != nil {
		w.BindGroupRelease(s.group)
	}
	if s.pipeline != nil {
		w.ComputePipelineRelease(s.pipeline)
	}
	if s.poses != nil {
		w.BufferRelease(s.poses)
	}
}

// The next render pass reads the same storage buffer directly in vs_main.
swarm_pass :: proc(r: ^Renderer, encoder: w.CommandEncoder) {
	pass := w.CommandEncoderBeginComputePass(encoder, &{
		label = "Fish schools",
		timestampWrites = mark(r, .Swarm),
	})
	defer w.ComputePassEncoderRelease(pass)
	w.ComputePassEncoderSetPipeline(pass, r.swarm.pipeline)
	w.ComputePassEncoderSetBindGroup(pass, 0, r.swarm.group)
	w.ComputePassEncoderDispatchWorkgroups(pass, SWARM_COUNT / SWARM_WORKGROUP, 1, 1)
	w.ComputePassEncoderEnd(pass)
}
