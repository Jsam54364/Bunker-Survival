class_name Pack
## Your backpack: a canvas bag you look down into. What fits is what you can lay out on
## its floor side by side (items keep their real footprint, turned if that helps): the
## space you can see is your capacity. Keys and the logbook go in your pockets instead.

const BAG := Vector2(0.62, 0.42)   # metres inside the bag (x across, y front to back)
const GAP := 0.008


static func pocketed(id: String) -> bool:
	var info: Dictionary = Items.DB.get(id, {})
	return info.has("key") or info.get("objective", false)


static func footprint(id: String) -> Vector2:
	var b := KitLibrary.bounds(Items.piece(id))
	return Vector2(maxf(b.size.x, 0.03), maxf(b.size.z, 0.03))


## Lay items out on the bag floor, biggest first, in rows (shelf packing), turning an
## item if it fits better that way. Returns [{id, index, pos: Vector2 (centre), turned}]
## for everything placed, or an empty array if something doesn't fit.
static func layout(items: Array) -> Array:
	var order := range(items.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		var fa := footprint(items[a])
		var fb := footprint(items[b])
		return maxf(fa.x, fa.y) > maxf(fb.x, fb.y))
	var out: Array = []
	var x := 0.0
	var y := 0.0
	var row := 0.0
	for i: int in order:
		var f := footprint(items[i])
		# lie long side across the bag
		var turned := f.y > f.x
		var s := Vector2(f.y, f.x) if turned else f
		if s.x > BAG.x:
			if s.y <= BAG.x and s.x <= BAG.y:
				s = Vector2(s.y, s.x)
				turned = not turned
			else:
				return []
		if x + s.x > BAG.x + 0.0001:
			x = 0.0
			y += row + GAP
			row = 0.0
		if y + s.y > BAG.y + 0.0001:
			return []
		out.append({"id": items[i], "index": i, "pos": Vector2(x + s.x * 0.5, y + s.y * 0.5) - BAG * 0.5, "turned": turned})
		x += s.x + GAP
		row = maxf(row, s.y)
	return out


static func fits(items: Array, id: String) -> bool:
	var trial := items.duplicate()
	trial.append(id)
	return not layout(trial).is_empty()
