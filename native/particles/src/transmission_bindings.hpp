#pragma once

#include <godot_cpp/classes/geometry_instance3d.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/shader_material.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/typed_array.hpp>

class TavernTransmissionBindings : public godot::RefCounted {
    GDCLASS(TavernTransmissionBindings, godot::RefCounted)

protected:
    static void _bind_methods();

public:
    godot::PackedInt32Array sync_geometry(
            const godot::TypedArray<godot::GeometryInstance3D> &sources,
            const godot::TypedArray<godot::GeometryInstance3D> &mirrors,
            uint32_t visible_layers) const;

    void sync_uniforms(const godot::Ref<godot::ShaderMaterial> &source,
            const godot::Ref<godot::ShaderMaterial> &mirror,
            const godot::TypedArray<godot::StringName> &names,
            godot::Dictionary previous) const;
};
