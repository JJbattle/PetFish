extends Panel
## Shared by both characters. Only these fixed destinations can leave the app.
signal action_selected(action: String)

const SIZE := Vector2(256, 190)
const SKY := "https://jjbattle.github.io/skyline-vs/"
const LOCAL := {"tavern": "tavern.html", "sky_local": "sky.html"}
const HOME := [
	["喝水 +250 ml", "water"], ["跟练 1 分钟", "exercise"],
	["备忘录", "memo"], ["闹钟", "alarm"],
	["娱乐", "games"], ["设置", "settings"],
	["更多", "more"], ["退出", "quit"],
]
const MORE := [
	["切换角色", "switch_character"], ["检查更新", "update"],
	["同步投喂", "feed"], ["切换会话", "cycle"],
	["取消固定", "unpin"], ["返回", "home"],
]
var library := {}
var _groups := {}
var _category := ""
var _offset := 0
const GAMES := [
	["暮星酒馆    ·    五族试验场", "tavern"],
	["晴空交锋    ·    SKYLINE VS", "sky"],
	["晴空离线版", "sky_local"], ["返回", "home"],
]

var page := "home"
var opener: Callable = OS.shell_open
var folder := "user://entertainment"
var _font: Font
var _box := VBoxContainer.new()
var _hint: Label


func setup(font: Font) -> void:
	_font = font
	size = SIZE
	var background := StyleBoxFlat.new()
	background.bg_color = Color("101a2dfb")
	background.border_color = Color("426694")
	background.set_border_width_all(1)
	background.set_corner_radius_all(14)
	add_theme_stylebox_override("panel", background)
	_box.position = Vector2(12, 10)
	_box.size = SIZE - Vector2(24, 20)
	_box.add_theme_constant_override("separation", 6)
	add_child(_box)
	show_page("home")


func show_page(target: String) -> void:
	page = target
	for child in _box.get_children():
		_box.remove_child(child)
		child.queue_free()
	var items := HOME.duplicate(true)
	if page == "games":
		items = GAMES
	elif page == "more":
		items = MORE.duplicate(true)
		if not library.is_empty():
			items[0][0] = "切回大肥鱼"
			items.insert(1, ["动作库", "groups"])
			items.insert(2, ["随机动作", "random_pose"])
	elif page in ["groups", "poses"]:
		var names: Array = _groups.keys() if page == "groups" else _groups[_category]
		items = []
		for i in range(_offset, _offset + 5):
			if i < names.size():
				items.append([names[i], "pick_" + str(i)])
			else:
				items.append(["", "blank"])
		items.append(["返回", "up"])
		items.append(["上一页", "prev" if _offset > 0 else "blank"])
		items.append(["下一页", "next" if _offset + 5 < names.size() else "blank"])
	var row: HBoxContainer
	for i in items.size():
		var wide := page == "games" and i < 2
		if wide or i % 2 == 0:
			row = HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			_box.add_child(row)
		var b := Button.new()
		b.name = items[i][1]
		b.text = items[i][0]
		b.disabled = items[i][1] == "blank"
		b.custom_minimum_size.y = 38
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_override("font", _font)
		b.add_theme_font_size_override("font_size", 12 if b.text.length() > 7 else 14)
		for state in ["normal", "hover", "pressed"]:
			var style := StyleBoxFlat.new()
			style.set_corner_radius_all(8)
			style.bg_color = Color("20314a") if state == "normal" else Color("335581")
			if b.name in [&"games", &"tavern", &"sky"] and state == "normal":
				style.bg_color = Color("215782")
			b.add_theme_stylebox_override(state, style)
		b.pressed.connect(_select.bind(items[i][1]))
		row.add_child(b)
	if page == "games" or (page == "more" and library.is_empty()):
		_hint = Label.new()
		_hint.add_theme_font_override("font", _font)
		_hint.add_theme_font_size_override("font_size", 12)
		_hint.add_theme_color_override("font_color", Color("a6c4e4"))
		_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_hint.text = "在默认浏览器打开游戏" if page == "games" else "会话功能用于 Claude Code"
		_box.add_child(_hint)


func set_library(actions: Dictionary) -> void:
	library = actions
	_groups.clear()
	for id in library:
		var group: String = library[id].category
		if group == "未分类":
			group = "日常起居"
		if not _groups.has(group):
			_groups[group] = []
		_groups[group].append(id)


func _select(action: String) -> void:
	if action == "groups" or action == "up":
		_offset = 0
		show_page("more" if action == "up" and page == "groups" else "groups")
	elif action in ["prev", "next"]:
		_offset += 5 if action == "next" else -5
		show_page(page)
	elif action.begins_with("pick_"):
		var i := action.trim_prefix("pick_").to_int()
		if page == "groups":
			_category = _groups.keys()[i]
			_offset = 0
			show_page("poses")
		else:
			action_selected.emit("pose:" + _groups[_category][i])
	elif action in ["games", "more", "home"]:
		show_page(action)
	elif action == "sky" or LOCAL.has(action):
		var destination := SKY if action == "sky" else local_page(action, folder)
		if destination.is_empty() or opener.call(destination) != OK:
			_hint.text = "无法打开，请检查默认浏览器或安装包"
			return
		action_selected.emit("launched")
	else:
		action_selected.emit(action)


## The browser cannot read res:// inside a PCK. Keep a stable local URL across
## launches for the tavern launcher's own browser update cache.
static func local_page(action: String, folder := "user://entertainment") -> String:
	if not LOCAL.has(action):
		return ""
	var file: String = LOCAL[action]
	var source := "res://assets/entertainment/" + file
	var dir := ProjectSettings.globalize_path(folder)
	if not FileAccess.file_exists(source) or DirAccess.make_dir_recursive_absolute(dir) != OK:
		return ""
	var path := dir.path_join(file)
	var expected := FileAccess.get_sha256(source)
	if expected.is_empty():
		return ""
	if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != expected:
		var tmp := path + ".tmp"
		# DirAccess.copy_absolute bypasses the virtual PCK filesystem.
		var data := FileAccess.get_file_as_bytes(source)
		var output := FileAccess.open(tmp, FileAccess.WRITE)
		if output == null:
			return ""
		output.store_buffer(data)
		output.close()
		if FileAccess.get_sha256(tmp) != expected:
			return ""
		if DirAccess.rename_absolute(tmp, path) != OK:
			return ""
	return path
