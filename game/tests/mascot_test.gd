extends Node
## Dev/verify: render the spritesheet mascot (dsh1) into an offscreen viewport
## and save a PNG, so repacked spritesheet playback can be checked without
## opening the real transparent overlay.

const Stage = preload("res://tests/test_stage.gd")
const MASCOT_SCENE := "res://mascot.tscn"


func _ready() -> void:
	Stage.begin(self, 30.0, "mascot test")
	var out := "I:/PetFish/tools/_debug/mascot_test.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]

	var vp := SubViewport.new()
	vp.name = "MascotStage"
	vp.size = Vector2i(760, 480)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)

	var mascot = load(MASCOT_SCENE).instantiate()
	mascot.test_window = true
	vp.add_child(mascot)

	var rect := TextureRect.new()
	rect.texture = vp.get_texture()
	rect.size = Vector2(vp.size)
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(rect)

	await Stage.settled()
	# Let the idle animation advance several frames.
	for i in 24:
		await get_tree().process_frame
	var img := await Stage.grab(vp)
	Stage.save_png(img, out)
	print("saved ", out)
	mascot._set_menu_open(true)
	mascot._menu.find_child("games", true, false).pressed.emit()
	if mascot._menu.page != "games" or not Rect2(Vector2.ZERO, mascot.WIN_SIZE).encloses(mascot._menu_rect):
		Stage.die("mascot entertainment menu")
		return
	mascot._menu._select("home")
	if mascot._mascot == null:
		Stage.die("missing player")
		return
	var player = mascot._mascot
	var menu = mascot._menu
	menu._select("more")
	menu._select("groups")
	var count := 0
	for group in menu._groups:
		count += menu._groups[group].size()
	for event in player.EVENTS:
		for id in player.EVENTS[event]:
			if not player.actions.has(id):
				Stage.die("missing " + id)
				return
	if count != 167 or player.sprite_frames.get_animation_speed("default") != 12:
		Stage.die("catalog or speed")
		return
	await Stage.settled()
	Stage.save_png(await Stage.grab(vp), out.get_base_dir() + "/mascot_groups.png")
	menu._select("pick_0")
	menu._select("next")
	menu._select("pick_5")
	await _wait(player)
	if player.current != menu._groups[menu._category][5]:
		Stage.die("manual pick")
		return
	mascot._on_notice("alarm", "测试闹钟")
	await _wait(player)
	if player.current != "摇铃铛报喜" or mascot._pet_image != mascot._mascot_mask:
		Stage.die("alarm")
		return
	mascot._dismiss_notice()
	mascot._on_notice("water", "喝水")
	await _wait(player)
	mascot._on_notice_action("log_250")
	await _wait(player)
	if player.current != "举杯敬酒":
		Stage.die("drink")
		return
	mascot._close_chat()
	mascot._start_activity("activity_a")
	if player.visible:
		Stage.die("coach")
		return
	mascot._end_activity(false)
	if not player.visible:
		Stage.die("restore")
		return
	var preview := Image.create(880, 400, false, Image.FORMAT_RGBA8)
	preview.fill(Color("142035"))
	var names := ["工作加班", "服务生托盘", "举杯敬酒", "摇铃铛报喜", "压腿拉伸", "打主机游戏", "放礼花筒", "沙发打瞌睡"]
	for i in names.size():
		player.request(names[i], 4)
		await _wait(player)
		player.frame = int(player.actions[names[i]].frameCount * 0.5)
		var shot := await Stage.grab(vp)
		preview.blend_rect(shot, Rect2i(58, 280, 220, 200), Vector2i((i % 4) * 220, floori(i / 4.0) * 200))
	Stage.save_png(preview, out.get_base_dir() + "/mascot_samples.png")
	var reminders = mascot._reminders
	mascot._switch_character()
	if mascot._reminders != reminders or mascot._mascot != null:
		Stage.die("switch")
		return
	Stage.ok("mascot actions")


func _wait(player) -> void:
	while player._worker.is_started():
		await get_tree().process_frame
