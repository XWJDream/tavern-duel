// Preserve the original inverse's binary-search result. The polynomial is
// increasing for [0,1], so only the two adjacent grid thresholds matter.
vec3 source_backend_curve(vec3 x) {
 return x * (x * (x * 0.305306011 + 0.682171111) + 0.012522878);
}

vec3 source_backend_inverse(vec3 c) {
#if CURRENT_RENDERER == RENDERER_MOBILE
 return clamp(c, vec3(0.0), vec3(1.0)); // Encoded legacy arithmetic, transported by the paired viewport.
#else
 vec3 target = pow((c + vec3(0.055)) / 1.055, vec3(2.4));
 const float grid = 1048576.0;
 const float interval = 1.0 / grid;
 const float cubic = 0.305306011;
 const float quadratic = 0.682171111;
 const float linear = 0.012522878;
 // Degree-eight Horner seed fitted to the small correction to the original
 // normalized RGB value. Its approximation never determines the output:
 // the adjacent-cell check below must certify the original discrete result.
 vec3 z = vec3(1.0) - c;
 vec3 correction_seed = vec3(1.9894249439);
 correction_seed = correction_seed * z - 7.2623672485;
 correction_seed = correction_seed * z + 10.9560966492;
 correction_seed = correction_seed * z - 8.6985225677;
 correction_seed = correction_seed * z + 3.9060449600;
 correction_seed = correction_seed * z - 0.9608268142;
 correction_seed = correction_seed * z + 0.0956165865;
 correction_seed = correction_seed * z + 0.0012157701;
 correction_seed = correction_seed * z + 0.0000854287;
 vec3 x = c + correction_seed;
 vec3 slope = x * (3.0 * cubic * x + 2.0 * quadratic) + linear;
 x -= (source_backend_curve(x) - target) / slope;
 vec3 low = clamp(floor(x * grid), vec3(0.0), vec3(grid - 1.0)) * interval;
 vec3 high = low + interval;
 // Float rounding near a threshold can land the estimate one cell away.
 vec3 correction = step(source_backend_curve(high), target) + step(source_backend_curve(low), target) - vec3(1.0);
 low = clamp(low + correction * interval, vec3(0.0), vec3(1.0 - interval));
 high = low + interval;
 vec3 ceiling = mix(source_backend_curve(high), vec3(2.0), equal(high, vec3(1.0)));
 if (!all(greaterThanEqual(target, source_backend_curve(low))) || !all(lessThan(target, ceiling))) {
  // Use the reference when the local estimate cannot prove its bracket.
  low = vec3(0.0);
  high = vec3(1.0);
  for (int i = 0; i < 20; i++) {
   vec3 mid = (low + high) * 0.5;
   vec3 take = step(source_backend_curve(mid), target);
   low = mix(low, mid, take);
   high = mix(mid, high, take);
  }
 }
 return mix((low + high) * 0.5, vec3(0.0), lessThanEqual(c, vec3(0.0)));

#endif
}
