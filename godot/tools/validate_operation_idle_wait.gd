extends SceneTree

# Open, Save and Save As finish without `completed`. Anything waiting for the
# editor to be free must still resume, while a result listener keeps `completed`.

const Operation = preload("res://src/editor_operation.gd")
const ArtworkTransfer = preload("res://src/artwork_transfer_controller.gd")

var _operation: Operation
var _bridge = preload("res://src/native_bridge.gd").new()
var _failed := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_operation = Operation.new()
	root.add_child(_operation)
	await _idle_returns_at_once()
	await _silent_finish_resumes_waiters()
	await _result_listener_keeps_completion()
	_bridge.stop()
	_operation.free()
	await process_frame
	if not _failed: print("PROVIDENCE_OPERATION_IDLE_WAIT_OK idle-immediate silent-finish feature-waiter result-first")
	quit(1 if _failed else 0)


func _idle_returns_at_once() -> void:
	var frame := Engine.get_process_frames()
	await _operation.wait_until_idle()
	_check(Engine.get_process_frames() == frame, "An idle operation made its waiter yield")


func _silent_finish_resumes_waiters() -> void:
	var artwork := ArtworkTransfer.new()
	artwork.operations = _operation
	artwork._bridge = _bridge
	var completions: Array = []
	_operation.completed.connect(func(response): completions.append(response))
	_check(_operation.begin(_bridge, "Save"), "The Save operation could not begin")
	var resumed := {"helper": false, "artwork": false}
	var helper_wait := func():
		await _operation.wait_until_idle()
		resumed.helper = true
	var artwork_wait := func():
		resumed.artwork = await artwork._wait_for_read(artwork._generation)
	helper_wait.call()
	artwork_wait.call()
	await process_frame
	_check(not resumed.helper and not resumed.artwork, "A waiter resumed while the operation was still busy")
	_operation.finish({"ok": true}, false, false)
	for _frame in 5:
		if resumed.helper and resumed.artwork: break
		await process_frame
	_check(completions.is_empty(), "A silent finish emitted completed")
	_check(resumed.helper, "The idle wait hung after a finish without completed")
	_check(resumed.artwork, "Artwork reads stayed parked after a finish without completed")
	for connection in _operation.completed.get_connections(): _operation.completed.disconnect(connection.callable)


func _result_listener_keeps_completion() -> void:
	var order: Array = []
	_operation.completed.connect(func(response): order.append("result:%s" % str(response.get("ok"))), CONNECT_ONE_SHOT)
	_check(_operation.begin(_bridge, "Apply"), "The Apply operation could not begin")
	var waiter := func():
		await _operation.wait_until_idle()
		order.append("idle")
	waiter.call()
	_operation.finish({"ok": true})
	for _frame in 5:
		if order.has("idle"): break
		await process_frame
	_check(order == ["result:true", "idle"], "The owner's result did not arrive before idle waiters resumed: %s" % str(order))


func _check(condition: bool, message: String) -> void:
	if condition: return
	_failed = true
	push_error(message)
