package main

// Each block restarts the previous value for each 32-bit component.
// ZigZag deltas keep small steps small in either direction. Separate byte
// planes let gzip compress the high zeros and repeated material attributes.
// All arithmetic is on the original bits, including the float attributes.
MESH_BLOCK_BYTES :: 1024 * 1024

unpack_mesh_block :: proc(words: []u32, packed: []byte, components: int) {
	assert(len(words) * size_of(u32) == len(packed) && len(words) % components == 0)
	rows := len(words) / components
	for column in 0 ..< components {
		plane := packed[column * 4 * rows:]
		previous: u32
		for row in 0 ..< rows {
			code := u32(plane[row]) | u32(plane[rows + row]) << 8 |
			        u32(plane[2 * rows + row]) << 16 | u32(plane[3 * rows + row]) << 24
			previous += (code >> 1) ~ (0 - (code & 1))
			words[row * components + column] = previous
		}
	}
}
