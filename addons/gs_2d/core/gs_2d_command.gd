class_name GS2DCommand
extends GSSim2DCommand

## What a 2D player asked for on one tick.
##
## The 2D counterpart of GameSpice Player Controller's [code]GSFpsCommand[/code], and separate
## from input sampling for the same reason: the simulation must be a pure function of
## these, so a client predicting a move and a server re-running it reach the same
## answer. Nothing in [GS2DMotor] reads a device, a clock or a node.
##
## [b][member aim] is a direction, not a screen position.[/b] A mouse position is
## meaningless on the server — it depends on a window size and a camera zoom the server
## does not have — so the client resolves it to a unit vector before it goes on the
## wire. That is the whole reason a cell-eating game is predictable at all.

const BUTTON_ACTION := 1 << 0
const BUTTON_ALT := 1 << 1
const BUTTON_BOOST := 1 << 2
const BUTTON_SPLIT := 1 << 3
const BUTTON_EJECT := 1 << 4

const BUTTON_USER_0 := 1 << 5
const BUTTON_USER_1 := 1 << 6
const BUTTON_USER_2 := 1 << 7

const BUTTON_BITS := 8

## Movement intent, at most unit length. What a stick or WASD produces.
##
## In a point-and-move game — a cell-eater, a twin-stick — this is unused and [member aim]
## drives movement instead; see [member GS2DTunables.follow_aim].
var move: Vector2 = Vector2.ZERO

## Where the player is pointing, unit length. Zero means "nowhere in particular".
var aim: Vector2 = Vector2.ZERO

## How far the pointer is from the player, in world units, clamped by the sampler.
##
## Needed by a follow-the-cursor game: a cursor a few pixels away should move the blob
## slowly and one across the screen should move it at full speed, and the direction
## alone cannot express that.
var reach: float = 0.0

var buttons: int = 0


## Writes to a [code]GSNetWriter[/code].
##
## [param writer] is [Variant] so this file never mentions a GameSpice Net class name — a
## script that does fails to parse in a project without GameSpice Net installed.
##
## The move and aim vectors go as two quantised components rather than as an angle and
## a magnitude: an angle needs a special case for the zero vector, and "not moving" is
## the most common command in the stream.
func write(writer: Variant, max_reach: float = 1000.0) -> void:
	writer.write_vector2_range(move, -1.0, 1.0, 9)
	writer.write_vector2_range(aim, -1.0, 1.0, 10)
	writer.write_float_range(reach, 0.0, max_reach, 10)
	writer.write_uint(buttons, BUTTON_BITS)


func read(reader: Variant, max_reach: float = 1000.0) -> void:
	move = reader.read_vector2_range(-1.0, 1.0, 9)
	aim = reader.read_vector2_range(-1.0, 1.0, 10)
	reach = reader.read_float_range(0.0, max_reach, 10)
	buttons = reader.read_uint(BUTTON_BITS)


## [method read] as [code]GSNetReader.Field[/code] rows (kind, bits, min, max), then [param after], the game's own: what a command that begins with
## this one returns from [code]_wire_layout[/code], so gs-sim reads it. [param max_reach] is the one [method write] is given.
static func wire_layout(max_reach: float = 1000.0, after := PackedFloat64Array()) -> PackedFloat64Array:
	var rows: PackedFloat64Array = [15, 9, -1, 1, 15, 10, -1, 1, 4, 10, 0, max_reach, 0, BUTTON_BITS, 0, 0]  # perf-lint: allow all once per command script, then cached
	rows.append_array(after)
	return rows


## The property each row of [method wire_layout] sets on a command that keeps this one in [param member], then [param after].
static func wire_names(member: String, after := PackedStringArray()) -> PackedStringArray:
	var names: PackedStringArray = [member + ":move", member + ":aim", member + ":reach", member + ":buttons"]  # perf-lint: allow all once per command script, then cached
	names.append_array(after)
	return names


static func estimated_bits() -> int:
	return 9 * 2 + 10 * 2 + 10 + BUTTON_BITS


static func button_names(mask: int) -> PackedStringArray:
	var names := PackedStringArray()
	var table := {
		BUTTON_ACTION: "action",
		BUTTON_ALT: "alt",
		BUTTON_BOOST: "boost",
		BUTTON_SPLIT: "split",
		BUTTON_EJECT: "eject",
	}
	for bit in table.keys():
		if (mask & int(bit)) != 0:
			names.append(str(table[bit]))
	return names


func describe() -> Dictionary:
	return {
		"move": move,
		"aim": aim,
		"reach": reach,
		"buttons": Array(button_names(buttons)),
	}


func _to_string() -> String:
	return "GS2DCommand(%s, %s)" % [
		move, "+".join(button_names(buttons)) if buttons != 0 else "-"
	]
