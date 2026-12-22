#+build !js

package main

import "core:encoding/json"
import "core:fmt"
import "gpu"

// File offsets live only in the manifest. Adding vertices to one model
// does not change the bytes of any subsequent model.
Vertex_Part :: struct {
	name: string,
	offset, bytes: int,
	copies, step: int,
}

model_range :: proc(model: int) -> (name: string, copies, step: int) {
	switch model {
	case WHALE:
		return "whale", 1, 0
	case LEVIATHAN:
		return "leviathan", 1, 0
	case TURTLE, HATCHLING:
		return "turtles", 2, 1
	case MANTA:
		return "manta", 1, 0
	case JELLY_START ..< JELLY_START + JELLIES:
		return "jelly", JELLIES, -1
	case RAY:
		return "ray", 1, 0
	case HERO, STAFF:
		return "lumi", 1, 0
	case 0:
		return "particles", 1, 0
	case FISH_ID ..= FISH_ID + gpu.SPECIES:
		return "grove", 1, 0
	}
	return "", 0, 0
}

// A group may share a file only if adjusting the shader's pose index
// reproduces every attribute of every other instance.
same_copies :: proc(vertices: []gpu.Vertex, copies, step: int) -> bool {
	if copies <= 0 || len(vertices) % copies != 0 {
		return false
	}
	count := len(vertices) / copies
	for instance in 1 ..< copies {
		for base, i in vertices[:count] {
			expected := base
			expected.data.w += f32(instance * step)
			if expected != vertices[instance * count + i] {
				return false
			}
		}
	}
	return true
}

write_vertices :: proc(vertices: []gpu.Vertex) -> bool {
	parts := make([dynamic]Vertex_Part)
	defer delete(parts)
	stride :: size_of(gpu.Vertex)
	first := 0
	for first < len(vertices) {
		name, copies, step := model_range(int(vertices[first].data.w))
		if name == "" {
			return false
		}
		end := first + 1
		for end < len(vertices) {
			next, _, _ := model_range(int(vertices[end].data.w))
			if next != name {
				break
			}
			end += 1
		}
		if first == 0 {
			name = "vertices"
		}
		group := vertices[first:end]
		if !same_copies(group, copies, step) {
			fmt.eprintln("Non-identical model instances", name)
			return false
		}
		if !write_mesh(name, group[:len(group) / copies]) {
			return false
		}
		append(&parts, Vertex_Part{name, first * stride, len(group) * stride, copies, step})
		first = end
	}
	encoded, err := json.marshal(parts[:])
	defer delete(encoded)
	return err == nil && write_asset("parts.json", encoded)
}
