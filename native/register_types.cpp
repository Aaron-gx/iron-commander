#include "register_types.h"

#include <gdextension_interface.h>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

#include "perf_kernels.h"
#include "traffic_index.h"

using namespace godot;

void initialize_perf_kernels_module(ModuleInitializationLevel p_level) {
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
	GDREGISTER_CLASS(PerfKernels);
	GDREGISTER_CLASS(TrafficIndex);
}

void uninitialize_perf_kernels_module(ModuleInitializationLevel p_level) {
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
}

extern "C" {
// Entry point named by `entry_symbol` in perf_kernels.gdextension. The name
// must match exactly, otherwise Godot loads the DLL and then silently reports
// that the library failed to initialize.
GDExtensionBool GDE_EXPORT perf_kernels_library_init(GDExtensionInterfaceGetProcAddress p_get_proc_address, GDExtensionClassLibraryPtr p_library, GDExtensionInitialization *r_initialization) {
	::godot::GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);

	init_obj.register_initializer(initialize_perf_kernels_module);
	init_obj.register_terminator(uninitialize_perf_kernels_module);
	init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);

	return init_obj.init();
}
}
