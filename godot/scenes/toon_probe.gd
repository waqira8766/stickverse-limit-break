extends Node3D
## Toon wiring probe (F11): builds a sphere + capsule materialised by
## ToonMaterial.apply(), each with an inverted-hull outline child, and checks
## idempotency at runtime. Rendered under xvfb via tools_evidence/capture_frame.sh
## for cel-banding / outline QA; see docs/TOON_WIRING.md.
##
## Run:
##   godot --path godot --resolution 1280x720 --write-movie /tmp/p.avi \
##     --fixed-fps 60 --quit-after 60 res://scenes/toon_probe.tscn

const ToonMaterialScript := preload("res://scripts/render_ext/toon_material.gd")


func _ready() -> void:
	var cam := Camera3D.new()
	cam.position = Vector3(0.0, 1.15, 4.2)
	add_child(cam)
	cam.make_current()

	# Presentation-only key light (the toon shader is art-directed/unshaded,
	# but a sun keeps the fallback Standard path honest too).
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, -18.0, 0.0)
	add_child(sun)

	# Sphere: neutral preview palette, no form.
	var sphere := MeshInstance3D.new()
	sphere.name = "ProbeSphere"
	var sphere_mesh := SphereMesh.new()
	sphere_mesh.radius = 0.7
	sphere_mesh.height = 1.4
	sphere_mesh.radial_segments = 48
	sphere_mesh.rings = 24
	sphere.mesh = sphere_mesh
	sphere.position = Vector3(-1.05, 0.85, 0.0)
	add_child(sphere)
	var palette_a := {
		&"skin": Color(0.96, 0.80, 0.64),
		&"primary": Color(0.36, 0.52, 0.86),
		&"accent": Color(1.0, 0.84, 0.45),
	}
	ToonMaterialScript.apply(sphere, palette_a, {})
	# Idempotency must hold at runtime as well as in the test suite.
	var first_hull := ToonMaterialScript.hull_of(sphere)
	ToonMaterialScript.apply(sphere, palette_a, {})
	var dupe_ok: bool = ToonMaterialScript.hull_of(sphere) == first_hull \
			and first_hull != null
	print("TOON_PROBE idempotent_apply=", dupe_ok)

	# Capsule: fighter palette + an active form (aura rim + emission).
	var capsule := MeshInstance3D.new()
	capsule.name = "ProbeCapsule"
	var capsule_mesh := CapsuleMesh.new()
	capsule_mesh.radius = 0.34
	capsule_mesh.height = 1.5
	capsule.mesh = capsule_mesh
	capsule.position = Vector3(1.05, 0.95, 0.0)
	add_child(capsule)
	var palette_b := {
		&"skin": Color(0.93, 0.74, 0.58),
		&"primary": Color(0.78, 0.22, 0.26),
		&"accent": Color(1.0, 0.84, 0.45),
	}
	var form := {"name": "probe", "aura": "#66ccff", "appearance": {"accent": "#66ccff"}}
	ToonMaterialScript.apply(capsule, palette_b, form, 1.2)

	# Smoke the runtime FX setters so errors surface in the probe log.
	ToonMaterialScript.set_flash(sphere, 0.0)
	ToonMaterialScript.set_dissolve(capsule, 0.0)
