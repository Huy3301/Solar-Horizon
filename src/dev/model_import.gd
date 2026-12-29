@tool
extends EditorScenePostImport
## Runs when Godot imports a model. The game paints every model itself, so the materials that come with
## the files would only be loaded and compiled for nothing.

func _post_import(scene: Node) -> Object:
	for n: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		for s in n.mesh.get_surface_count():
			n.mesh.surface_set_material(s, null)
	return scene
