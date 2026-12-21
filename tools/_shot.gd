extends SceneTree
## Dev-only capture: loads a scene, waits, hides UI layers optionally, saves PNG.
func _initialize():
	var args := OS.get_cmdline_user_args()
	var scene_path: String = args[0] if args.size() > 0 else "res://scenes/main scenes/game.tscn"
	var wait: int = int(args[1]) if args.size() > 1 else 240
	var out: String = args[2] if args.size() > 2 else "/tmp/shots/s.png"
	var hide_ui := args.size() > 3 and args[3] == "noui"
	change_scene_to_file(scene_path)
	for i in wait:
		await process_frame
	if hide_ui:
		for n in root.get_children():
			_hide_layers(n)
		var cs = current_scene
		if cs and cs.get("build_camera"):
			var p = cs.player
			var cam: Camera2D = p.get_node_or_null("Camera2D") if p else null
			if cam: cam.enabled = true; cam.make_current(); cam.zoom = Vector2(0.55, 0.55)
		for i in 10:
			await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out)
	quit()
func _hide_layers(n: Node):
	if n is CanvasLayer and n.layer >= 20: n.visible = false
	for c in n.get_children(): _hide_layers(c)
