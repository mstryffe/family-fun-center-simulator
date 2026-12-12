class_name CashChangePanel
extends CenterContainer

## On-screen register drawer. Shows what the customer paid and how much change they
## are owed, and lets the player click bills to count the change back.
## Reads from a CashTransaction; it never owns sale state.
## Fills the screen and centers its panel, so it stays on screen at any size.

## Emitted when the drawer hides because the sale finished.
signal closed

const PANEL_MIN_SIZE: Vector2 = Vector2(460, 0)
const BILL_BUTTON_SIZE: Vector2 = Vector2(92, 52)
const BILL_COLOR: Color = Color(0.32, 0.55, 0.3)
const BILL_HOVER_COLOR: Color = Color(0.4, 0.66, 0.37)
const CHANGE_DUE_FONT_SIZE: int = 30
const TITLE_FONT_SIZE: int = 22
const OK_COLOR: Color = Color(0.6, 1.0, 0.6)
const SHORT_COLOR: Color = Color(1.0, 0.9, 0.5)
const OVER_COLOR: Color = Color(1.0, 0.45, 0.4)
const CONTENT_MARGIN: int = 16

var transaction: CashTransaction
var panel: PanelContainer
var item_label: Label
var paid_label: Label
var change_due_label: Label
var coin_label: Label
var given_label: Label
var status_label: Label
var give_button: Button
var undo_button: Button
var clear_button: Button


func _init() -> void:
	name = "CashChangePanel"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel = PanelContainer.new()
	panel.custom_minimum_size = PANEL_MIN_SIZE
	add_child(panel)
	_build_layout()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel") and transaction != null:
		transaction.cancel()
		get_viewport().set_input_as_handled()


## Show the drawer for a sale. The panel hides itself when the sale finishes.
func open(sale: CashTransaction) -> void:
	_disconnect_transaction()
	transaction = sale
	transaction.change_given_changed.connect(_refresh)
	transaction.completed.connect(close)
	transaction.cancelled.connect(close)
	_refresh()
	visible = true


func close() -> void:
	_disconnect_transaction()
	transaction = null
	if visible:
		visible = false
		closed.emit()


func _disconnect_transaction() -> void:
	if transaction == null:
		return
	if transaction.change_given_changed.is_connected(_refresh):
		transaction.change_given_changed.disconnect(_refresh)
	if transaction.completed.is_connected(close):
		transaction.completed.disconnect(close)
	if transaction.cancelled.is_connected(close):
		transaction.cancelled.disconnect(close)


func _build_layout() -> void:
	var margin := MarginContainer.new()
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, CONTENT_MARGIN)
	panel.add_child(margin)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 8)
	margin.add_child(layout)

	var title := Label.new()
	title.text = "Cash Register - Make Change"
	title.add_theme_font_size_override("font_size", TITLE_FONT_SIZE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(title)

	item_label = Label.new()
	layout.add_child(item_label)
	paid_label = Label.new()
	paid_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(paid_label)

	change_due_label = Label.new()
	change_due_label.add_theme_font_size_override("font_size", CHANGE_DUE_FONT_SIZE)
	change_due_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(change_due_label)
	coin_label = Label.new()
	coin_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	coin_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(coin_label)

	layout.add_child(HSeparator.new())
	var hint := Label.new()
	hint.text = "Click bills to count out the change:"
	layout.add_child(hint)
	var bill_row := HBoxContainer.new()
	bill_row.alignment = BoxContainer.ALIGNMENT_CENTER
	bill_row.add_theme_constant_override("separation", 10)
	layout.add_child(bill_row)
	for bill: int in CashTransaction.BILL_DENOMINATIONS:
		bill_row.add_child(_create_bill_button(bill))

	given_label = Label.new()
	given_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(given_label)
	status_label = Label.new()
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(status_label)

	var action_row := HBoxContainer.new()
	action_row.alignment = BoxContainer.ALIGNMENT_CENTER
	action_row.add_theme_constant_override("separation", 8)
	layout.add_child(action_row)
	undo_button = Button.new()
	undo_button.text = "Undo"
	undo_button.pressed.connect(func() -> void: transaction.remove_last_change_bill())
	action_row.add_child(undo_button)
	clear_button = Button.new()
	clear_button.text = "Clear"
	clear_button.pressed.connect(func() -> void: transaction.clear_change())
	action_row.add_child(clear_button)
	var cancel_button := Button.new()
	cancel_button.text = "Cancel (Esc)"
	cancel_button.pressed.connect(func() -> void: transaction.cancel())
	action_row.add_child(cancel_button)
	give_button = Button.new()
	give_button.text = "Give Change"
	give_button.pressed.connect(func() -> void: transaction.complete())
	action_row.add_child(give_button)


func _create_bill_button(bill: int) -> Button:
	var button := Button.new()
	button.text = "$%d" % bill
	button.custom_minimum_size = BILL_BUTTON_SIZE
	button.add_theme_font_size_override("font_size", 20)
	button.add_theme_stylebox_override("normal", _create_bill_style(BILL_COLOR))
	button.add_theme_stylebox_override("hover", _create_bill_style(BILL_HOVER_COLOR))
	button.add_theme_stylebox_override("pressed", _create_bill_style(BILL_COLOR.darkened(0.2)))
	button.pressed.connect(func() -> void: transaction.add_change_bill(bill))
	return button


func _create_bill_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = color.lightened(0.4)
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	return style


func _refresh() -> void:
	if transaction == null:
		return
	item_label.text = "%s - Total: %s" % [
		transaction.summary,
		CashTransaction.format_cents(transaction.total_cents),
	]
	paid_label.text = "Customer paid: %s  (%s)" % [
		_describe_bills(transaction.tendered_bills),
		CashTransaction.format_cents(transaction.get_tendered_cents()),
	]
	change_due_label.text = "Change due: %s" % CashTransaction.format_cents(
		transaction.get_change_due_cents()
	)
	var coin_cents := transaction.get_coin_change_cents()
	coin_label.visible = coin_cents > 0
	coin_label.text = "Coins (%s) drop automatically - count back $%d in bills." % [
		CashTransaction.format_cents(coin_cents),
		transaction.get_bill_change_due(),
	]
	var given := transaction.get_change_given()
	given_label.text = "Change given: %s = $%d" % [
		_describe_bills(transaction.change_bills),
		given,
	]
	var remaining := transaction.get_change_remaining()
	if remaining == 0:
		status_label.text = "Correct change!" if given > 0 else "No bills needed - exact payment."
		status_label.add_theme_color_override("font_color", OK_COLOR)
	elif remaining > 0:
		status_label.text = "Still owe $%d" % remaining
		status_label.add_theme_color_override("font_color", SHORT_COLOR)
	else:
		status_label.text = "Too much! $%d over" % -remaining
		status_label.add_theme_color_override("font_color", OVER_COLOR)
	give_button.disabled = remaining != 0
	undo_button.disabled = transaction.change_bills.is_empty()
	clear_button.disabled = transaction.change_bills.is_empty()


func _describe_bills(bills: Array[int]) -> String:
	if bills.is_empty():
		return "nothing"
	var parts: PackedStringArray = []
	for bill: int in bills:
		parts.append("$%d" % bill)
	return " + ".join(parts)
