// The source shaders perform legacy encoded RGB arithmetic, including numeric
// alpha-in-RGB and transmission targets. This is a paired contract with
// legacy_color_domain.gd: Mobile uses raw samplers, unconverted Color uniforms
// and paired viewport transport; the final Canvas stays LDR. Never use only
// one half. Bounded effect captures also apply a matched scale and decode.
// LEGACY_COLOR_VALUE is for actual Color inputs only. Keep numeric ST, camera,
// light directions, SH coefficients and vector arrays unhinted: Color hints
// change the resource property type and can discard serialized vector values.
#ifndef LEGACY_COLOR_DOMAIN
#define LEGACY_COLOR_DOMAIN
#if CURRENT_RENDERER == RENDERER_MOBILE
#define LEGACY_SOURCE_COLOR
#define LEGACY_COLOR_VALUE : source_color, color_conversion_disabled
#define LEGACY_EXISTING_COLOR source_color, color_conversion_disabled
#define LEGACY_COVERAGE(value) clamp((value), 0.0, 1.0)
#else
#define LEGACY_SOURCE_COLOR source_color,
#define LEGACY_COLOR_VALUE
#define LEGACY_EXISTING_COLOR source_color
#define LEGACY_COVERAGE(value) (value)
#endif
#endif
