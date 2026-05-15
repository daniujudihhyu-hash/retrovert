# ChatHUD.gd
# Top-of-screen chat / log overlay. Listens on ChatLog and draws the most
# recent messages with sender:text formatting.
# Features:
#   - Always anchored to top edge, full width with margins (adapts to
#     window resize).
#   - Shows at least VISIBLE_LINES (5) recent messages.
#   - Per-kind colour palette for senders and text.
#   - Hide / show toggle (button + `toggle_chat` input action / T key).
#   - Mouse-wheel + Up/Down arrow keys scroll the history.
#   - Player cannot author messages — read-only.
extends Control

const VISIBLE_LINES := 5
const MAX_IN_DOM := 80
# Chat overlay max height in viewport px.  Was 210 — too tall and blocked
# almost the entire top of the play area.  140 keeps 5 lines visible
# while leaving the room clearly readable underneath.

const KIND_COLORS := {
	"info":   Color(0.96, 0.96, 0.96, 1.0),
	"log":    Color(0.78, 0.84, 0.95, 1.0),
	"system": Color(0.85, 0.96, 0.86, 1.0),
	"mod":    Color(0.96, 0.86, 0.55, 1.0),
	"error":  Color(1.00, 0.45, 0.45, 1.0),
	"enemy":  Color(1.00, 0.65, 0.55, 1.0),
	"item":   Color(0.86, 0.70, 1.00, 1.0),
}

const SENDER_COLORS := {
	"info":   Color(0.65, 0.85, 1.00, 1.0),
	"log":    Color(0.55, 0.65, 0.85, 1.0),
	"system": Color(0.55, 0.96, 0.74, 1.0),
	"mod":    Color(1.00, 0.78, 0.30, 1.0),
	"error":  Color(1.00, 0.30, 0.30, 1.0),
	"enemy":  Color(1.00, 0.45, 0.40, 1.0),
	"item":   Color(0.85, 0.55, 1.00, 1.0),
}

var _panel: PanelContainer
var _scroll: ScrollContainer
var _list: VBoxContainer
var _toggle_btn: Button
var _clear_btn: Button
var _title_lbl: Label
var _scroll_pending: bool = false


func _ready() -> void:
	anchor_left = 0.0
	anchor_top = 0.0
	anchor_right = 1.0
	anchor_bottom = 0.0
	offset_left = 8
	offset_right = -8
	offset_top = 8
	offset_bottom = 140
	# We accept pointer events for scrolling but never block input below
	# (we only listen, we don't consume clicks outside the panel).
	mouse_filter = Control.MOUSE_FILTER_PASS

	_panel = PanelContainer.new()
	_panel.anchor_right = 1.0
	_panel.anchor_bottom = 1.0
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_theme_stylebox_override("panel", _make_panel_style())
	add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	_panel.add_child(v)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	v.add_child(header)

	_title_lbl = Label.new()
	_title_lbl.text = "Чат  (T — скрыть/показать)"
	_title_lbl.add_theme_color_override("font_color", Color(0.95, 0.93, 0.78))
	_title_lbl.add_theme_font_size_override("font_size", 14)
	header.add_child(_title_lbl)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(sp)

	_clear_btn = Button.new()
	_clear_btn.text = "очистить"
	_clear_btn.flat = true
	_clear_btn.add_theme_font_size_override("font_size", 11)
	_clear_btn.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	header.add_child(_clear_btn)
	_clear_btn.pressed.connect(func(): ChatLog.clear())

	_toggle_btn = Button.new()
	_toggle_btn.text = "▾"
	_toggle_btn.flat = true
	_toggle_btn.add_theme_font_size_override("font_size", 14)
	_toggle_btn.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))
	header.add_child(_toggle_btn)
	_toggle_btn.pressed.connect(func(): ChatLog.toggle_visible())

	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size = Vector2(0, 90)
	_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_child(_scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 3)
	_scroll.add_child(_list)

	EventBus.chat_message.connect(_on_chat_message)
	EventBus.chat_cleared.connect(_on_chat_cleared)
	EventBus.chat_visibility_changed.connect(_apply_visibility)

	# Replay existing buffer (any messages queued before HUD was created).
	for m in ChatLog.messages:
		_append_line(m["sender"], m["text"], m["kind"], m["sender_id"])
	_apply_visibility(ChatLog.visible)
	_scroll_to_bottom()


func _make_panel_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.06, 0.05, 0.04, 0.82)
	s.border_color = Color(0.42, 0.30, 0.20, 0.90)
	s.set_border_width_all(2)
	s.set_corner_radius_all(8)
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	return s


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_chat"):
		ChatLog.toggle_visible()
		get_viewport().set_input_as_handled()
		return
	# Page chat history with arrow keys when chat is visible.
	if not ChatLog.visible:
		return
	if event.is_action_pressed("chat_scroll_up"):
		_scroll.scroll_vertical = max(0, _scroll.scroll_vertical - 40)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("chat_scroll_down"):
		var bar := _scroll.get_v_scroll_bar()
		var maxv: int = int(bar.max_value) if bar else 0
		_scroll.scroll_vertical = min(maxv, _scroll.scroll_vertical + 40)
		get_viewport().set_input_as_handled()


func _on_chat_message(sender: String, text: String, kind: String,
		sender_id: String) -> void:
	_append_line(sender, text, kind, sender_id)
	_trim_old_lines()
	_scroll_to_bottom()


func _on_chat_cleared() -> void:
	for c in _list.get_children():
		c.queue_free()


func _append_line(sender: String, text: String, kind: String,
		sender_id: String) -> void:
	var line := RichTextLabel.new()
	line.fit_content = true
	line.bbcode_enabled = true
	line.scroll_active = false
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_theme_font_size_override("normal_font_size", 13)
	var sender_col: Color = SENDER_COLORS.get(kind, Color.WHITE)
	var text_col: Color = KIND_COLORS.get(kind, Color.WHITE)
	var sender_hex: String = sender_col.to_html(false)
	var text_hex: String = text_col.to_html(false)
	# When the sender_id is supplied and differs from the visible name we
	# render it as a faded suffix so multiple NPCs with the same name can
	# still be distinguished in the log.
	var sender_disp: String = sender
	if sender_id != "" and sender_id != sender:
		sender_disp = "%s [color=#888888]#%s[/color]" % [sender, sender_id]
	line.text = "[b][color=#%s]%s:[/color][/b] [color=#%s]%s[/color]" % \
		[sender_hex, sender_disp, text_hex, text]
	_list.add_child(line)


func _trim_old_lines() -> void:
	while _list.get_child_count() > MAX_IN_DOM:
		_list.get_child(0).queue_free()


func _scroll_to_bottom() -> void:
	if _scroll_pending:
		return
	_scroll_pending = true
	call_deferred("_do_scroll")


func _do_scroll() -> void:
	_scroll_pending = false
	if _scroll == null:
		return
	var bar: VScrollBar = _scroll.get_v_scroll_bar()
	if bar:
		_scroll.scroll_vertical = int(bar.max_value)


func _apply_visibility(v: bool) -> void:
	# Keep the header (and its toggle button) visible at all times so
	# touch-only players can still reveal the chat after hiding it.
	# Collapsing only hides the scrollable history.
	visible = true
	if _panel:
		_panel.visible = true
	if _scroll:
		_scroll.visible = v
	if _toggle_btn:
		_toggle_btn.text = "▾" if v else "▴"
