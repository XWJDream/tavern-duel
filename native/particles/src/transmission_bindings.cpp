#include "transmission_bindings.hpp"

#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/classes/mesh_instance3d.hpp>
#include <godot_cpp/classes/multi_mesh.hpp>
#include <godot_cpp/classes/multi_mesh_instance3d.hpp>
#include <godot_cpp/core/class_db.hpp>

using namespace godot;

namespace {

void copy_geometry(GeometryInstance3D &source, GeometryInstance3D &mirror) {
    const Transform3D transform = source.get_global_transform();
    if (mirror.get_global_transform() != transform) {
        mirror.set_global_transform(transform);
    }
    if (!mirror.is_visible()) {
        mirror.show();
    }

    // The two targets use the same bounds, sorting, and distance fade.
    const uint32_t layers = source.get_layer_mask();
    if (mirror.get_layer_mask() != layers) {
        mirror.set_layer_mask(layers);
    }
    const double sorting_offset = source.get_sorting_offset();
    if (mirror.get_sorting_offset() != sorting_offset) {
        mirror.set_sorting_offset(sorting_offset);
    }
    const bool sort_from_bounds = source.is_sorting_use_aabb_center();
    if (mirror.is_sorting_use_aabb_center() != sort_from_bounds) {
        mirror.set_sorting_use_aabb_center(sort_from_bounds);
    }
    const AABB bounds = source.get_custom_aabb();
    if (mirror.get_custom_aabb() != bounds) {
        mirror.set_custom_aabb(bounds);
    }
    const double cull_margin = source.get_extra_cull_margin();
    if (mirror.get_extra_cull_margin() != cull_margin) {
        mirror.set_extra_cull_margin(cull_margin);
    }
    const double transparency = source.get_transparency();
    if (mirror.get_transparency() != transparency) {
        mirror.set_transparency(transparency);
    }
    const double range_begin = source.get_visibility_range_begin();
    if (mirror.get_visibility_range_begin() != range_begin) {
        mirror.set_visibility_range_begin(range_begin);
    }
    const double range_end = source.get_visibility_range_end();
    if (mirror.get_visibility_range_end() != range_end) {
        mirror.set_visibility_range_end(range_end);
    }
    const double begin_margin = source.get_visibility_range_begin_margin();
    if (mirror.get_visibility_range_begin_margin() != begin_margin) {
        mirror.set_visibility_range_begin_margin(begin_margin);
    }
    const double end_margin = source.get_visibility_range_end_margin();
    if (mirror.get_visibility_range_end_margin() != end_margin) {
        mirror.set_visibility_range_end_margin(end_margin);
    }
    const auto fade = source.get_visibility_range_fade_mode();
    if (mirror.get_visibility_range_fade_mode() != fade) {
        mirror.set_visibility_range_fade_mode(fade);
    }
    const bool ignore_occlusion = source.is_ignoring_occlusion_culling();
    if (mirror.is_ignoring_occlusion_culling() != ignore_occlusion) {
        mirror.set_ignore_occlusion_culling(ignore_occlusion);
    }

    if (auto *source_mesh = Object::cast_to<MeshInstance3D>(&source)) {
        auto *mirror_mesh = Object::cast_to<MeshInstance3D>(&mirror);
        const Ref<Mesh> mesh = source_mesh->get_mesh();
        if (mirror_mesh->get_mesh() != mesh) {
            mirror_mesh->set_mesh(mesh);
        }
        for (int32_t shape = 0; shape < source_mesh->get_blend_shape_count(); ++shape) {
            const double weight = source_mesh->get_blend_shape_value(shape);
            if (mirror_mesh->get_blend_shape_value(shape) != weight) {
                mirror_mesh->set_blend_shape_value(shape, weight);
            }
        }
    } else if (auto *source_multimesh = Object::cast_to<MultiMeshInstance3D>(&source)) {
        auto *mirror_multimesh = Object::cast_to<MultiMeshInstance3D>(&mirror);
        const Ref<MultiMesh> mesh = source_multimesh->get_multimesh();
        if (mirror_multimesh->get_multimesh() != mesh) {
            mirror_multimesh->set_multimesh(mesh);
        }
    }
}

} // namespace

void TavernTransmissionBindings::_bind_methods() {
    ClassDB::bind_method(D_METHOD("sync_geometry", "sources", "mirrors", "visible_layers"),
            &TavernTransmissionBindings::sync_geometry);
    ClassDB::bind_method(D_METHOD("sync_uniforms", "source", "mirror", "names", "previous"),
            &TavernTransmissionBindings::sync_uniforms);
}

PackedInt32Array TavernTransmissionBindings::sync_geometry(
        const TypedArray<GeometryInstance3D> &sources,
        const TypedArray<GeometryInstance3D> &mirrors,
        uint32_t visible_layers) const {
    PackedInt32Array visible_slots;
    if (sources.size() != mirrors.size()) {
        return visible_slots;
    }
    for (int32_t index = 0; index < sources.size(); ++index) {
        Object *source_object = sources[index];
        Object *mirror_object = mirrors[index];
        auto *source = Object::cast_to<GeometryInstance3D>(source_object);
        auto *mirror = Object::cast_to<GeometryInstance3D>(mirror_object);
        if (!source || !mirror) {
            continue;
        }
        if (!source->is_visible_in_tree() || !(source->get_layer_mask() & visible_layers)) {
            if (mirror->is_visible()) {
                mirror->hide();
            }
            continue;
        }
        copy_geometry(*source, *mirror);
        visible_slots.push_back(index);
    }
    return visible_slots;
}

void TavernTransmissionBindings::sync_uniforms(const Ref<ShaderMaterial> &source,
        const Ref<ShaderMaterial> &mirror, const TypedArray<StringName> &names,
        Dictionary previous) const {
    if (source.is_null() || mirror.is_null()) {
        return;
    }
    for (int64_t index = 0; index < names.size(); ++index) {
        const StringName name = names[index];
        const Variant value = source->get_shader_parameter(name);
        if (!previous.has(name) || previous[name] != value) {
            mirror->set_shader_parameter(name, value);
            previous[name] = value.get_type() == Variant::ARRAY || value.get_type() == Variant::DICTIONARY
                    ? value.duplicate(true)
                    : value;
        }
    }
}
