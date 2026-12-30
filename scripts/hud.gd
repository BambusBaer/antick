class_name Hud
extends Control
## Anzeige im Spiel: Blut, Rohstoffe, Uhr, Bauauswahl und das Kreis-Minispiel.

const KEYS := [KEY_Q, KEY_E, KEY_F]
const KEY_NAMES := ["Q", "E", "F"]
const FREE_AFTER := 1.5
const TURN_TIME := 1.6
const GREEN := 0.9
## Im Uhrzeigersinn ab Norden, alle 45 Grad.
const COMPASS := ["N", "NO", "O", "SO", "S", "SW", "W", "NW"]
const COMPASS_NAMES := ["Norden", "Nordosten", "Osten", "Südosten", "Süden", "Südwesten", "Westen", "Nordwesten"]
const COMPASS_WIDTH := 440.0
## So viel vom Rundumblick zeigt der Kompass.
const COMPASS_VIEW := PI

var round_state: Round
var ant: Ant

var _top := Label.new()
var _hint := Label.new()
var _bag := Label.new()
var _center := Label.new()
var _message_left := 0.0
var _stuck_time := 0.0
var _pointer := 0.0
var _green_at := PI
var _key := 0
var _pause := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	_setup(_top, PRESET_TOP_WIDE, 20, HORIZONTAL_ALIGNMENT_CENTER)
	_top.offset_top = 66
	_setup(_center, PRESET_TOP_WIDE, 28, HORIZONTAL_ALIGNMENT_CENTER)
	_center.offset_top = 172
	_setup(_bag, PRESET_BOTTOM_LEFT, 17, HORIZONTAL_ALIGNMENT_LEFT)
	_bag.offset_left = 24
	_bag.offset_top = -124
	_setup(_hint, PRESET_BOTTOM_RIGHT, 17, HORIZONTAL_ALIGNMENT_RIGHT)
	_hint.offset_left = -640
	_hint.offset_right = -24
	_hint.offset_top = -130
	_hint.grow_horizontal = GROW_DIRECTION_BEGIN
	_hint.grow_vertical = GROW_DIRECTION_BEGIN


func _setup(label: Label, preset: LayoutPreset, font_size: int, align: HorizontalAlignment) -> void:
	add_child(label)
	label.set_anchors_and_offsets_preset(preset)
	label.horizontal_alignment = align
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_constant_override("outline_size", 7)
	label.add_theme_color_override("font_outline_color", Color(0.08, 0.04, 0.02))
	label.mouse_filter = MOUSE_FILTER_IGNORE


func announce(text: String) -> void:
	_center.text = text
	_message_left = 5.0


func _me() -> Dictionary:
	if round_state == null or not round_state.active or not is_instance_valid(ant):
		return {}
	return round_state.players.get(ant.id, {})


func _process(delta: float) -> void:
	var me := _me()
	if me.is_empty():
		return
	var s := round_state.state
	match s.phase:
		"tag":
			_top.text = "Tag   ·   noch %d s bis zur Nacht %d von %d" % [ceili(s.time), s.wave + 1, Round.WAVES]
		"nacht":
			_top.text = "Nacht %d von %d   ·   noch %d Zecken" % [s.wave, Round.WAVES, s.ticks]
		"gewonnen":
			_top.text = "Geschafft!   ·   Der Gastgeber startet mit Enter die nächste, härtere Staffel"
		"verloren":
			_top.text = "Verloren   ·   Der Gastgeber startet mit Enter neu"
	_bag.text = "Dabei: %s\nLager: %s" % [_list(me.bag), _list(s.stock)]
	_message_left -= delta
	if me.dead > 0:
		_center.text = "Leer gesaugt! Du schlüpfst in %d s neu." % ceili(me.dead)
	elif _message_left <= 0:
		_center.text = ""
	_show_options()
	_run_minigame(me, delta)
	queue_redraw()


func _list(amounts: Dictionary) -> String:
	var parts := PackedStringArray()
	for kind: String in amounts:
		if amounts[kind] > 0:
			parts.append("%d %s" % [amounts[kind], Round.NAMES[kind]])
	return ", ".join(parts) if parts else "nichts"


func _show_options() -> void:
	var lines := PackedStringArray()
	var number := 1
	for option: Dictionary in round_state.options(ant.id):
		var line := "[%d] %s (%s)" % [number, option.name, _list(option.cost)]
		if option.why != "":
			line += " · " + option.why
		lines.append(line)
		number += 1
	_hint.text = "\n".join(lines)


func _unhandled_key_input(event: InputEvent) -> void:
	if _me().is_empty() or not event.is_pressed() or event.is_echo():
		return
	var key: int = event.physical_keycode
	if _minigame_on():
		if key in KEYS:
			_answer(KEYS.find(key))
		return
	var number := key - KEY_1
	var list := round_state.options(ant.id)
	if number >= 0 and number < list.size() and list[number].why == "":
		round_state.order.rpc_id(1, list[number].key)


# --- Kompass -----------------------------------------------------------------

## Norden ist -Z, wie beim Heulschrei. Die Marke in der Mitte ist die Blickrichtung.
func _draw_compass(middle_x: float) -> void:
	var heading := fposmod(-ant.rotation.y, TAU)
	var font := get_theme_default_font()
	var box := Rect2(middle_x - COMPASS_WIDTH / 2, 10, COMPASS_WIDTH, 30)
	draw_rect(box.grow(3), Color(0.1, 0.05, 0.03, 0.8))
	# Kleine Striche alle 15 Grad, Buchstaben alle 45.
	for i in 24:
		var offset := wrapf(i * TAU / 24 - heading, -PI, PI)
		if absf(offset) > COMPASS_VIEW / 2 - 0.08:
			continue
		var x := middle_x + offset / COMPASS_VIEW * COMPASS_WIDTH
		if i % 3 != 0:
			draw_line(Vector2(x, 19), Vector2(x, 31), Color(0.7, 0.65, 0.55), 2)
			continue
		var color := Color(1.0, 0.45, 0.35) if i == 0 else Color.WHITE
		draw_string(font, Vector2(x - 20, 32), COMPASS[i / 3], HORIZONTAL_ALIGNMENT_CENTER, 40, 19, color)
	draw_colored_polygon(PackedVector2Array([Vector2(middle_x - 8, 4), Vector2(middle_x + 8, 4),
		Vector2(middle_x, 15)]), Color(1.0, 0.8, 0.15))
	var facing: String = COMPASS_NAMES[roundi(heading / (TAU / 8)) % 8]
	draw_string_outline(font, Vector2(middle_x - 150, 60), "Blick nach " + facing,
		HORIZONTAL_ALIGNMENT_CENTER, 300, 16, 6, Color(0.08, 0.04, 0.02))
	draw_string(font, Vector2(middle_x - 150, 60), "Blick nach " + facing,
		HORIZONTAL_ALIGNMENT_CENTER, 300, 16)


# --- Kreis-Minispiel zum Abschuetteln der eigenen Zecke -----------------------

func _minigame_on() -> bool:
	return _stuck_time > FREE_AFTER and _pause <= 0


func _run_minigame(me: Dictionary, delta: float) -> void:
	if not me.stuck or me.dead > 0:
		_stuck_time = 0.0
		_pause = 0.0
		return
	if _stuck_time <= FREE_AFTER and _stuck_time + delta > FREE_AFTER:
		_new_try()
	_stuck_time += delta
	if _pause > 0:
		_pause -= delta
		if _pause <= 0:
			_new_try()
		return
	if _minigame_on():
		_pointer += TAU / TURN_TIME * delta
		if _pointer > _green_at + GREEN / 2 + 0.15:
			_pause = 1.0


func _new_try() -> void:
	_pointer = 0.0
	_key = randi() % KEYS.size()
	_green_at = randf_range(PI, TAU - GREEN)


func in_green() -> bool:
	return absf(_pointer - _green_at) <= GREEN / 2


func _answer(pressed: int) -> void:
	if pressed == _key and in_green():
		round_state.shake_off.rpc_id(1)
		_pause = 0.6
	else:
		_pause = 1.0


func _draw() -> void:
	var me := _me()
	if me.is_empty():
		return
	var middle := size / 2
	# Zielpunkt.
	draw_circle(middle, 4, Color(0, 0, 0, 0.5))
	draw_circle(middle, 2.5, Color.WHITE)
	_draw_compass(middle.x)
	# Blut.
	var bar := Rect2(24, size.y - 48, 320, 24)
	draw_rect(bar.grow(3), Color(0.1, 0.05, 0.03, 0.8))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * minf(me.blood / 120.0, 1.0), bar.size.y)),
		Color(0.8, 0.06, 0.08))
	draw_string(get_theme_default_font(), bar.position + Vector2(10, 18), "Blut %d" % ceili(me.blood),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
	# Brut.
	var brood := Rect2(middle.x - 160, 102, 320, 14)
	draw_rect(brood.grow(3), Color(0.1, 0.05, 0.03, 0.8))
	draw_rect(Rect2(brood.position, Vector2(brood.size.x * round_state.state.brood / Round.BROOD_LIFE, 14)),
		Color(0.95, 0.85, 0.6))
	draw_string(get_theme_default_font(), brood.position + Vector2(0, 32), "Brutkammer: %d von %d Eiern" % [Round.EGGS - round_state.eggs_lost(), Round.EGGS],
		HORIZONTAL_ALIGNMENT_CENTER, brood.size.x, 14)
	if me.stuck:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.6, 0, 0, 0.12 + 0.06 * sin(Time.get_ticks_msec() / 90.0)))
	if _minigame_on():
		_draw_circle_game(middle)


func _draw_circle_game(middle: Vector2) -> void:
	var r := 110.0
	draw_circle(middle, r + 16, Color(0, 0, 0, 0.55))
	draw_arc(middle, r, 0, TAU, 64, Color(0.8, 0.8, 0.8), 6)
	# Der gruene Bereich wird heller, sobald es gleich so weit ist.
	var near := clampf(1.0 - (_green_at - GREEN / 2 - _pointer) / 1.2, 0.35, 1.0)
	draw_arc(middle, r, _green_at - GREEN / 2 - PI / 2, _green_at + GREEN / 2 - PI / 2, 24,
		Color(0.2, 1.0, 0.3, near), 20)
	var tip := middle + Vector2.UP.rotated(_pointer) * (r + 12)
	draw_line(middle + Vector2.UP.rotated(_pointer) * 50, tip, Color.WHITE, 6)
	var color := Color(0.3, 1, 0.4) if in_green() else Color.WHITE
	draw_string(get_theme_default_font(), middle + Vector2(-50, 20), KEY_NAMES[_key],
		HORIZONTAL_ALIGNMENT_CENTER, 100, 56, color)
	draw_string(get_theme_default_font(), middle + Vector2(-200, r + 50), "Im grünen Bereich drücken!",
		HORIZONTAL_ALIGNMENT_CENTER, 400, 20)
