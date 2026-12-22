package gpu

import "base:intrinsics"
import "core:strings"
import w "deps:wgpu"

make_sampler :: proc(device: w.Device, address: w.AddressMode) -> w.Sampler {
	return w.DeviceCreateSampler(device, &{
		addressModeU = address,
		addressModeV = address,
		addressModeW = address,
		magFilter = .Linear,
		minFilter = .Linear,
		mipmapFilter = .Linear,
		lodMaxClamp = 32,
		maxAnisotropy = 1,
	})
}

make_bindings :: proc(r: ^Renderer, post: bool) -> w.BindGroupLayout {
	entries := [9]w.BindGroupLayoutEntry{
		{
			binding = 0,
			visibility = {.Vertex, .Fragment},
			buffer = {type = .Uniform, minBindingSize = UNIFORM_BYTES},
		},
		{
			binding = 1,
			visibility = {.Vertex, .Fragment},
			sampler = {type = .Filtering},
		},
		{}, {}, {},
		{
			binding = 8,
			visibility = {.Fragment},
			texture = {sampleType = .Depth, viewDimension = ._2D},
		},
		{binding = 9, visibility = {.Fragment}, sampler = {type = .Comparison}},
		{
			binding = 10,
			visibility = {.Vertex},
			buffer = {type = .ReadOnlyStorage, minBindingSize = SWARM_BYTES},
		},
		{
			binding = 11,
			visibility = {.Vertex},
			buffer = {type = .ReadOnlyStorage, minBindingSize = GARDEN_MIN},
		},
	}
	count :: 3
	for i in 0 ..< count {
		entries[i + 2] = {
			binding = u32(i + (5 if post else 2)),
			visibility = {.Vertex, .Fragment},
			texture = {
				sampleType = .Depth if post && i == 1 else .Float,
				viewDimension = ._2D,
				multisampled = b32(post && i == 1 && r.samples > 1),
			},
		}
	}
	if post {
		entries[7] = {
			binding = 12, visibility = {.Fragment},
			texture = {sampleType = .Float, viewDimension = ._2D},
		}
	}
	return w.DeviceCreateBindGroupLayout(r.device, &{
		entryCount = 8 if post else len(entries),
		entries = raw_data(entries[:]),
	})
}

make_layout :: proc(device: w.Device, group: w.BindGroupLayout) -> w.PipelineLayout {
	groups := [1]w.BindGroupLayout{group}
	return w.DeviceCreatePipelineLayout(device, &{
		bindGroupLayoutCount = 1,
		bindGroupLayouts = raw_data(groups[:]),
	})
}

Scene_Phase :: enum {Opaque, Nearby, Translucent, Shadow}

make_scene_pipeline :: proc(
	r: ^Renderer, module: w.ShaderModule, layout: w.PipelineLayout, phase: Scene_Phase,
	reef := false,
) -> w.RenderPipeline {
	attributes := [?]w.VertexAttribute{
		{format = .Float32x3, offset = u64(offset_of(Vertex, position)), shaderLocation = 0},
		{format = .Float32x3, offset = u64(offset_of(Vertex, normal)), shaderLocation = 1},
		{format = .Float32x2, offset = u64(offset_of(Vertex, uv)), shaderLocation = 2},
		{format = .Float32x4, offset = u64(offset_of(Vertex, tint)), shaderLocation = 3},
		{format = .Float32x4, offset = u64(offset_of(Vertex, data)), shaderLocation = 4},
	}
	buffer := w.VertexBufferLayout{
		arrayStride = size_of(Vertex),
		stepMode = .Vertex,
		attributeCount = len(attributes),
		attributes = raw_data(attributes[:]),
	}
	blend := w.BlendState{
		color = {operation = .Add, srcFactor = .SrcAlpha, dstFactor = .OneMinusSrcAlpha},
		alpha = {operation = .Add, srcFactor = .One, dstFactor = .OneMinusSrcAlpha},
	}
	target := w.ColorTargetState{
		format = .RGBA16Float,
		blend = &blend if phase == .Translucent else nil,
		writeMask = w.ColorWriteMaskFlags_All,
	}
	shadow := phase == .Shadow
	vertex := "vs_shadow" if shadow else "vs_main"
	if reef {
		vertex = "vs_reef_shadow" if shadow else "vs_reef"
	}
	fragment := w.FragmentState{
		module = module, entryPoint = "fs_main", targetCount = 1, targets = &target,
	}
	if phase == .Nearby {
		fragment.entryPoint = "fs_nearby"
	} else if phase == .Translucent {
		fragment.entryPoint = "fs_translucent"
	}
	labels := [Scene_Phase]string{
		.Opaque = "Opaque",
		.Nearby = "Nearby reef",
		.Translucent = "Translucent",
		.Shadow = "Shadow",
	}
	return w.DeviceCreateRenderPipeline(r.device, &{
		label = labels[phase],
		layout = layout,
		vertex = {
			module = module,
			entryPoint = vertex,
			bufferCount = 1,
			buffers = &buffer,
		},
		primitive = {topology = .TriangleList, frontFace = .CCW, cullMode = .None},
		depthStencil = &{
			format = .Depth32Float,
			depthCompare = .LessEqual,
			depthWriteEnabled = .False if phase == .Translucent else .True,
			depthBias = 2 if shadow else 0,
			depthBiasSlopeScale = 1.5 if shadow else 0,
		},
		multisample = {count = 1 if shadow else r.samples, mask = max(u32)},
		fragment = nil if shadow else &fragment,
	})
}

make_post_pipeline :: proc(
	device: w.Device, module: w.ShaderModule, layout: w.PipelineLayout, format: w.TextureFormat,
	entry: string = "fs_post",
) -> w.RenderPipeline {
	target := w.ColorTargetState{format = format, writeMask = w.ColorWriteMaskFlags_All}
	return w.DeviceCreateRenderPipeline(device, &{
		label = entry,
		layout = layout,
		vertex = {module = module, entryPoint = "vs_post"},
		primitive = {topology = .TriangleList, frontFace = .CCW, cullMode = .None},
		multisample = {count = 1, mask = max(u32)},
		fragment = &{module = module, entryPoint = entry, targetCount = 1, targets = &target},
	})
}

setup_pipelines :: proc(r: ^Renderer, shader: string, textures: [3]w.TextureView) -> bool {
	source := w.ShaderSourceWGSL{chain = {sType = .ShaderSourceWGSL}, code = shader}
	module := w.DeviceCreateShaderModule(
		r.device, &{label = "Ocean WGSL", nextInChain = &source.chain},
	)
	if module == nil {
		return false
	}
	defer w.ShaderModuleRelease(module)
	if intrinsics.atomic_load(&r.failed) {
		return false
	}

	// The WGSL depth texture declaration selects the matching attachment
	// layout. Four samples are the portable multisample count in WebGPU.
	r.samples = 4 if strings.contains(shader, "texture_depth_multisampled_2d") else 1
	scene := make_bindings(r, false)
	defer w.BindGroupLayoutRelease(scene)
	scene_layout := make_layout(r.device, scene)
	defer w.PipelineLayoutRelease(scene_layout)
	r.opaque = make_scene_pipeline(r, module, scene_layout, .Opaque)
	if intrinsics.atomic_load(&r.failed) {
		return false
	}
	if r.mobile != nil {
		r.reef[.Opaque] = make_scene_pipeline(r, module, scene_layout, .Opaque, reef = true)
		r.reef[.Cutaway] = make_scene_pipeline(r, module, scene_layout, .Nearby, reef = true)
	}
	r.nearby = make_scene_pipeline(r, module, scene_layout, .Nearby)
	r.translucent = make_scene_pipeline(r, module, scene_layout, .Translucent)
	setup_shadow(r, module, strings.contains(shader, "fn vs_shadow"))
	r.shafts = make_post_pipeline(r.device, module, nil, .RGBA16Float, "fs_shafts")
	r.post_layout = make_bindings(r, true)
	r.post_sampler = make_sampler(r.device, .ClampToEdge)
	post_layout := make_layout(r.device, r.post_layout)
	defer w.PipelineLayoutRelease(post_layout)
	// PNG readback always uses RGBA. A BGRA swapchain gets the same shader
	// with a different color format so screenshots need no CPU swizzle.
	r.post = make_post_pipeline(r.device, module, post_layout, .RGBA8Unorm)
	if r.format != .RGBA8Unorm {
		r.window_post = make_post_pipeline(r.device, module, post_layout, r.format)
	}
	if intrinsics.atomic_load(&r.failed) {
		return false
	}
	r.scene_group = make_scene_group(r, scene, textures)
	return r.scene_group != nil && !intrinsics.atomic_load(&r.failed)
}
