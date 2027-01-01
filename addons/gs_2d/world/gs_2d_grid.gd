class_name GS2DGrid
extends RefCounted

## A uniform spatial hash. What makes a world with thousands of entities possible.
##
## [b]The single thing a cell-eating game cannot do without.[/b] Two thousand pellets
## and forty players is 80,000 pair tests per tick done naively, per tick, on the
## server. Bucketed by cell it is a few dozen — and, more importantly, it is a few
## dozen regardless of how big the world gets.
##
## Also what interest management is built on: "everything within a screen of this
## player" is a rectangle query, and sending a client only that is the difference
## between a playable browser game and one that saturates a connection.
##
## Ids are integers a game assigns. The grid never holds an object, so an entity that
## is freed without being removed is a stale id rather than a dangling reference.
##
## The state lives in GameSpice Sim's `GSSimGrid2D`: read a grid through its methods.

## Cell size in world units. Set it to roughly the largest query radius: too small and
## a query walks many cells, too large and each cell holds everything.
var cell_size: float = 128.0:
	set(value):
		cell_size = value
		_sim.set_cell_size(value)  # perf-lint: allow dynamic_call a native class reached by name

## gs-sim's grid, which holds the state. See [method kernel].
var _sim: Object = ClassDB.instantiate(&"GSSimGrid2D")


func _init(p_cell_size: float = 128.0) -> void:
	cell_size = maxf(1.0, p_cell_size)


## The `GSSimGrid2D` that is this grid's state. A game may
## ask it for more than the methods here do, but moves ids only through this class.
func kernel() -> Object:
	return _sim


## Adds or moves an entity.
##
## One method rather than an add and a move: a caller that has to know which it is gets
## it wrong for the entity that was removed and re-added on the same tick, and the
## symptom is an entity in two cells at once.
func place(id: int, position: Vector2, radius: float = 0.0) -> void:
	_sim.place_sized(id, position, radius)  # perf-lint: allow dynamic_call a native class reached by name


func remove(id: int) -> void:
	_sim.remove(id)  # perf-lint: allow dynamic_call a native class reached by name


func has(id: int) -> bool:
	return _sim.has(id)  # perf-lint: allow dynamic_call a native class reached by name


# hot-script: hook asked only for a subclass that overrides it. Per-tick work here: WRITE IT IN RUST.
func position_of(id: int) -> Vector2:
	return _sim.position_of(id)  # perf-lint: allow dynamic_call a native class reached by name


func radius_of(id: int) -> float:
	return _sim.radius_of(id)  # perf-lint: allow dynamic_call a native class reached by name


func size() -> int:
	return _sim.size()  # perf-lint: allow dynamic_call a native class reached by name


func cell_count() -> int:
	return _sim.cell_count()  # perf-lint: allow dynamic_call a native class reached by name


func clear() -> void:
	_sim.clear()  # perf-lint: allow dynamic_call a native class reached by name


## Ids whose position is within [param radius] of [param centre].
##
## Exact, not merely bucketed: the cells are a filter and the distance is then checked,
## so a caller does not have to. [param exclude] is skipped, which is almost always the
## querying entity itself.
# hot-script: hook the native 2D step does this itself; the script is for a game that overrides or calls it directly. Per-tick work here: WRITE IT IN RUST.
func query_circle(
	centre: Vector2,
	radius: float,
	exclude: int = 0
) -> Array[int]:
	return _sim.ids_in_circle(centre, radius, exclude)  # perf-lint: allow dynamic_call a native class reached by name


## Ids whose position is inside [param rect].
##
## The rectangle version is what interest management wants: a client sees a screen, and
## a screen is a rectangle.
func query_rect(rect: Rect2, exclude: int = 0) -> Array[int]:
	return _sim.ids_in_rect(rect, exclude)  # perf-lint: allow dynamic_call a native class reached by name


## Ids whose *circle* overlaps a circle at [param centre].
##
## Distinct from [method query_circle], which tests centres. A blob big enough to
## contain another blob's centre and a blob merely touching it are different questions,
## and eating needs the first while collision needs the second.
##
## The search radius is widened by the largest radius in the grid, because a large
## entity's centre can be outside the query and its edge inside it.
# hot-script: hook the native 2D step does this itself; the script is for a game that overrides or calls it directly. Per-tick work here: WRITE IT IN RUST.
func query_overlapping(
	centre: Vector2,
	radius: float,
	exclude: int = 0
) -> Array[int]:
	return _sim.ids_overlapping(centre, radius, exclude)  # perf-lint: allow dynamic_call a native class reached by name


## Recomputes the largest radius placed. [method place] only ever raises it, so a world whose
## biggest entity has left queries a slightly wider rectangle until this is called.
func recompute_bounds() -> void:
	_sim.recompute_bounds()  # perf-lint: allow dynamic_call a native class reached by name


func ids() -> Array[int]:
	return _sim.ids()  # perf-lint: allow dynamic_call a native class reached by name


func describe() -> Dictionary:
	return {
		"entities": size(),
		"cells": cell_count(),
		"cell_size": cell_size,
		"largest_cell": _sim.largest_cell(),  # perf-lint: allow dynamic_call a native class reached by name
		"largest_radius": _sim.largest_radius(),  # perf-lint: allow dynamic_call a native class reached by name
		"native": true,
	}
