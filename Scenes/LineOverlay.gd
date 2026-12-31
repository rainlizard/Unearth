extends Control
# Paints over the marked lines of its parent TextEdit

var color = Color(0.6, 0.6, 1.0, 0.2)
var marked = {} setget set_marked # {line number: true}

func _ready():
	call_deferred("place_beneath_scrollbars")
	get_parent().connect("draw", self, "update")


func place_beneath_scrollbars():
	get_parent().move_child(self, 0)


func set_marked(value):
	marked = value
	update()


func is_marked(line):
	return marked.has(line)


func _draw():
	var oTextEdit = get_parent()
	var lineHeight = oTextEdit.get_line_height()
	var stylebox = oTextEdit.get_stylebox("read_only" if oTextEdit.readonly else "normal")
	var top = int(stylebox.get_offset().y / 2) + oTextEdit.get_constant("line_spacing") / 2 - oTextEdit.scroll_vertical * lineHeight # Matches TextEdit's own line drawing
	var firstLine = int(oTextEdit.scroll_vertical)
	for line in range(firstLine, min(firstLine + int(rect_size.y / lineHeight) + 2, oTextEdit.get_line_count())):
		if is_marked(line):
			draw_rect(Rect2(0, top + line * lineHeight, rect_size.x, lineHeight).clip(Rect2(Vector2(), rect_size)), color)
