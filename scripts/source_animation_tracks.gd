extends RefCounted
## Pre-resolve unweighted component curves from immutable source AnimationClips.
## Weighted and mutable curves retain the source sampler.
const Curves = preload("res://scripts/native_summon_curves.gd")
const ScalarTrack = preload("res://scripts/particle_size_sampler.gd").Track
const GROUPS := ["m_PositionCurves","m_RotationCurves","m_ScaleCurves","m_EulerCurves","m_FloatCurves"]
var _clips: Dictionary = {}

class Track:
	var axes: Array[ScalarTrack] = []
	var raw: Dictionary
	func scalar(time: float) -> float:
		return axes[0].sample(time) if not axes.is_empty() else Curves.scalar_keys(raw.m_Curve,time)
	func vector(time: float, default: Vector3 = Vector3.ZERO) -> Vector3:
		if axes.is_empty():return Curves.vector_curve(raw,time,default)
		return Vector3(axes[0].sample(time),axes[1].sample(time),axes[2].sample(time))
	func rotation(time: float) -> Quaternion:
		if axes.is_empty():return Curves.quaternion_curve(raw,time)
		var q:=Quaternion(axes[0].sample(time),axes[1].sample(time),axes[2].sample(time),axes[3].sample(time))
		return q.normalized() if q.length_squared()>0.000001 else Quaternion.IDENTITY

func data_for(clip: Dictionary) -> Dictionary:
	var key:String=clip.get("key",clip.get("name",""))
	if _clips.has(key) and is_same(_clips[key].source,clip):return _clips[key].tracks
	var data:Dictionary=clip.data
	var tracks:Dictionary={}
	for group in GROUPS:
		var bound: Array=[]
		for source in data.get(group,[]):
			var track:=Track.new()
			track.raw=source.curve
			var keys:Array=source.curve.m_Curve
			if keys.is_read_only() and not keys.is_empty():
				var components:Array=[""] if group=="m_FloatCurves" else (["x","y","z","w"] if group=="m_RotationCurves" else ["x","y","z"])
				for component in components:
					var axis_keys:Array=keys
					if component!="":
						axis_keys=[]
						for k in keys:axis_keys.append(Curves._component_key(k,component))
					var axis:=ScalarTrack.new()
					if not axis.setup(axis_keys,Curves):
						track.axes.clear()
						break
					track.axes.append(axis)
			var binding:Dictionary=source.duplicate()
			binding.sampler=track
			bound.append(binding)
		tracks[group]=bound
	if clip.is_read_only():_clips[key]={"source":clip,"tracks":tracks}
	return tracks
