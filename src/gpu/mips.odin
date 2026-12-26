#+build !js

package gpu

import "core:c"
import "core:fmt"
import "core:mem"
import "core:os"
import stbi "vendor:stb/image"
import w "deps:wgpu"

// Prefix the chain with two little-endian dimensions for the web package.
bake_material :: proc(path: cstring) -> []byte {
	width, height, channels: c.int
	pixels := stbi.load(path, &width, &height, &channels, 4)
	if pixels == nil {
		fmt.eprintln("Cannot load", path, stbi.failure_reason())
		return nil
	}
	defer stbi.image_free(pixels)
	dimensions := [2]u32{u32(width), u32(height)}
	output := make([]byte, size_of(dimensions) + mip_bytes(dimensions.x, dimensions.y))
	copy(output, mem.ptr_to_bytes(&dimensions))
	offset := size_of(dimensions)
	copy(output[offset:], pixels[:width * height * 4])
	for width > 1 || height > 1 {
		next := offset + int(width * height * 4)
		next_w := max(1, width / 2)
		next_h := max(1, height / 2)
		if stbi.resize_uint8_srgb(
			&output[offset], i64(width), i64(height), 0,
			&output[next], i64(next_w), i64(next_h), 0, .RGBA,
		) == nil {
			fmt.eprintln("Could not downsample", path)
			delete(output)
			return nil
		}
		width, height = next_w, next_h
		offset = next
	}
	return output
}

load_material :: proc(r: ^Renderer, path: string) -> w.TextureView {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil {
		fmt.eprintln("Could not load", path, err)
		return nil
	}
	defer delete(data)
	if len(data) < 8 {
		return nil
	}
	return upload_material(r, (^ [2]u32)(raw_data(data))^, data[8:])
}
