package gpu

import "base:intrinsics"
import w "deps:wgpu"

// Letters and artwork use the same atlas baked once by tools/hud.py. Offsets are relative to the
// baseline and include the transparent border around each glyph.
Glyph :: struct {
	code: u32,
	x, y, width, height: u16,
	left, top: i16,
	advance: f32,
}
#assert(size_of(Glyph) == 20)

Ink :: [4]u8
Overlay_Quad :: struct {
	clip, uv: [4]f32,
	shape:    [3]f32,
	ink:      Ink,
}
#assert(size_of(Overlay_Quad) == 48)

// Entries after Wand follow assets/ui/symbols.svg in document order.
Icon :: enum {
	Basin, Title, Garden, Rings, Turtles, Wreck, Chimes, Spiral, Beacon, Pearl, Wand,
	Play, Pause, Back, Close, Map, Volume, Muted, Full, Window, Keys, Routes, Compass,
	Wave, Bolt, Rise, Dive, Star, Glow, Arrow, Check, Pin, Pin_Off, Manta, Yarn, Home,
	Camera, Eye, Eye_Off, Help, Next, Reset, Quit, Install, Refresh, Menu, Lens,
	Moon, Sun, Palace,
}
ICON_BASE :: 0x460

Overlay :: struct {
	glyphs: [ICON_BASE + len(Icon)]Glyph,
	em: f32,
	texel: [2]f32,
	quads: [2048]Overlay_Quad,
	count: int,
	wait_ns: u64,
	origin, to_clip: [2]f32,
	scale: f32,

	buffer: w.Buffer,
	group: w.BindGroup,
	capture, window: w.RenderPipeline,
}

read_overlay_metrics :: proc(r: ^Renderer, data: []byte) -> (width, height: u32, end: int) {
	if len(data) < 20 || string(data[:4]) != "MTA2" {
		return
	}
	header := (^ [4]u32)(raw_data(data[4:]))^
	w, h, em, count := header[0], header[1], header[2], int(header[3])
	if w == 0 || h == 0 || w > 4096 || h > 4096 || w % 4 != 0 || h % 4 != 0 ||
	   em == 0 || count <= 0 || count > (len(data) - 20) / size_of(Glyph) {
		return
	}
	panel := &r.overlay
	panel.em = f32(em)
	panel.texel = {1 / f32(w), 1 / f32(h)}
	for glyph in ([^]Glyph)(raw_data(data[20:]))[:count] {
		if glyph.code >= len(panel.glyphs) || u32(glyph.x) + u32(glyph.width) > w ||
		   u32(glyph.y) + u32(glyph.height) > h {
			return
		}
		panel.glyphs[glyph.code] = glyph
	}
	for i in Icon {
		if panel.glyphs[ICON_BASE + int(i)].width == 0 {
			return
		}
	}
	return w, h, 20 + count * size_of(Glyph)
}

load_overlay_atlas :: proc(r: ^Renderer, data: []byte) -> w.TextureView {
	width, height, pixel_offset := read_overlay_metrics(r, data)
	size := int(width) * int(height) * 4
	if pixel_offset == 0 || len(data) != pixel_offset + size + size / 4 + size / 16 {
		return nil
	}
	texture := w.DeviceCreateTexture(r.device, &{
		label = "Game interface", dimension = ._2D,
		size = {width, height, 1}, format = .RGBA8Unorm, mipLevelCount = 3,
		sampleCount = 1, usage = {.CopyDst, .TextureBinding},
	})
	defer w.TextureRelease(texture)
	for level in 0 ..< 3 {
		w.QueueWriteTexture(
			r.queue, &{texture = texture, mipLevel = u32(level), aspect = .All},
			raw_data(data[pixel_offset:]), uint(width * height * 4),
			&{bytesPerRow = width * 4, rowsPerImage = height}, &{width, height, 1},
		)
		pixel_offset += int(width * height * 4)
		width /= 2
		height /= 2
	}
	return w.TextureCreateView(texture)
}

overlay_pipeline :: proc(
	r: ^Renderer, module: w.ShaderModule, layout: w.PipelineLayout, format: w.TextureFormat,
) -> w.RenderPipeline {
	attributes := [?]w.VertexAttribute{
		{format = .Float32x4, offset = 0, shaderLocation = 0},
		{format = .Float32x4, offset = 16, shaderLocation = 1},
		{format = .Float32x3, offset = 32, shaderLocation = 2},
		{format = .Unorm8x4, offset = 44, shaderLocation = 3},
	}
	buffer := w.VertexBufferLayout{
		arrayStride = size_of(Overlay_Quad), stepMode = .Instance,
		attributeCount = len(attributes), attributes = &attributes[0],
	}
	blend := w.BlendState{
		color = {operation = .Add, srcFactor = .SrcAlpha, dstFactor = .OneMinusSrcAlpha},
		alpha = {operation = .Add, srcFactor = .One, dstFactor = .OneMinusSrcAlpha},
	}
	target := w.ColorTargetState{format = format, blend = &blend, writeMask = w.ColorWriteMaskFlags_All}
	return w.DeviceCreateRenderPipeline(r.device, &{
		label = "Ocean interface", layout = layout,
		vertex = {module = module, entryPoint = "vs_overlay", bufferCount = 1, buffers = &buffer},
		primitive = {topology = .TriangleStrip, frontFace = .CCW, cullMode = .None},
		multisample = {count = 1, mask = max(u32)},
		fragment = &{module = module, entryPoint = "fs_overlay", targetCount = 1, targets = &target},
	})
}

upload_overlay :: proc(r: ^Renderer, data: []byte) -> bool {
	atlas := load_overlay_atlas(r, data)
	if atlas == nil {
		return false
	}
	defer w.TextureViewRelease(atlas)
	return bind_overlay(r, atlas)
}

bind_overlay :: proc(r: ^Renderer, atlas: w.TextureView) -> bool {
	source := w.ShaderSourceWGSL{
		chain = {sType = .ShaderSourceWGSL}, code = #load("overlay.wgsl", string),
	}
	module := w.DeviceCreateShaderModule(r.device, &{label = "Overlay", nextInChain = &source.chain})
	defer w.ShaderModuleRelease(module)
	entries := [?]w.BindGroupLayoutEntry{
		{binding = 0, visibility = {.Fragment}, texture = {sampleType = .Float, viewDimension = ._2D}},
		{binding = 1, visibility = {.Fragment}, sampler = {type = .Filtering}},
	}
	group := w.DeviceCreateBindGroupLayout(r.device, &{entries = &entries[0], entryCount = len(entries)})
	defer w.BindGroupLayoutRelease(group)
	bindings := [?]w.BindGroupEntry{
		{binding = 0, textureView = atlas},
		{binding = 1, sampler = r.post_sampler},
	}
	panel := &r.overlay
	panel.group = w.DeviceCreateBindGroup(r.device, &{
		layout = group, entries = &bindings[0], entryCount = len(bindings),
	})
	panel.buffer = w.DeviceCreateBuffer(r.device, &{
		label = "Overlay instances", usage = {.Vertex, .CopyDst}, size = size_of(panel.quads),
	})
	layout := make_layout(r.device, group)
	defer w.PipelineLayoutRelease(layout)
	panel.capture = overlay_pipeline(r, module, layout, .RGBA8Unorm)
	if r.format != .RGBA8Unorm {
		panel.window = overlay_pipeline(r, module, layout, r.format)
	}
	return !intrinsics.atomic_load(&r.failed)
}

release_overlay :: proc(panel: ^Overlay) {
	if panel.buffer != nil {
		w.BufferRelease(panel.buffer)
	}
	if panel.group != nil {
		w.BindGroupRelease(panel.group)
	}
	if panel.capture != nil {
		w.RenderPipelineRelease(panel.capture)
	}
	if panel.window != nil {
		w.RenderPipelineRelease(panel.window)
	}
}

draw_overlay :: proc(panel: ^Overlay, pass: w.RenderPassEncoder, window: bool) {
	pipeline := panel.window if window && panel.window != nil else panel.capture
	w.RenderPassEncoderSetPipeline(pass, pipeline)
	w.RenderPassEncoderSetBindGroup(pass, 0, panel.group)
	w.RenderPassEncoderSetVertexBuffer(pass, 0, panel.buffer, 0, size_of(panel.quads))
	w.RenderPassEncoderDraw(pass, 4, u32(panel.count), 0, 0)
}

begin_panel :: proc(panel: ^Overlay, width, height: u32, origin: [2]f32, scale: f32) {
	panel.to_clip = {2 / f32(width), -2 / f32(height)}
	panel.origin = origin
	panel.scale = scale
}

panel_quad :: proc(
	panel: ^Overlay, position, size: [2]f32, ink: Ink, radius: f32, uv: [4]f32 = {},
) {
	assert(panel.count < len(panel.quads))
	pos := (panel.origin + position * panel.scale) * panel.to_clip + [2]f32{-1, 1}
	extent := size * panel.scale
	clip_size := extent * panel.to_clip
	panel.quads[panel.count] = {
		clip = {pos.x, pos.y, clip_size.x, clip_size.y},
		uv = uv,
		shape = {extent.x, extent.y, radius * panel.scale if radius >= 0 else radius},
		ink = ink,
	}
	panel.count += 1
}

panel_rect :: proc(panel: ^Overlay, x, y, w, h: f32, ink: Ink, radius: f32 = 0) {
	if w > 0 && h > 0 {
		panel_quad(panel, {x, y}, {w, h}, ink, min(radius, min(w, h) * .5))
	}
}

lookup_glyph :: proc(panel: ^Overlay, code: rune) -> Glyph {
	if code == '—' {
		return panel.glyphs['-']
	}
	if int(code) >= ICON_BASE || panel.glyphs[code].code == 0 {
		return panel.glyphs['?']
	}
	return panel.glyphs[code]
}

text_width :: proc(panel: ^Overlay, size: f32, text: string) -> f32 {
	width: f32
	for code in text {
		width += lookup_glyph(panel, code).advance
	}
	return width * size / panel.em
}

// Image centres and widths are in the same logical units as panel_text.
// Rotation uses the unused corner-radius fields and is for square icons.
picture :: proc(
	panel: ^Overlay, icon: Icon, x, y, width: f32,
	ink: Ink = {255, 255, 255, 255}, axis: [2]f32 = {1, 0},
) {
	g := panel.glyphs[ICON_BASE + int(icon)]
	size := [2]f32{f32(g.width), f32(g.height)}
	extent := size * (width / size.x)
	origin := [2]f32{x, y} - extent * .5
	uv := [2]f32{f32(g.x), f32(g.y)} * panel.texel
	span := size * panel.texel
	panel_quad(panel, origin, extent, ink, -2, {uv.x, uv.y, span.x, span.y})
	panel.quads[panel.count-1].shape.xy = axis
}

panel_text :: proc(
	panel: ^Overlay, x, baseline, size: f32, ink: Ink, text: string,
	align: enum {Left, Center, Right} = .Left,
) -> f32 {
	s := size / panel.em
	cursor := x
	if align != .Left {
		width := text_width(panel, size, text)
		cursor -= width if align == .Right else width * .5
	}
	for code in text {
		g := lookup_glyph(panel, code)
		if code != ' ' {
			origin := [2]f32{cursor, baseline} + [2]f32{f32(g.left), f32(g.top)} * s
			extent := [2]f32{f32(g.width), f32(g.height)}
			uv := [2]f32{f32(g.x), f32(g.y)} * panel.texel
			span := extent * panel.texel
			panel_quad(panel, origin, extent * s, ink, -1, {uv.x, uv.y, span.x, span.y})
		}
		cursor += g.advance * s
	}
	return cursor
}
