package main

import objc "core:sys/darwin/ObjectiveC"
import sdl "deps:sdl3"
import appkit "vendor:darwin/AppKit"

// ProMotion can report a nominal CoreVideo rate below the upper end of
// the active mode. Ask the NSWindow's own screen, including after a move.
screen_interval :: proc(window: ^sdl.Window) -> f64 {
	properties := sdl.GetWindowProperties(window)
	handle := sdl.GetPointerProperty(properties, sdl.PROP_WINDOW_COCOA_WINDOW_POINTER, nil)
	if handle == nil {
		return 0
	}
	screen := appkit.Window_screen((^appkit.Window)(handle))
	selector := objc.sel_registerName("minimumRefreshInterval")
	if screen == nil || !objc.class_respondsToSelector(objc.object_getClass(objc.id(screen)), selector) {
		return 0
	}
	return f64(appkit.Screen_minimumRefreshInterval(screen))
}
