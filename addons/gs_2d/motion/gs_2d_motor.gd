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

## gs-sim's motor. It keeps nothing, so every motor shares one.
static var _sim: Object = ClassDB.instantiate(&"GSSimMotor2D")

var tunables: GS2DTunables = null

## What the entity collides against. Null means nothing does.
var body: GS2DBody = null


static func with_tunables(p_tunables: GS2DTunables) -> GS2DMotor:
	var motor := GS2DMotor.new()
	motor.tunables = p_tunables
	return motor


## Advances every state by one tick under the command at its index, as [method simulate] on each in order would.
##
## For a world that moves many bodies with the same tunables: one call into gs-sim rather than one per body.
# hot-script: hook the native 2D step does this itself; the script is for a game that overrides or calls it directly. Per-tick work here: WRITE IT IN RUST.
func simulate_all(
	states: Array[GS2DState],
	commands: Array[GS2DCommand],
	delta: float,
	tick: int = 0
) -> void:
	_sim.simulate_all(self, states, commands, delta, tick)  # perf-lint: allow dynamic_call a native class reached by name


## Advances [param state] by [param delta] seconds under [param command].
##
## [param delta] is the fixed simulation step, not a frame time. A variable step makes
## the result depend on the frame rate, which two machines do not share.
# hot-script: hook the native 2D step does this itself; the script is for a game that overrides or calls it directly. Per-tick work here: WRITE IT IN RUST.
func simulate(
	state: GS2DState,
	command: GS2DCommand,
	delta: float,
	tick: int = 0
) -> void:
	if state == null or tunables == null:
		return
	_sim.simulate(self, state, command, delta, tick)  # perf-lint: allow dynamic_call a native class reached by name


## Recomputes radius from mass, and applies decay.
##
## Before the move rather than after: speed depends on mass, and a tick that moved at
## last tick's speed and then changed mass is a tick where the two disagree by exactly
## one frame — which is invisible until a client and a server disagree about which side
## of an eat threshold a blob was on.
func _apply_mass(state: GS2DState, delta: float) -> void:
	_sim.apply_mass(self, state, delta)  # perf-lint: allow dynamic_call a native class reached by name


func _speed_limit(state: GS2DState, command: GS2DCommand) -> float:
	return _sim.speed_limit(self, state, command)  # perf-lint: allow dynamic_call a native class reached by name


## The direction the player wants to go, and how hard, from 0 to 1.
##
## In pointer mode the magnitude comes from how far the cursor is, which is what makes
## fine positioning possible; in stick mode it is the stick's own magnitude.
func wish_vector(command: GS2DCommand) -> Vector2:
	return _sim.wish(self, command)  # perf-lint: allow dynamic_call a native class reached by name


# hot-script: hook the native 2D step does this itself; the script is for a game that overrides or calls it directly. Per-tick work here: WRITE IT IN RUST.
func _simulate_topdown(
	state: GS2DState,
	command: GS2DCommand,
	delta: float
) -> void:
	_sim.drive(self, 0, state, command, delta)  # perf-lint: allow dynamic_call a native class reached by name


# hot-script: hook the native 2D step does this itself; the script is for a game that overrides or calls it directly. Per-tick work here: WRITE IT IN RUST.
func _simulate_thrust(
	state: GS2DState,
	command: GS2DCommand,
	delta: float
) -> void:
	_sim.drive(self, 1, state, command, delta)  # perf-lint: allow dynamic_call a native class reached by name


## Blob movement: velocity is set outright, not accelerated toward.
##
## In the cell-eating games a cell is exactly as fast as its mass allows, immediately. Accelerating
## toward that makes a small cell feel sluggish in exactly the situation it is supposed
## to be nimble, and it makes a split feel like a slide.
# hot-script: hook the native 2D step does this itself; the script is for a game that overrides or calls it directly. Per-tick work here: WRITE IT IN RUST.
func _simulate_blob(
	state: GS2DState,
	command: GS2DCommand,
	delta: float
) -> void:
	_sim.drive(self, 2, state, command, delta)  # perf-lint: allow dynamic_call a native class reached by name


func _apply_friction(state: GS2DState, delta: float) -> void:
	_sim.brake(self, state, delta)  # perf-lint: allow dynamic_call a native class reached by name


func _integrate(state: GS2DState, delta: float) -> void:
	_sim.integrate(self, state, delta)  # perf-lint: allow dynamic_call a native class reached by name


# hot-script: hook the native 2D step does this itself; the script is for a game that overrides or calls it directly. Per-tick work here: WRITE IT IN RUST.
func _apply_facing(
	state: GS2DState,
	command: GS2DCommand,
	_delta: float
) -> void:
	_sim.face(self, state, command)  # perf-lint: allow dynamic_call a native class reached by name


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
