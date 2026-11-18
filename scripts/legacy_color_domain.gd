extends RefCounted
## Transport encoded legacy shader values without Mobile's automatic output
## encoding. Only opt in source spatial targets, never the main Canvas or glyph
## Canvas targets. Unpaired targets use HDR; effect captures and paired C/T
## worlds use matched UNorm transport to restore saturation between draws.
static func enabled() -> bool:
 return RenderingServer.get_current_rendering_method() == "mobile"

static func configure(view: SubViewport) -> void:
 view.use_hdr_2d = enabled()

static func configure_capture(view: SubViewport) -> void:
 # Mobile 4.7's non-HDR 3D target stores RGB/2 in RGB10 UNorm. A capture
 # shader writes 2*legacy_RGB; fixed 1/2 tonemap exposure cancels that scale
 # AFTER blending. The following combine pass decodes the sRGB transport.
 # Thus each fragment clamps the destination to [0,1], including alpha-in-RGB.
 # This is a matched transport, never an artistic exposure adjustment.
 view.use_hdr_2d = false

static func configure_capture_environment(environment: Environment, value: Color) -> void:
 environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
 environment.tonemap_exposure = 0.5 if enabled() else 1.0
 var scaled := Color(value.r*2.0,value.g*2.0,value.b*2.0,value.a)
 environment.background_color = scaled.linear_to_srgb() if enabled() else value

static func capture_shader_code(code: String) -> String:
 # Only independent capture variants use this scale. Production materials
 # and shared immutable shader resources remain independent.
 if not enabled():return code
 assert(code.contains("unshaded"),"Bounded capture expects encoded unshaded source formulas")
 return append_fragment(code,"// Matched RGB10 UNorm capture transport; exposure is exactly 1/2.\n ALBEDO *= 2.0;")

static func append_fragment(code: String, tail: String) -> String:
 var fragment := RegEx.create_from_string("\\bvoid\\s+fragment\\s*\\(\\s*\\)").search(code)
 assert(fragment != null,"Capture shader must have a fragment entry")
 var opening := code.find("{",fragment.get_end())
 var depth := 1
 var closing := opening+1
 while closing<code.length() and depth>0:
  if code[closing]=="{":depth+=1
  elif code[closing]=="}":depth-=1
  closing+=1
 assert(depth==0,"Capture fragment must have balanced braces")
 return code.insert(closing-1,"\n "+tail+"\n")

static func clear_color(value: Color) -> Color:
 # Environment always decodes its clear Color. Compensate for numeric targets.
 return value.linear_to_srgb() if enabled() else value

static func configure_label(label: Label3D) -> void:
 # Built-in glyph materials also decode their modulate Color. Atlas alpha is
 # numeric already. Keep RGB and alpha APIs intact for source fade animations.
 if enabled():
  label.modulate = label.modulate.linear_to_srgb()
  label.outline_modulate = label.outline_modulate.linear_to_srgb()
