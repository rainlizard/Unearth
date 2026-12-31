extends "res://Scenes/LineOverlay.gd"
# Greys out REM lines in its parent TextEdit, whose color regions can't begin with a letter

func _ready():
	color = Color.white
	material = ShaderMaterial.new()
	material.shader = preload("res://Shaders/rem_line.shader")
	material.set_shader_param("background", get_parent().get_color("background_color"))


# Godot only copies the screen for the first SCREEN_TEXTURE reader each frame, so another TextEdit's overlay drawn earlier would leave this one a stale copy
func place_beneath_scrollbars(): # Deferred, so a duplicate of the TextEdit made during _ready doesn't copy the BackBufferCopy
	.place_beneath_scrollbars()
	var screenCopy = BackBufferCopy.new()
	screenCopy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	get_parent().add_child(screenCopy)
	get_parent().move_child(screenCopy, 0)


func is_marked(line):
	return Utils.is_rem_line(get_parent().get_line(line))
