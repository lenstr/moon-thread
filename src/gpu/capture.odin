package gpu

import "base:runtime"
import "core:fmt"
import "core:c"
import "core:os"
import stbi "vendor:stb/image"
import w "deps:wgpu"

Readback :: struct {
	buffer: w.Buffer,
	stride: u32,
	size:   uint,
}

make_readback :: proc(r: ^Renderer) -> Readback {
	stride := (r.width * 4 + 255) & ~u32(255)
	size := uint(stride) * uint(r.height)
	buffer := w.DeviceCreateBuffer(r.device, &{
		label = "Frame readback",
		size = u64(size),
		usage = {.MapRead, .CopyDst},
	})
	return {buffer, stride, size}
}

copy_output :: proc(r: ^Renderer, encoder: w.CommandEncoder) {
	copy := r.frame.readback
	w.CommandEncoderCopyTextureToBuffer(
		encoder,
		&{texture = r.frame.output, aspect = .All},
		&{buffer = copy.buffer, layout = {bytesPerRow = copy.stride, rowsPerImage = r.height}},
		&{r.width, r.height, 1},
	)
}

on_map :: proc "c" (
	status: w.MapAsyncStatus, message: string, user, unused: rawptr,
) {
	if status != .Success {
		context = runtime.default_context()
		fmt.eprintln("wgpu capture", status, message)
	}
	(^bool)(user)^ = status == .Success
}

write_raw :: proc(bytes: []byte) -> bool {
	n, err := os.write(os.stdout, bytes)
	if err != nil || n != len(bytes) {
		fmt.eprintln("RGBA output failed", n, "of", len(bytes), "bytes", err)
		return false
	}
	return true
}

// ffmpeg expects tightly packed RGBA8 rows. WebGPU pads copies to 256 bytes.
stream_frame :: proc(pixels: []byte, width, stride: u32) -> bool {
	row_bytes := int(width) * 4
	if row_bytes == int(stride) {
		return write_raw(pixels)
	}
	for offset := 0; offset < len(pixels); offset += int(stride) {
		if !write_raw(pixels[offset:offset + row_bytes]) {
			return false
		}
	}
	return true
}

save_frame :: proc(r: ^Renderer, copy: Readback, path: cstring) -> bool {
	mapped := false
	w.BufferMapAsync(copy.buffer, {.Read}, 0, copy.size, {
		mode = .AllowSpontaneos, callback = on_map, userdata1 = &mapped,
	})
	wait_idle(r)
	if !mapped {
		return false
	}
	defer w.BufferUnmap(copy.buffer)
	pixels := w.BufferGetConstMappedRange(copy.buffer, 0, copy.size)
	if path == "-" {
		return stream_frame(pixels, r.width, copy.stride)
	}
	return stbi.write_png(
		path, i32(r.width), i32(r.height), 4, raw_data(pixels), c.ptrdiff_t(copy.stride),
	) != 0
}
