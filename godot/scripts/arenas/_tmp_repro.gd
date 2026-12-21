class_name TmpReproA
extends RefCounted
## Temporary bisect probe for static-call resolution (deleted after use).

const ITEMS := ["a", "b"]


static func simple(value: String) -> bool:
	return ITEMS.has(value)


static func matcher(value: String) -> Dictionary:
	match value:
		"a":
			return {"x": 1.0, "nested": {"y": [1, 2, 3]}}
		"b":
			return {"x": 2.0, "nested": {"y": [4, 5, 6]}}
	return {}


static func calls_preload(value: String) -> bool:
	return simple(value)
