extends Node
## World seed and named random streams (autoload "Rng").
##
## Nothing in the game calls randf()/randi() directly. Each system asks for its own stream,
## e.g. Rng.stream("loot", room_id), so a given world seed always builds the same world no
## matter what order systems run in or how many numbers another system draws.

var world_seed: int = 20261130


func set_world_seed(value: int) -> void:
	world_seed = value


## A fresh generator for (world seed, name, salt). Same inputs, same sequence, every time.
func stream(name: String, salt: int = 0) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = mix(world_seed, name.hash(), salt)
	return r


## Deterministic 64-bit integer hash of three values.
static func mix(a: int, b: int, c: int) -> int:
	var h := (a * 0x1E3779B97F4A7C15) ^ b
	h = (h ^ (h >> 31)) * 0x3F58476D1CE4E5B9
	h ^= c * 0x14D049BB133111EB
	h = (h ^ (h >> 29)) * 0x14D049BB133111EB
	return h ^ (h >> 32)
