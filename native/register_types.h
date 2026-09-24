#pragma once

#include <gdextension_interface.h>

#include <godot_cpp/core/class_db.hpp>

using namespace godot;

void initialize_perf_kernels_module(ModuleInitializationLevel p_level);
void uninitialize_perf_kernels_module(ModuleInitializationLevel p_level);
