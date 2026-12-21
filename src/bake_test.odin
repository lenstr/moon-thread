#+build !js

package main

import "core:slice"
import "core:testing"
import "gpu"

@(test)
lossless_mesh_planes :: proc(t: ^testing.T) {
	// Cover negative deltas, signed zero, wrapping, and all exponent bits.
	words := [?]u32{
		0, 0x80000000, 0xFFFFFFFF, 0x7FC00001,
		1, 0x7FFFFFFF, 0,          0x7FC00000,
		0, 0xFFFFFFFF, 0xFFFFFFFE, 0x00000001,
		2, 0,          0x12345678, 0x87654321,
	}
	packed: [size_of(words)]byte
	result: [len(words)]u32
	for stride in ([?]int{1, 4, 16}) {
		pack_mesh_block(packed[:], words[:], stride)
		unpack_mesh_block(result[:], packed[:], stride)
		testing.expect(t, slice.equal(words[:], result[:]))
		result = {}
	}
}

@(test)
material_chain_ends_at_one_texel :: proc(t: ^testing.T) {
	testing.expect(t, gpu.mip_count(1, 1) == 1)
	testing.expect(t, gpu.mip_bytes(1, 1) == 4)
	testing.expect(t, gpu.mip_count(7, 3) == 3)
	testing.expect(t, gpu.mip_bytes(7, 3) == (7 * 3 + 3 + 1) * 4)
	testing.expect(t, gpu.mip_bytes(1, 8) == (8 + 4 + 2 + 1) * 4)
}
