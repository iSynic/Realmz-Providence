extends ConfirmationDialog
## Asks before Undo or Redo reverts a step another client or an earlier
## session made. Cancel holds focus, so Enter and Escape both keep the project.

signal answered(confirmed: bool)

const StepText = preload("res://src/history_step_text.gd")


func _ready() -> void:
	name = "HistoryConfirmationDialog"
	title = "Confirm Undo/Redo"
	cancel_button_text = "Cancel"
	dialog_autowrap = true
	min_size = Vector2i(460, 0)
	confirmed.connect(func(): answered.emit(true))
	canceled.connect(func(): answered.emit(false))


func ask(direction: String, step: Dictionary) -> bool:
	dialog_text = StepText.question(direction, step) + "\n\nCancel keeps the project as it is."
	ok_button_text = direction.capitalize()
	popup_centered()
	get_cancel_button().grab_focus()
	return await answered
