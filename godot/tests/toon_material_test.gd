extends SceneTree
## F11 — ToonMaterial wiring regression suite (headless, pure logic).
##
## Run:
##   Godot_v4.8-stable_linux.x86_64 --headless --path godot -s tests/toon_material_test.gd
## Exit code 0 = all passed.
##
## Covers the docs/TOON_WIRING.md contract:
##   * apply() is IDEMPOTENT — repeated application never duplicates the
##     inverted-hull outline child (form swaps / style re-runs are safe);
##   * set_flash / set_dissolve drive body AND outline hull without error;
##   * template materials are cached per palette+form hash (same palette ->
##     the same cached instance, shared Shader resource).

const TOON := preload("res://scripts/render_ext/toon_material.gd")

var _failures: int = 0
var _count: int = 0
var _probes: Array[MeshInstance3D] = []


func _initialize() -> void:
	print("=== toon_material_test ===")
	_test_apply_idempotent()
	_test_flash_dissolve()
	_test_cache()
	for mi in _probes:
		mi.free()  # headless test owns no scene tree; explicit free avoids exit leaks
	print("RESULT: %d/%d passed" % [_count - _failures, _count])
	quit(1 if _failures > 0 else 0)


func _check(name: String, condition: bool) -> void:
	_count += 1
	if condition:
		print("  ok  ", name)
	else:
		_failures += 1
		print("FAIL  ", name)


func _probe_mesh() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	mi.mesh = sphere
	_probes.append(mi)
	return mi


func _palette() -> Dictionary:
	return {
		&"skin": Color(0.96, 0.80, 0.64),
		&"primary": Color(0.36, 0.52, 0.86),
		&"accent": Color(1.0, 0.84, 0.45),
	}


func _test_apply_idempotent() -> void:
	var mi := _probe_mesh()
	var hull_a: MeshInstance3D = TOON.apply(mi, _palette(), {})
	_check("apply returns an outline hull", hull_a != null)
	_check("hull is a child named OutlineHull",
			hull_a != null and hull_a.get_parent() == mi
			and String(hull_a.name) == "OutlineHull")
	var first_count := mi.get_child_count()
	var hull_b: MeshInstance3D = TOON.apply(mi, _palette(), {})
	_check("second apply returns the SAME hull node", hull_b == hull_a)
	_check("no duplicate outline children", mi.get_child_count() == first_count)
	var third: MeshInstance3D = TOON.apply(mi, _palette(), {}, 2.0)
	_check("third apply still idempotent", third == hull_a
			and mi.get_child_count() == first_count)
	_check("width_scale re-tuned on reused hull",
			float(hull_a.material_override.get_shader_parameter("width_scale")) == 2.0)
	_check("hull_of resolves the hull", TOON.hull_of(mi) == hull_a)
	_check("body override is a ShaderMaterial with the toon shader",
			mi.material_override is ShaderMaterial
			and (mi.material_override as ShaderMaterial).shader != null
			and (mi.material_override as ShaderMaterial).shader.resource_path
					== "res://shaders/char/char_toon.gdshader")
	_check("hull shares the body mesh", hull_a.mesh == mi.mesh)

	# Fallback contract: a mesh still gets a readable Standard override when
	# the toon shader cannot resolve (simulated via a bad path is not possible
	# without touching statics, so exercise hull_of null-safety instead).
	_check("hull_of(null) is null-safe", TOON.hull_of(null) == null)
	_check("apply(null) is null-safe", TOON.apply(null, _palette(), {}) == null)


func _test_flash_dissolve() -> void:
	var mi := _probe_mesh()
	TOON.apply(mi, _palette(), {})
	var hull := TOON.hull_of(mi)
	TOON.set_flash(mi, 0.7)
	var body_mat := mi.material_override as ShaderMaterial
	var hull_mat := hull.material_override as ShaderMaterial
	_check("set_flash drives body material",
			float(body_mat.get_shader_parameter("flash_amount")) == 0.7)
	_check("set_flash drives outline hull in sync",
			float(hull_mat.get_shader_parameter("flash_amount")) == 0.7)
	TOON.set_dissolve(mi, 0.4)
	_check("set_dissolve drives body material",
			float(body_mat.get_shader_parameter("dissolve")) == 0.4)
	_check("set_dissolve drives outline hull in sync",
			float(hull_mat.get_shader_parameter("dissolve")) == 0.4)
	TOON.set_flash(mi, 5.0)
	_check("set_flash clamps to 1.0",
			float(body_mat.get_shader_parameter("flash_amount")) == 1.0)
	TOON.set_dissolve(mi, -1.0)
	_check("set_dissolve clamps to 0.0",
			float(body_mat.get_shader_parameter("dissolve")) == 0.0)
	TOON.set_flash(mi, 0.0)
	TOON.set_dissolve(mi, 0.0)
	_check("flash/dissolve clear without error",
			float(body_mat.get_shader_parameter("flash_amount")) == 0.0
			and float(body_mat.get_shader_parameter("dissolve")) == 0.0)
	# Bare ShaderMaterial targets stay supported (per-material driving).
	TOON.set_flash(body_mat, 0.5)
	_check("set_flash accepts a bare ShaderMaterial",
			float(body_mat.get_shader_parameter("flash_amount")) == 0.5)
	TOON.set_flash(body_mat, 0.0)


func _test_cache() -> void:
	var pal := _palette()
	var a: ShaderMaterial = TOON.get_template(pal, {})
	var b: ShaderMaterial = TOON.get_template(pal, {})
	_check("same palette returns the cached material instance", a == b)
	var other := _palette()
	other[&"primary"] = Color(0.1, 0.2, 0.3)
	var c: ShaderMaterial = TOON.get_template(other, {})
	_check("different palette returns a different template", c != a)
	var inst: ShaderMaterial = TOON.instance_for(pal, {})
	_check("instance_for duplicates the template (independent uniforms)",
			inst != a)
	_check("instance shares the cached Shader resource", inst.shader == a.shader)
