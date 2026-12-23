class_name GS2DMotor
extends RefCounted

## Turns a [GS2DCommand] into a change in a [GS2DState]. The simulation itself.
##
## [b]A pure function of its arguments.[/b] No device, no clock, no node, no
## randomness. Called with the same state, command and delta it produces the same
## result on every machine and on every replay — which is what makes a 2D game
## predictable, and is the same contract GameSpice Player Controller's motor holds.
##
## The mode is on the tunables rather than in three motor classes because a game
## switching feels — a top-down character that boards a ship — should not swap the
## object that owns the state.

# No log channel: a pure function of state, command and delta, run every tick on every
# peer. It has nothing to fail against, and a line from it would be a line per tick.

## Whether motors made from now on run in gs-sim where the library has it. See docs/design.md.
static var use_native := true

const NATIVE_CLASS := &"GSSimMotor2D"
## What the twin replaces, per class. A subclass replacing one keeps the script, logged once.
const HOOKS: PackedStringArray = [
	"simulate", "wish_vector", "_apply_mass", "_speed_limit", "_simulate_topdown", "_simulate_thrust",
	"_simulate_blob", "_apply_friction", "_integrate", "_apply_facing"
]
const BODY_HOOKS: PackedStringArray = [
	"move", "move_through", "reflect", "_clamp_to_bounds", "_bounds_normal"
]
const RULES_HOOKS: PackedStringArray = ["radius_for", "speed_scale", "decay"]
const TUNABLES_HOOKS: PackedStringArray = ["uses_aim"]
const COMMAND_HOOKS: PackedStringArray = ["is_pressed"]

var tunables: GS2DTunables = null

## What the entity collides against. Null means nothing does.
var body: GS2DBody = null

## gs-sim's motor, or null where this one runs in script.
var _kernel: Object = _make_kernel()

## What [member _plain] was answered for.
var _seen_tunables: GS2DTunables = null
var _seen_rules: GS2DMassRules = null
var _seen_body: GS2DBody = null
var _plain := false


static func with_tunables(p_tunables: GS2DTunables) -> GS2DMotor:
	var motor := GS2DMotor.new()
	motor.tunables = p_tunables
	return motor


func _make_kernel() -> Object:
	if not use_native or not ClassDB.class_exists(NATIVE_CLASS):
		return null
	if not ClassDB.class_has_method(NATIVE_CLASS, &"simulate_all"):
		return null
	if GSNativeHooks.overridden(self, GS2DMotor, HOOKS, "GS2DMotor"):
		return null
	return ClassDB.instantiate(NATIVE_CLASS)


## Whether the twin may answer for this motor's tunables, mass rules and body, asked again when one is swapped.
func _is_plain() -> bool:
	var rules := tunables.mass_rules
	if tunables != _seen_tunables or rules != _seen_rules or body != _seen_body:
		_seen_tunables = tunables
		_seen_rules = rules
		_seen_body = body
		_plain = (
			(body == null or body is GS2DBodyFlat)
			and not GSNativeHooks.overridden(tunables, GS2DTunables, TUNABLES_HOOKS, "GS2DTunables")
			and (rules == null or not GSNativeHooks.overridden(
				rules, GS2DMassRules, RULES_HOOKS, "GS2DMassRules"))
			and (body == null or not GSNativeHooks.overridden(
				body, GS2DBodyFlat, BODY_HOOKS, "GS2DBodyFlat"))
		)
	return _plain


static func _is_plain_command(command: GS2DCommand) -> bool:
	return command.get_script() == GS2DCommand or not GSNativeHooks.overridden(
		command, GS2DCommand, COMMAND_HOOKS, "GS2DCommand")


## Advances every state by one tick under the command at its index, as [method simulate] on each in order would.
##
## For a world that moves many bodies with the same tunables: one call into gs-sim rather than one per body.
func simulate_all(
	states: Array[GS2DState],
	commands: Array[GS2DCommand],
	delta: float,
	tick: int = 0
) -> void:
	var count := mini(states.size(), commands.size())
	var done := 0

	if _kernel != null and tunables != null and _is_plain():
		var plain := true
		for command in commands:
			if command != null and not _is_plain_command(command):
				plain = false
				break
		if plain:
			done = _kernel.simulate_all(states, commands, tunables, body, delta, tick)  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed

	for index in range(done, count):
		simulate(states[index], commands[index], delta, tick)


## Advances [param state] by [param delta] seconds under [param command].
##
## [param delta] is the fixed simulation step, not a frame time. A variable step makes
## the result depend on the frame rate, which two machines do not share.
func simulate(
	state: GS2DState,
	command: GS2DCommand,
	delta: float,
	tick: int = 0
) -> void:
	if state == null or not state.active or tunables == null:
		return

	if command == null:
		command = GS2DCommand.new()

	if (
		_kernel != null
		and _is_plain()
		and _is_plain_command(command)
		and _kernel.simulate(state, command, tunables, body, delta, tick)  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
	):
		return

	state.tick = tick

	_apply_mass(state, delta)

	# An administrator's freeze: no move, no turn, no boost spent. After the mass, because
	# decay is the round's rule rather than movement and a frozen blob still shrinks.
	# The state carries it (see GS2DAdminModifiers), so a predicting client stops on the
	# same tick the server did rather than walking on until a snapshot drags it back.
	if GS2DAdminModifiers.bits_frozen(state.admin):
		state.velocity = Vector2.ZERO
		return

	match tunables.mode:
		GS2DTunables.Mode.THRUST:
			_simulate_thrust(state, command, delta)
		GS2DTunables.Mode.BLOB:
			_simulate_blob(state, command, delta)
		_:
			_simulate_topdown(state, command, delta)

	_integrate(state, delta)
	_apply_facing(state, command, delta)


## Recomputes radius from mass, and applies decay.
##
## Before the move rather than after: speed depends on mass, and a tick that moved at
## last tick's speed and then changed mass is a tick where the two disagree by exactly
## one frame — which is invisible until a client and a server disagree about which side
## of an eat threshold a blob was on.
func _apply_mass(state: GS2DState, delta: float) -> void:
	var rules := tunables.mass_rules

	if rules == null:
		return

	state.mass = rules.decay(state.mass, delta)
	state.radius = rules.radius_for(state.mass)


func _speed_limit(state: GS2DState, command: GS2DCommand) -> float:
	var limit := tunables.max_speed

	if tunables.mass_rules != null:
		limit *= tunables.mass_rules.speed_scale(state.mass)

	if command.is_pressed(GS2DCommand.BUTTON_BOOST):
		limit *= tunables.boost_multiplier

	return limit * GS2DAdminModifiers.bits_speed(state.admin)


## The direction the player wants to go, and how hard, from 0 to 1.
##
## In pointer mode the magnitude comes from how far the cursor is, which is what makes
## fine positioning possible; in stick mode it is the stick's own magnitude.
func wish_vector(command: GS2DCommand) -> Vector2:
	if not tunables.uses_aim():
		return command.move.limit_length(1.0)

	if command.aim == Vector2.ZERO:
		return Vector2.ZERO

	if command.reach <= tunables.dead_reach:
		return Vector2.ZERO

	var strength := clampf(
		(command.reach - tunables.dead_reach)
			/ maxf(0.001, tunables.full_speed_reach - tunables.dead_reach),
		0.0,
		1.0
	)

	return command.aim.normalized() * strength


func _simulate_topdown(
	state: GS2DState,
	command: GS2DCommand,
	delta: float
) -> void:
	var wish := wish_vector(command)
	var limit := _speed_limit(state, command)

	if wish == Vector2.ZERO:
		_apply_friction(state, delta)
		return

	var target := wish * limit
	var difference := target - state.velocity

	# Turn authority: accelerating across the current velocity costs more than
	# accelerating along it. Below 1 this is what makes momentum readable.
	# An admin's speed step scales the acceleration with the top speed, so a player on 2x
	# reaches the new top speed in the same time they reached the old one; scaling only the
	# top speed makes a fast player feel like one who is sliding.
	var rate := tunables.acceleration * GS2DAdminModifiers.bits_speed(state.admin)

	if tunables.turn_authority < 1.0 and state.velocity.length_squared() > 0.001:
		var alignment := state.velocity.normalized().dot(wish.normalized())
		rate *= lerpf(tunables.turn_authority, 1.0, clampf(alignment, 0.0, 1.0))

	var step := rate * delta

	if difference.length() <= step:
		state.velocity = target
	else:
		state.velocity += difference.normalized() * step

	state.velocity = state.velocity.limit_length(limit)


func _simulate_thrust(
	state: GS2DState,
	command: GS2DCommand,
	delta: float
) -> void:
	# Turning is separate from thrusting, which is the whole feel of the mode.
	if tunables.uses_aim() and command.aim != Vector2.ZERO:
		var wanted := command.aim.angle()
		var difference := wrapf(wanted - state.facing, -PI, PI)
		var step := tunables.turn_rate * delta
		state.facing += clampf(difference, -step, step)
	else:
		state.facing += command.move.x * tunables.turn_rate * delta

	state.facing = wrapf(state.facing, -PI, PI)

	var throttle := maxf(0.0, command.move.y)

	if command.is_pressed(GS2DCommand.BUTTON_ACTION):
		throttle = 1.0

	if throttle > 0.0:
		state.velocity += Vector2.from_angle(state.facing) \
			* tunables.acceleration * GS2DAdminModifiers.bits_speed(state.admin) \
			* throttle * delta
	else:
		_apply_friction(state, delta)

	state.velocity = state.velocity.limit_length(_speed_limit(state, command))


## Blob movement: velocity is set outright, not accelerated toward.
##
## In the cell-eating games a cell is exactly as fast as its mass allows, immediately. Accelerating
## toward that makes a small cell feel sluggish in exactly the situation it is supposed
## to be nimble, and it makes a split feel like a slide.
func _simulate_blob(
	state: GS2DState,
	command: GS2DCommand,
	delta: float
) -> void:
	var wish := wish_vector(command)
	var limit := _speed_limit(state, command)

	if wish == Vector2.ZERO:
		_apply_friction(state, delta)
		return

	state.velocity = wish * limit

	if (
		command.is_pressed(GS2DCommand.BUTTON_BOOST)
		and tunables.boost_mass_cost > 0.0
		and tunables.mass_rules != null
	):
		state.mass = maxf(1.0, state.mass - tunables.boost_mass_cost * delta)
		state.radius = tunables.mass_rules.radius_for(state.mass)


func _apply_friction(state: GS2DState, delta: float) -> void:
	var speed := state.velocity.length()

	if speed <= 0.0001:
		state.velocity = Vector2.ZERO
		return

	var drop := tunables.friction * delta

	if drop >= speed:
		state.velocity = Vector2.ZERO
	else:
		state.velocity = state.velocity * ((speed - drop) / speed)


func _integrate(state: GS2DState, delta: float) -> void:
	var motion := state.velocity * delta

	if motion == Vector2.ZERO:
		return

	if body == null:
		state.position += motion
		return

	# An administrator's noclip: through everything solid, but not out of the world. See
	# GS2DAdminModifiers for why the bounds stay.
	if GS2DAdminModifiers.bits_noclip(state.admin):
		state.position = body.move_through(state.position, motion, state.radius)
		return

	var hit := body.move(state.position, motion, state.radius)
	state.position = hit.position

	if not hit.blocked:
		return

	if body is GS2DBodyFlat:
		var flat := body as GS2DBodyFlat
		flat.bounce = tunables.bounce_off_walls
		flat.restitution = tunables.restitution
		state.velocity = flat.reflect(state.velocity, hit)
	elif hit.normal != Vector2.ZERO:
		state.velocity = (
			state.velocity.bounce(hit.normal) * tunables.restitution
			if tunables.bounce_off_walls
			else state.velocity.slide(hit.normal)
		)


func _apply_facing(
	state: GS2DState,
	command: GS2DCommand,
	_delta: float
) -> void:
	if tunables.mode == GS2DTunables.Mode.THRUST:
		return

	if tunables.uses_aim() and command.aim != Vector2.ZERO:
		state.facing = command.aim.angle()
		return

	if not tunables.face_velocity:
		return

	# Below the threshold the facing is left alone, so an entity coming to a stop does
	# not spin as its velocity crosses zero.
	if state.velocity.length() >= tunables.face_min_speed:
		state.facing = state.velocity.angle()


## Applies a one-off impulse. What a split, a knockback or an explosion does.
##
## Deterministic, and takes no time: called on the same tick with the same arguments on
## two machines it produces the same velocity.
func impulse(state: GS2DState, direction: Vector2, strength: float) -> void:
	if state == null or direction == Vector2.ZERO:
		return

	state.velocity += direction.normalized() * strength


func describe() -> Dictionary:
	return {
		"tunables": tunables.describe() if tunables != null else null,
		"body": body.describe() if body != null else null,
	}
