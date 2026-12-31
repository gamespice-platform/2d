@tool
class_name GS2DSampler
extends GSSim2DSamplerNode

## Turns devices into a [GS2DCommand]. The only place GameSpice 2D reads input.
##
## [b]Sampling is separate from simulating on purpose.[/b] The motor never reads a
## device, so a bot, a demo playback and a replayed network command all drive the same
## code as a player. Subclass this — or ignore it entirely and build a
## [GS2DCommand] yourself — and everything downstream is unchanged.
##
## The pointer is resolved to a **direction and a distance in world units** here rather
## than being sent as a screen position, because a screen position is meaningless on a
## server that has no window and no camera.

const CHANNEL := "dot2d.input"

@export_group("Actions")

@export var move_left: StringName = &"move_left"
@export var move_right: StringName = &"move_right"
@export var move_up: StringName = &"move_up"
@export var move_down: StringName = &"move_down"

@export var action_button: StringName = &"action"
@export var alt_button: StringName = &"alt_action"
@export var boost_button: StringName = &"boost"
@export var split_button: StringName = &"split"
@export var eject_button: StringName = &"eject"

@export_group("Pointer")

## Aim at the mouse. Off, aim comes from the movement stick.
@export var use_pointer: bool = true

## What the pointer distance is measured from. Usually the entity being controlled.
@export var origin_ref: GSNodeRef = null

## Largest pointer distance reported, in world units. Also the wire's range.
@export_range(1.0, 5000.0, 1.0) var max_reach: float = 1000.0

@export_group("Touch")

## Treat a drag as a pointer. What a phone needs, and the only device-specific branch
## in the class.
@export var touch_as_pointer: bool = true

@export_group("Safety")

## Ignore input entirely. Set while a menu is open, or while dead.
@export var suspended: bool = false

## Register the movement actions in [InputMap] if they are missing.
##
## Convenient for a prototype and wrong for a shipped game, where the actions are the
## project's. It only ever adds; it never rebinds one that exists.
@export var register_default_actions: bool = false

var _origin: Node2D = null
var _touch_position: Vector2 = Vector2.ZERO
var _touching: bool = false


func _ready() -> void:
	if Engine.is_editor_hint():
		return

	if register_default_actions:
		_register_defaults()

	if origin_ref != null:
		_origin = origin_ref.resolve_or_null(self, CHANNEL) as Node2D

	if _origin == null:
		_origin = get_parent() as Node2D
	if _origin == null and use_pointer:
		GSLog.debug(CHANNEL, "no Node2D origin; aim falls back to the movement direction")


func _register_defaults() -> void:
	var table := {
		move_left: KEY_A,
		move_right: KEY_D,
		move_up: KEY_W,
		move_down: KEY_S,
		split_button: KEY_SPACE,
		eject_button: KEY_W,
		boost_button: KEY_SHIFT,
	}

	for action in table.keys():
		if InputMap.has_action(action):
			continue

		InputMap.add_action(action)
		var event := InputEventKey.new()
		event.physical_keycode = int(table[action])
		InputMap.action_add_event(action, event)


## Produces the command for this tick.
##
## Called by [GS2DController] in [constant GS2DController.Drive.LOCAL]. Safe to call
## outside the tree — it returns an empty command rather than failing, which is what a
## headless test wants.
func sample(_delta: float = 0.0) -> GS2DCommand:
	return read_devices() as GS2DCommand


func describe() -> Dictionary:
	return {
		"suspended": suspended,
		"pointer": use_pointer,
		"touching": _touching,
		"origin": _origin.name if _origin != null else "<none>",
	}
