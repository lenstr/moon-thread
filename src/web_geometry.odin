package main

import "gpu"

// Fixed-width layout shared by the desktop baker and the Wasm reader.
Web_Geometry :: struct {
	base: gpu.Geometry,
	reef: gpu.Reef_Index,
	actors: gpu.Actor_Index,
}
#assert(size_of(Web_Geometry) == size_of(gpu.Geometry) + size_of(gpu.Reef_Index) + size_of(gpu.Actor_Index))
#assert(FISH == gpu.MAX_FISH)
