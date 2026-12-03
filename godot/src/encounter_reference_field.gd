class_name ProvidenceEncounterReferenceField
extends HBoxContainer

signal choose_requested(field: ProvidenceEncounterReferenceField)
signal open_requested(field: ProvidenceEncounterReferenceField)
signal preview_requested(field: ProvidenceEncounterReferenceField)
signal value_requested(field: ProvidenceEncounterReferenceField, next: int)

@export var target_kind := "message"
@export var field_key := ""
@export var author_label := ""
@export var none_value := 0
## The row's label already names the kind, so a missing target reads "12 · missing".
@export var row_names_kind := false
## The wait checkbox's text; empty where a column heading already says Wait.
@export var behavior_label := "Wait"
var value := 0
var target: Dictionary = {}


func _ready() -> void:
	if target_kind == "sound": $Choose.custom_minimum_size.x = 64
	$Choose.pressed.connect(func(): choose_requested.emit(self))
	$Open.pressed.connect(func():
		if target_kind == "sound": preview_requested.emit(self)
		else: open_requested.emit(self))
	set_value(value)
	$Behavior.toggled.connect(func(wait): value_requested.emit(self, -absi(value) if wait == (target_kind == "sound") else absi(value)))


func set_value(next: int, resolved: Dictionary = {}) -> void:
	value = next
	target = resolved.duplicate(true)
	var empty := value == none_value
	var label := str(target.get("detail", target.get("label", ""))) if target_kind == "message" else str(target.get("label", ""))
	# Extra Action Points have no names; their step count tells them apart.
	if target_kind == "extra-action-point" and target.has("detail"):
		var steps := str(target.detail).to_int()
		label = "no steps yet" if steps == 0 else "%d step%s" % [steps, "" if steps == 1 else "s"]
	label = label.replace("\n", " ").strip_edges()
	var missing := not empty and target.is_empty()
	$Choose.text = "None · Find…" if empty else ("%d · %s" % [absi(value), label] if not label.is_empty() else "%d" % absi(value))
	if missing: $Choose.text = ("%d" % absi(value) if row_names_kind else "%s %d" % [short_noun(), absi(value)]) + " · missing"
	if missing: $Choose.add_theme_color_override("font_color", Color("f09a82"))
	else: $Choose.remove_theme_color_override("font_color")
	$Choose.clip_text = true
	$Choose.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	$Choose.tooltip_text = missing_text() if missing else str(target.preview) if target.get("preview") != null else str(target.get("detail", label))
	$Open.text = "▶" if target_kind == "sound" else "↗"
	$Open.disabled = empty or target.is_empty()
	$Open.tooltip_text = "Choose a resolvable target first." if $Open.disabled else ("Audition sound" if target_kind == "sound" else "Open exact reference")
	# The Wait slot stays when empty so Rogue columns never shift between rows.
	$Behavior.visible = supports_sign()
	$Behavior.disabled = empty
	$Behavior.set_pressed_no_signal(waits() and not empty)
	$Behavior.text = behavior_label
	$Behavior.tooltip_text = "Wait for the sound to finish" if target_kind == "sound" else "Wait for a key after the message"
	$Choose.tooltip_text += "\n" + ("Waits" if waits() else "Does not wait") if supports_sign() else ""


## A stored reference whose record the project does not have.
func missing() -> bool: return value != none_value and target.is_empty()
func noun() -> String: return target_kind.replace("-", " ").capitalize()
func short_noun() -> String: return "EAP" if target_kind == "extra-action-point" else noun()
## "Extra Action Point 0 is missing": the tooltip's and footer's wording.
func missing_text() -> String: return "%s %d is missing" % [noun(), resolved_value()]
func supports_sign() -> bool: return target_kind in ["message", "sound"]
## Classic marks a sound that is waited for, but a message that is not, with a negative id.
func waits() -> bool: return (value < 0) == (target_kind == "sound")
func selected_value(next: int) -> int: return -absi(next) if supports_sign() and value < 0 and next > 0 else next
func resolved_value() -> int: return absi(value) if supports_sign() else value


func identity() -> String: return str(target.get("identity", ""))
