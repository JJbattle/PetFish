extends Node

const Stage = preload("res://tests/test_stage.gd")
const Menu = preload("res://scripts/quick_menu.gd")
var launches: Array[String] = []
var failures := 0


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func _ready() -> void:
	Stage.begin(self, 25.0, "FishPet quick menu")
	var vp := Stage.make_stage(self, Vector2i(760, 480))
	await Stage.settled()
	var pet = vp.get_child(0)
	pet.set_process(false)
	var menu: Menu = pet._menu
	var out := ProjectSettings.globalize_path("res://../tools/_debug/entertainment/")
	menu.folder = out + "test profile"
	menu.opener = func(path: String):
		launches.append(path)
		return OK
	pet._reminders.data_path = out + "reminders.json"
	pet._show_panel(true)
	pet._set_menu_open(true)
	await Stage.settled()
	check(not pet._menu_rect.intersects(pet._panel_rect), "menu overlap")
	check(Rect2(Vector2.ZERO, pet.WIN_SIZE).encloses(pet._menu_rect), "menu clipped")
	if DisplayServer.get_name() != "headless":
		Stage.save_png(await Stage.grab(vp), out + "menu.png")
	for action in ["tavern", "sky", "sky_local"]:
		pet._set_menu_open(true)
		menu.find_child("games", true, false).pressed.emit()
		await Stage.settled()
		check(menu.page == "games", "games entry")
		if action == "tavern" and DisplayServer.get_name() != "headless":
			Stage.save_png(await Stage.grab(vp), out + "games.png")
		menu.find_child(action, true, false).pressed.emit()
		check(not pet._menu_open, "close after launch " + action)
	check(launches.size() == 3, "all games launched")
	if launches.size() == 3:
		check(launches[1] == Menu.SKY, "online SKY")
		check(FileAccess.get_file_as_string(launches[0]).contains("JJbattle/dusk-tavern/contents/lab/game.html"), "tavern updater")
		check(FileAccess.get_file_as_string(launches[2]).contains("SKYLINE VS"), "sky backup")
	check(Menu.local_page("../other") == "", "reject unknown games")
	pet._set_menu_open(true)
	menu._select("games")
	menu.opener = func(_path): return FAILED
	menu._select("sky")
	check(pet._menu_open and menu._hint.text.contains("无法打开"), "failure feedback")
	menu._select("home")
	menu._select("memo")
	check(pet._settings._tabs.current_tab == 3 and pet._settings_open, "memo")
	pet._close_settings()
	pet._on_menu_action("alarm")
	check(pet._settings._tabs.current_tab == 2, "alarm")
	pet._close_settings()
	pet._set_menu_open(true)
	pet._on_menu_action("exercise")
	pet._on_notice_action("activity_b")
	pet._on_notice_action("activity_end")
	check(pet._present_phase == "", "no menu pose after exercise")
	check(pet._attention_clip == "" and pet._notice_kind == "", "manual exit")
	pet._on_feed_ready("test")
	pet._on_notice("water", "喝水")
	pet._on_notice("sit", "活动")
	pet._on_notice("alarm", "闹钟")
	check(pet._notice_kind == "alarm", "alarm interrupts habit reminder")
	pet._dismiss_notice()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = pet._bubble_rect.get_center()
	pet._input(click)
	check(pet._notice_card.visible and pet._feed_pending, "bubble priority")
	pet._on_notice_action("later")
	check(pet._notice_kind == "sit", "next reminder")
	pet._reminders.load_data()
	check(pet._reminders._data.water.snooze_until > Time.get_unix_time_from_system() + 590, "persist snooze")
	pet._on_notice_action("stood")
	pet._on_notice("alarm", "第二个闹钟")
	pet._reminders.log_water(250)
	check(pet._notice_kind == "alarm", "water preserves alarm")
	check(not pet._reminders._data.water.has("snooze_until"), "cancel snooze on drink")
	pet._dismiss_notice()
	pet._reminders.snooze("sit")
	pet._reminders._data.sit.snooze_until = 1
	pet._reminders._update()
	check(pet._notice_kind == "sit", "snooze re-fires")
	print("quick_menu finished, failures=", failures)
	get_tree().quit(1 if failures else 0)
