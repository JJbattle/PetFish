extends AnimatedSprite2D
## One shared 640 × 360 reference canvas. Atlas crops never change the anchor.
signal pose_changed(mask: Image, bounds: Rect2)

const DIR := "res://assets/pets/dsh1/desktop/"
const SCALE := 0.57
const ORIGIN := Vector2(168, 468) - Vector2(320, 320) * SCALE
const EVENTS := {
	"water": ["服务生托盘"],
	"drink": ["举杯敬酒"],
	"sit": ["压腿拉伸", "打太极拳"],
	"alarm": ["摇铃铛报喜"],
	"memo": ["递包裹"],
	"done": ["放礼花筒", "狂喜原地跳", "得意炫耀转圈"],
	"needs_input": ["紧张搓手抖", "图书管理员嘘"],
	"working": ["工作加班", "收拾书桌"],
	"slack": ["逗猫", "拼拼图", "钓鱼", "梳理鲸鱼尾巴"],
	"chat": ["换装侦探服思考"],
	"reply": ["害羞捂脸偷看", "摘花送镜头"],
	"feed": ["拆礼物"],
	"game": ["打主机游戏", "举荧光棒应援"],
	"writing": ["写毛笔字", "水彩作画"],
	"stretch_done": ["撒花瓣", "得意炫耀转圈"],
	"morning": ["扎马尾", "洗脸", "手冲咖啡", "系围裙"],
	"noon": ["剥橘子", "烤饼干", "掰巧克力", "手摇磨咖啡"],
	"day": ["走路", "折纸飞机", "转魔方", "逗蝴蝶", "吹泡泡"],
	"evening": ["织毛衣", "水彩作画", "弹尤克里里", "逗狗"],
	"night": ["观星指认", "沙发打瞌睡", "铺床单"],
}

var actions: Dictionary
var idle: String
var context := "idle"
var current := ""
var _wanted := ""
var _priority := 0
var _left := 0.0
var _last := {}
var _worker := Thread.new()
var _loading := ""
var _idle_data: Dictionary
var _missing := {}


func setup() -> bool:
	if not FileAccess.file_exists(DIR + "index.json"):
		return false
	var data = JSON.parse_string(FileAccess.get_file_as_string(DIR + "index.json"))
	if not data is Dictionary:
		return false
	actions = data.get("animations", {})
	idle = data.get("idle", "")
	if not actions.has(idle):
		return false
	centered = false
	_idle_data = _decode(actions[idle])
	if _idle_data.is_empty():
		return false
	_idle_data.texture = ImageTexture.create_from_image(_idle_data.image)
	_idle_data.erase("image")
	_show_action(idle, _idle_data)
	return true


static func _decode(entry: Dictionary) -> Dictionary:
	var base := DIR + str(entry.file)
	var atlas := Image.new()
	var mask := Image.new()
	if atlas.load_webp_from_buffer(FileAccess.get_file_as_bytes(base + ".fish")) != OK:
		return {}
	if mask.load_png_from_buffer(FileAccess.get_file_as_bytes(base + ".mask")) != OK:
		return {}
	# PNG grayscale is luminance, so explicitly give the contour an alpha channel.
	var alpha := Image.create(mask.get_width(), mask.get_height(), false, Image.FORMAT_RGBA8)
	for y in mask.get_height():
		for x in mask.get_width():
			if mask.get_pixel(x, y).r > 0.5:
				alpha.set_pixel(x, y, Color.WHITE)
	return {"image": atlas, "mask": alpha}


func _show_action(id: String, decoded: Dictionary) -> void:
	var e: Dictionary = actions[id]
	var atlas: Texture2D = decoded.get("texture")
	if atlas == null:
		atlas = ImageTexture.create_from_image(decoded.image)
	var frames := SpriteFrames.new()
	frames.set_animation_speed("default", e.fps)
	frames.set_animation_loop("default", true)
	var cell := Vector2(e.frameW, e.frameH)
	for i in int(e.frameCount):
		var frame := AtlasTexture.new()
		frame.atlas = atlas
		var grid := Vector2(i % int(e.columns), floori(float(i) / e.columns))
		frame.region = Rect2(grid * (cell + Vector2(2, 2)) + Vector2.ONE, cell)
		frame.filter_clip = true
		frames.add_frame("default", frame)
	position = ORIGIN + Vector2(e.cropBox[0], e.cropBox[1]) * SCALE
	var extent := Vector2(e.cropW, e.cropH) * SCALE
	scale = extent / cell
	sprite_frames = frames
	play("default")
	current = id
	_left = randf_range(28.0, 50.0) if id == idle else float(e.frameCount) / e.fps
	pose_changed.emit(decoded.mask, Rect2(position, extent))


func react(event: String, priority := 2) -> void:
	if not EVENTS.has(event) or priority < _priority:
		return
	var choices: Array = EVENTS[event].duplicate()
	if choices.size() > 1:
		choices.erase(_last.get(event, ""))
	var id: String = choices.pick_random()
	_last[event] = id
	request(id, priority)


func settle() -> void:
	_priority = 0
	request(idle, 0)


func request(id: String, priority := 2) -> void:
	if not actions.has(id) or _missing.has(id) or priority < _priority:
		return
	_priority = priority
	_wanted = id
	if id == idle:
		_priority = 0
		_show_action(idle, _idle_data)
	elif id == current:
		frame = 0
		_left = float(actions[id].frameCount) / actions[id].fps
	elif not _worker.is_started():
		_start_load()


func _start_load() -> void:
	_loading = _wanted
	if _worker.start(_decode.bind(actions[_loading])) != OK:
		_priority = 0
		request(idle, 0)


static func time_group(hour: int) -> String:
	if hour < 6 or hour >= 22:
		return "night"
	if hour < 11:
		return "morning"
	if hour < 14:
		return "noon"
	return "day" if hour < 18 else "evening"


func _process(delta: float) -> void:
	if _worker.is_started():
		if _worker.is_alive():
			return
		var decoded: Dictionary = _worker.wait_to_finish()
		if _wanted != _loading:
			if _wanted != current:
				_start_load()
		elif decoded.is_empty():
			_missing[_loading] = true
			_priority = 0
			request(idle, 0)
		else:
			_show_action(_loading, decoded)
		return
	_left -= delta
	if _left > 0:
		return
	_priority = 0
	if current != idle:
		request(idle, 0)
	elif context == "quiet":
		_left = 12.0
	elif context in ["working", "slack"]:
		react(context, 0)
	else:
		react(time_group(Time.get_time_dict_from_system().hour), 0)


func _exit_tree() -> void:
	if _worker.is_started():
		_worker.wait_to_finish()
