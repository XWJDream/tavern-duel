extends RefCounted
## A conservative screen-size proof shared by the two particle renderers.
class BillboardSizeBound extends RefCounted:
	var world_to_view: Transform3D
	var radius_scale: float
	var projection_scale: float
	var projection_axes: Vector2
	var safe_maximum: float
	var orthographic: bool

	func fits(center: Vector3, x: Vector3, y: Vector3) -> bool:
		var view_center := world_to_view * center
		if not view_center.is_finite(): return false
		# The sum of the half-axis lengths encloses every corner. The norm of
		# the view basis bounds the change in any view-space coordinate.
		var radius := (x.length() + y.length()) * radius_scale
		if orthographic: return radius * projection_scale < safe_maximum
		var depth := -view_center.z
		if depth <= radius: return false
		# Compare each projected corner to the projected center. The nearest
		# possible depth is depth-radius, including on tilted billboards.
		var lateral := maxf(absf(view_center.x), absf(view_center.y))
		var fraction := projection_scale * radius * (1.0 + lateral / depth) / (depth - radius)
		return fraction < safe_maximum

	func fits_tilted(center: Vector3, x: Vector3, y: Vector3) -> bool:
		var view_center := world_to_view * center
		var half_extents := (world_to_view.basis * x).abs() + (world_to_view.basis * y).abs()
		if not view_center.is_finite() or not half_extents.is_finite(): return false
		var extent := Vector2(half_extents.x, half_extents.y)
		if not orthographic:
			var depth := -view_center.z
			if depth <= half_extents.z: return false
			# Bound each corner's displacement from the projected center
			# using the nearest possible depth and independent axis extents.
			var displacement := Vector2(absf(view_center.x), absf(view_center.y)) * (half_extents.z / depth)
			extent = (extent + displacement) / (depth - half_extents.z)
		extent *= projection_axes
		return maxf(extent.x, extent.y) < safe_maximum

static func build(camera: Camera3D, source_renderer: Dictionary) -> BillboardSizeBound:
	if camera==null or float(source_renderer.get("m_MinParticleSize",0.0))>0.0:return null
	var maximum := float(source_renderer.get("m_MaxParticleSize",0.0))
	if not is_finite(maximum) or maximum<=0.0:return null
	var project := camera.get_camera_projection()
	if project.x.y!=0.0 or project.y.x!=0.0 or project.x.w!=0.0 or project.y.w!=0.0:return null
	var orthographic := camera.projection==Camera3D.PROJECTION_ORTHOGONAL
	if orthographic:
		if project.z.x!=0.0 or project.z.y!=0.0 or project.z.w!=0.0 or project.w.w!=1.0:return null
	elif camera.projection!=Camera3D.PROJECTION_PERSPECTIVE or project.z.w!=-1.0 or project.w.w!=0.0 or project.w.x!=0.0 or project.w.y!=0.0:
		return null
	var pose := camera.get_camera_transform()
	if not pose.is_finite() or absf(pose.basis.determinant())<=0.00000001:return null
	var bound := BillboardSizeBound.new()
	bound.world_to_view=pose.affine_inverse()
	var axes := bound.world_to_view.basis
	bound.radius_scale=sqrt(axes.x.length_squared()+axes.y.length_squared()+axes.z.length_squared())
	bound.projection_scale=maxf(absf(project.x.x),absf(project.y.y))
	bound.projection_axes=Vector2(absf(project.x.x),absf(project.y.y))
	# Borderline sizes use the existing pixel-space projection. This margin
	# leaves room for Vector3 and viewport-coordinate rounding.
	bound.safe_maximum=maximum*0.75
	bound.orthographic=orthographic
	return bound
