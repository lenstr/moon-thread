package main

import "core:os"
import "core:strings"

// Finder does not set the working directory to the application's resources.
// Leave command-line builds outside an app in their original directory.
enter_bundle_resources :: proc() -> bool {
	dir, err := os.get_executable_directory(context.temp_allocator)
	if err != nil {
		return false
	}
	dir = strings.trim_suffix(dir, "/")
	if !strings.has_suffix(dir, ".app/Contents/MacOS") {
		return false
	}
	resources := strings.concatenate({dir, "/../Resources"}, context.temp_allocator)
	return os.change_directory(resources) == nil
}
