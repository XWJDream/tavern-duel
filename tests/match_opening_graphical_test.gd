extends SceneTree
## Explicit real-display integration harness. First user arg: PNG/report directory.
## Does not call rule/input adapters directly: clicks enter root.push_input(...,true).
const Hit=preload("res://scripts/source_opening_hit.gd")
const Curves=preload("res://scripts/native_summon_curves.gd")
var game:Node
var output_dir:String
var errors:Array[String]=[]
var displayed_frames:=0
var report:Dictionary={"steps":[],"captures":[]}

func _initialize():
	RenderingServer.frame_post_draw.connect(_on_displayed_frame)
	call_deferred("run")

func _on_displayed_frame():displayed_frames+=1

func require(condition:bool,message:String)->bool:
	if condition:return true
	errors.append(message)
	push_error(message)
	return false

func run():
	var args=OS.get_cmdline_user_args()
	var directory=args[0] if not args.is_empty() else "res://build/graphical-opening"
	output_dir=ProjectSettings.globalize_path(directory) if directory.begins_with("res://") or directory.begins_with("user://") else directory
	if not output_dir.is_absolute_path():output_dir=ProjectSettings.globalize_path("res://").path_join(output_dir)
	report.display_driver=DisplayServer.get_name()
	report.output_dir=output_dir
	report.started_unix=Time.get_unix_time_from_system()
	if not require(DirAccess.make_dir_recursive_absolute(output_dir)==OK,"Cannot create graphical-opening output directory"):
		await finish();return
	if not require(DisplayServer.get_name()!="headless","This opening harness requires a real display driver; exclude it from headless CI"):
		await finish();return
	if not require(change_scene_to_file("res://main.tscn")==OK,"Cannot load production main.tscn"):
		await finish();return
	await scene_changed
	game=current_scene
	if not require(is_instance_valid(game) and game.flow!=null and game.flow.mode=="normal","Production main must start its normal opening"):
		await finish();return
	if not await wait_phase("mulligan",120.0):await finish();return
	var opening=game.flow.visuals.source_opening
	if not require(is_instance_valid(opening),"Native opening presentation is missing"):
		await finish();return
	var ready_deadline=Time.get_ticks_msec()+10000
	while Time.get_ticks_msec()<ready_deadline and (opening.button_birth_age<0 or game.flow.phase_time<opening.button_birth_age+0.65):
		await process_frame
	if not require(opening.button_birth_age>=0 and opening.ui.confirm.root.visible,"Mulligan confirm never became visible"):
		await finish();return
	if not require(not game.input_router.blocked and game.input_router.input_enabled,"Production input router remains blocked after loading"):
		await finish();return
	if not require(game.flow.opening_hand.size()>0 and game.flow.selected.is_empty(),"Fresh mulligan must have cards and no selected replacement"):
		await finish();return
	var first_card_id:String=game.flow.opening_hand[0]
	if not await capture("00-mulligan.png"):await finish();return
	for step in range(3):
		var point=opening_card_center(opening,0)
		if not require(finite_point(point) and opening.card_contains(0,point),"First opening card center failed native collider hit test"):
			await finish();return
		click_board_point(point)
		if not await wait_display_frames(3):await finish();return
		var selected:bool=step!=1
		if not require(game.flow.selected.has(0)==selected and game.flow.selected.size()==(1 if selected else 0),"Production router did not toggle the opening card exactly once at step "+str(step)):
			await finish();return
		report.steps.append({"step":"select" if selected else "cancel","iteration":step,"board_point":point_array(point),"selected":game.flow.selected.duplicate(),"opening_card":game.flow.opening_hand[0]})
		if not await capture(["01-selected.png","02-cancelled.png","03-reselected.png"][step]):await finish();return
	var collider:Dictionary=opening.assets.component(opening.roots.confirm,"BoxCollider")
	if not require(not collider.is_empty(),"Confirm root BoxCollider metadata is absent"):
		await finish();return
	var collider_center:Vector3=opening.ui.confirm.root.global_transform*Curves.vec(collider.data.m_Center)
	var confirm_pixel:Vector2=opening.camera.unproject_position(collider_center)
	var confirm_point:Vector2=confirm_pixel*game.presentation_size/Vector2(opening.viewport.size)-game.presentation_offset
	if not require(finite_point(confirm_point) and opening.confirm_contains(confirm_point),"Camera-projected confirm root collider center failed confirm_contains"):
		await finish();return
	for index in game.flow.first_hand_count:
		if not require(not opening.card_contains(index,confirm_point),"Confirm center is occluded by opening-card hit region "+str(index)):
			await finish();return
	report.steps.append({"step":"confirm_hit","camera_pixel":point_array(confirm_pixel),"board_point":point_array(confirm_point),"screen_point":point_array(game.board_to_screen(confirm_point))})
	click_board_point(confirm_point)
	if not require(game.flow.phase=="replace" and game.flow.replacement_history.size()==1,"Confirm click did not enter the real replacement sequence"):
		await finish();return
	if not require(game.flow.replacement_history[0].index==0 and game.flow.replacement_history[0].old==first_card_id,"Replacement history does not identify the selected original card"):
		await finish();return
	report.replacement_history=game.flow.replacement_history.duplicate(true)
	if not await capture("04-replacement.png"):await finish();return
	if not await wait_phase("playing",90.0):await finish();return
	if not await wait_display_frames(8):await finish();return
	if not require(game.flow.mode=="normal" and game.cards.size()>=game.flow.first_hand_count,"Normal opening did not produce the live hand"):
		await finish();return
	if not await capture("05-playing.png"):await finish();return
	root.mode=Window.MODE_WINDOWED
	root.size=Vector2i(1280,800)
	var resize_deadline=Time.get_ticks_msec()+10000
	while Time.get_ticks_msec()<resize_deadline and root.size!=Vector2i(1280,800):await process_frame
	if not require(root.size==Vector2i(1280,800),"Window did not resize to 1280x800"):
		await finish();return
	if not await wait_display_frames(8):await finish();return
	var hero_point:Vector2=game.PLAYER_HERO
	var screen_point:Vector2=game.board_to_screen(hero_point)
	var hero_target:Dictionary=game.target_at(hero_point,0)
	if not require(finite_point(screen_point) and game.screen_to_board(screen_point).is_equal_approx(hero_point),"Resized hero board/screen hit position failed round trip"):
		await finish();return
	if not require(hero_target.get("type","")=="hero" and int(hero_target.get("side",-1))==0,"Resized friendly hero center failed production target hit test"):
		await finish();return
	if not require(root.get_visible_rect().has_point(screen_point),"Resized hero hit point lies outside the visible viewport"):
		await finish();return
	var actor_camera:Camera3D=game.spatial_scene.camera
	var board_camera:Camera3D=game.original_board_bridge.probe.camera
	if not camera_check(actor_camera,"actors") or not camera_check(board_camera,"board"):
		await finish();return
	report.resize={"window_size":[root.size.x,root.size.y],"presentation_size":point_array(game.presentation_size),"presentation_offset":point_array(game.presentation_offset),"hero_board":point_array(hero_point),"hero_screen":point_array(screen_point),"resolution":game.get_render_resolution_audit()}
	var move=InputEventMouseMotion.new()
	move.position=screen_point
	move.global_position=screen_point
	root.push_input(move,true)
	# Dispatch is synchronous. The next process frame polls the real OS mouse;
	# injected motion does not warp that physical cursor.
	if not require(game.pointer.is_equal_approx(hero_point),"Production router did not preserve resized viewport-to-board coordinates"):
		await finish();return
	if not await wait_display_frames(2):await finish();return
	if not await capture("06-playing-1280x800.png"):await finish();return
	await finish()

func finite_point(point:Vector2)->bool:return is_finite(point.x) and is_finite(point.y)
func point_array(point:Vector2)->Array:return [point.x,point.y]

func opening_card_center(opening,index:int)->Vector2:
	if not opening.cards.has(index):return Vector2.INF
	var card:Dictionary=opening.cards[index]
	if card.pose.is_empty():return Vector2.INF
	var spell:bool=game.definitions[card.key].kind!="minion"
	var center:Vector3=Hit.collider_transform(card.pose,spell)*Hit.local_box(spell).get_center()
	return opening.project(center)

func click_board_point(point:Vector2):
	var screen:Vector2=game.board_to_screen(point)
	var move=InputEventMouseMotion.new()
	move.position=screen;move.global_position=screen
	root.push_input(move,true)
	var down=InputEventMouseButton.new()
	down.button_index=MOUSE_BUTTON_LEFT;down.button_mask=MOUSE_BUTTON_MASK_LEFT;down.pressed=true
	down.position=screen;down.global_position=screen
	root.push_input(down,true)
	var up=InputEventMouseButton.new()
	up.button_index=MOUSE_BUTTON_LEFT;up.pressed=false
	up.position=screen;up.global_position=screen
	root.push_input(up,true)

func wait_phase(expected:String,seconds:float)->bool:
	var deadline=Time.get_ticks_msec()+int(seconds*1000.0)
	while Time.get_ticks_msec()<deadline:
		if not require(is_instance_valid(game),"Production scene disappeared while awaiting "+expected):return false
		if not require(game.native_loading_error.is_empty(),"Opening loading failed: "+game.native_loading_error):return false
		if not game.native_initial_loading and game.flow.phase==expected:return true
		await process_frame
	return require(false,"Wall-clock deadline expired waiting for normal phase "+expected+"; current="+str(game.flow.phase))

func wait_display_frames(count:int)->bool:
	var target=displayed_frames+count
	var deadline=Time.get_ticks_msec()+10000
	while displayed_frames<target and Time.get_ticks_msec()<deadline:await process_frame
	return require(displayed_frames>=target,"Real displayed-frame deadline expired")

func capture(filename:String)->bool:
	if not await wait_display_frames(2):return false
	var image:Image=root.get_texture().get_image()
	if not require(image!=null and not image.is_empty(),"Window framebuffer capture is empty: "+filename):return false
	var path=output_dir.path_join(filename)
	if not require(image.save_png(path)==OK,"Cannot save framebuffer PNG: "+path):return false
	report.captures.append({"file":filename,"width":image.get_width(),"height":image.get_height(),"phase":str(game.flow.phase),"displayed_frames":displayed_frames})
	return true

func camera_check(camera:Camera3D,label:String)->bool:
	if not require(is_instance_valid(camera),"Resized "+label+" camera is absent"):return false
	var viewport=camera.get_viewport()
	var size:Vector2=viewport.get_visible_rect().size
	if not require(size.x>0 and size.y>0,"Resized "+label+" camera viewport is empty"):return false
	var center=size*.5
	var projected=camera.unproject_position(camera.project_ray_origin(center)+camera.project_ray_normal(center)*maxf(1.0,camera.near+1.0))
	if not require(finite_point(projected) and projected.distance_to(center)<.1,"Resized "+label+" camera center ray does not project back into its viewport"):return false
	report.steps.append({"step":"resized_camera","camera":label,"viewport_size":point_array(size),"center_pixel":point_array(projected),"fov":camera.fov})
	return true

func finish():
	report.ok=errors.is_empty()
	report.failures=errors.duplicate()
	report.ended_unix=Time.get_unix_time_from_system()
	if is_instance_valid(game) and game.flow!=null:report.final_phase=str(game.flow.phase)
	var sound=root.get_node_or_null("SoundManager")
	if is_instance_valid(sound):
		await sound.shutdown_audio()
		report.audio_shutdown=sound.shutdown_audit.duplicate(true)
	if is_instance_valid(game):
		game.queue_free()
		await process_frame
	var file=FileAccess.open(output_dir.path_join("report.json"),FileAccess.WRITE)
	if file!=null:
		file.store_string(JSON.stringify(report,"  "))
		file.close()
	else:
		errors.append("Cannot write graphical-opening report")
		push_error(errors.back())
	print("MATCH_OPENING_GRAPHICAL_"+("PASS" if errors.is_empty() else "FAIL")+" output="+output_dir)
	quit(0 if errors.is_empty() else 1)
