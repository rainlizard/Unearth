extends WindowDialog
# The left pane shows the lines saved with the map. The right pane edits the full config.

onready var oGame = Nodelist.list["oGame"]
onready var oMenu = Nodelist.list["oMenu"]
onready var oMessage = Nodelist.list["oMessage"]
onready var oEditor = Nodelist.list["oEditor"]
onready var oCurrentMap = Nodelist.list["oCurrentMap"]
onready var oScriptTextEdit = Nodelist.list["oScriptTextEdit"]
onready var oConfigFileManager = Nodelist.list["oConfigFileManager"]
onready var oCfgFileList = Nodelist.list["oCfgFileList"]
onready var oCfgFullText = Nodelist.list["oCfgFullText"]
onready var oCfgFullMarks = Nodelist.list["oCfgFullMarks"]
onready var oCfgMinimalLink = Nodelist.list["oCfgMinimalLink"]
onready var oCfgMinimalText = Nodelist.list["oCfgMinimalText"]
onready var oCfgResetList = Nodelist.list["oCfgResetList"]
onready var oCfgMinimalTimer = Nodelist.list["oCfgMinimalTimer"]

const REVERT_BUTTON = preload("res://Class/GenericRevertButton.tscn")
const COLOR_NORMAL = Color8(145, 142, 169)
const COLOR_COMMENT = Color8(105, 102, 121) # COLOR_NORMAL greyed out like the script editor's REM lines
const COLOR_MODIFIED = Color.white
const COLOR_MODIFIED_ROW = Color8(18, 17, 35) # Added to the background, which brightens it by 1.4, 1.4, 1.7 like other modified panels

var files = {} # {name: {LOAD_CFG_FXDATA: path, LOAD_CFG_CAMPAIGN: path, LOAD_CFG_CURRENT_MAP: path}}, each loaded over the previous. "" for those that don't exist.
var edits = {} # Full text before and after editing, plus the exact override when edited in the minimal pane
var currentFile = "rules.cfg"
var currentIndex = -1
var loadedText = ""
var loadedMinimal = ""
var minimalText = ""
var inherited # What the currently shown file gets from the game and the campaign
var sources = [] # The full config line for each minimal line
var accepted = PoolStringArray()
var defaults
var resetLines = {}


func _ready():
	connect("about_to_show", self, "refresh")
	oCfgFileList.connect("item_selected", self, "_on_CfgFileList_item_selected")
	oCfgFileList.connect("gui_input", self, "_on_CfgFileList_gui_input")
	oCfgFullText.connect("text_changed", self, "_on_CfgFullText_text_changed")
	oCfgFullText.connect("cursor_changed", self, "update_actions")
	oCfgResetList.connect("pressed", self, "reset_section")
	Nodelist.list["oCfgHelpButton"].connect("pressed", self, "_on_CfgHelpButton_pressed")
	oCfgMinimalText.connect("gui_input", self, "_on_CfgMinimalText_gui_input")
	oCfgMinimalText.connect("text_changed", self, "_on_CfgMinimalText_text_changed")
	oCfgMinimalText.connect("focus_entered", self, "_on_CfgMinimalText_focus_entered")
	oCfgMinimalTimer.connect("timeout", self, "update_minimal")
	oCfgMinimalLink.connect("pressed", self, "_on_link_pressed")
	for textEdit in [oCfgFullText, oCfgMinimalText]:
		textEdit.add_color_override("background_color", oScriptTextEdit.get_color("background_color"))
		for color in ["font_color", "font_color_readonly", "number_color"]:
			textEdit.add_color_override(color, oScriptTextEdit.get_color("function_color"))
		textEdit.connect("draw", self, "draw_values", [textEdit])
	oCfgFullMarks.color = COLOR_MODIFIED_ROW
	oCfgFullMarks.material = CanvasItemMaterial.new()
	oCfgFullMarks.material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD


func set_comment_mark(mark):
	for textEdit in [oCfgFullText, oCfgMinimalText]:
		textEdit.clear_colors()
		textEdit.add_color_region("=", "", Color.transparent, true)
		textEdit.add_color_region(mark, "", COLOR_COMMENT, true)
		textEdit.add_color_region("[", "]", oScriptTextEdit.get_color("font_color"))


# Godot 3 can't start a comment inside a value region, so draw values using TextEdit's glyph positions.
func draw_values(textEdit):
	var font = textEdit.get_font("font")
	var baseline = font.get_ascent() + int((textEdit.get_line_height() - font.get_height()) / 2)
	var first = int(textEdit.scroll_vertical)
	var end = min(textEdit.get_line_count(), first + textEdit.get_visible_rows() + 2)
	var buttons = 0
	for line in range(first, end):
		var row = textEdit.get_line(line)
		if textEdit == oCfgFullText and resetLines.has(line):
			show_reset_button(buttons, line, cover_line_number(textEdit, line))
			buttons += 1
		elif textEdit == oCfgMinimalText and line < sources.size() and sources[line] == -1 and row.strip_edges() != "":
			var gutter = cover_line_number(textEdit, line)
			var x = int((gutter.size.x - font.get_string_size("!").x) / 2)
			textEdit.draw_char(font, gutter.position + Vector2(x, baseline), "!", "", Color.orange)
		var equals = row.find("=")
		var comment = row.find(inherited.commentMark)
		if equals < 0 or (comment >= 0 and comment < equals) or row.strip_edges().begins_with("["):
			continue
		var color = oScriptTextEdit.get_color("symbol_color")
		for column in range(equals, row.length()):
			if column == equals + 1:
				color = oScriptTextEdit.get_color("number_color")
			if column == comment:
				color = COLOR_COMMENT
			if row[column] <= " ":
				continue
			var rect = textEdit.get_rect_at_line_column(line, column)
			if rect.position.x >= 0:
				textEdit.draw_char(font, rect.position + Vector2(0, baseline), row[column], "", color)

	if textEdit == oCfgFullText:
		for i in range(buttons, oCfgFullMarks.get_child_count()):
			oCfgFullMarks.get_child(i).hide()


func cover_line_number(textEdit, line):
	var height = textEdit.get_line_height()
	var width = str(textEdit.get_line_count()).length() * textEdit.get_font("font").get_string_size("0").x
	var gutter = Rect2(0, (line - textEdit.scroll_vertical) * height, width, height)
	textEdit.draw_rect(gutter, textEdit.get_color("background_color"))
	return gutter


# Reuse one button per visible override as the editor scrolls.
func show_reset_button(index, line, gutter):
	if index == oCfgFullMarks.get_child_count():
		var button = REVERT_BUTTON.instance()
		button.rect_min_size = Vector2.ZERO
		button.connect("pressed", self, "_on_revert_pressed", [button])
		oCfgFullMarks.add_child(button)
	var revert = oCfgFullMarks.get_child(index)
	var size = min(gutter.size.y, gutter.size.x + 4)
	revert.rect_size = Vector2(size, size)
	revert.rect_position = gutter.position + ((gutter.size - revert.rect_size) / 2).floor()
	revert.rect_position.x = max(0, revert.rect_position.x)
	revert.set_meta("line", line)
	revert.show()


func _on_revert_pressed(button):
	reset_line(button.get_meta("line"))


func reset_section():
	reset_line(oCfgFullText.cursor_get_line(), true)


func _notification(what):
	if what == NOTIFICATION_WM_FOCUS_IN and visible:
		if files.has(currentFile) and not edits.has(currentFile):
			show_file(currentFile)


func start(mapPath): # A map was opened
	edits.clear()
	oCfgMinimalTimer.stop()
	files = find_files(mapPath)
	if visible:
		refresh()


func find_files(mapPath):
	var found = {}
	var root = oGame.GAME_DIRECTORY
	var common = oConfigFileManager.current_mappack_cfg_data.get("common", {})
	var configs = common.get("CONFIGS_LOCATION", "")
	var creatures = common.get("CREATURES_LOCATION", "")
	var folders = [ # [Layer, folder, filename prefix, whether it can add files]
		[oConfigFileManager.LOAD_CFG_FXDATA, oGame.DK_FXDATA_DIRECTORY, "", true],
		[oConfigFileManager.LOAD_CFG_FXDATA, root.plus_file("creatrs"), "", true],
		[oConfigFileManager.LOAD_CFG_CAMPAIGN, root.plus_file(configs) if configs != "" else "", "", false],
		[oConfigFileManager.LOAD_CFG_CAMPAIGN, root.plus_file(creatures) if creatures != "" else "", "", true],
		[oConfigFileManager.LOAD_CFG_CURRENT_MAP, mapPath.get_base_dir(), mapPath.get_file().get_basename().to_lower() + ".", true],
	]
	for extension in ["cfg", "toml"]:
		for folder in folders:
			if folder[1] == "" or Directory.new().dir_exists(folder[1]) == false:
				continue
			var paths = Utils.get_filetype_in_directory(folder[1], extension)
			paths.sort()
			for path in paths:
				var fileName = path.get_file().to_lower()
				if fileName.begins_with(folder[2]) == false:
					continue
				fileName = fileName.substr(folder[2].length())
				if found.has(fileName) == false:
					if folder[3] == false:
						continue
					found[fileName] = no_layers()
				found[fileName][folder[0]] = path
	return found


func no_layers():
	return {oConfigFileManager.LOAD_CFG_FXDATA: "", oConfigFileManager.LOAD_CFG_CAMPAIGN: "", oConfigFileManager.LOAD_CFG_CURRENT_MAP: ""}


func is_cfg(fileName):
	return fileName.get_extension() == "cfg"


# A campaign's file is edited in place, unless the map has its own
func get_saved_layer(layers):
	if layers[oConfigFileManager.LOAD_CFG_CURRENT_MAP] == "" and layers[oConfigFileManager.LOAD_CFG_CAMPAIGN] != "":
		return oConfigFileManager.LOAD_CFG_CAMPAIGN
	return oConfigFileManager.LOAD_CFG_CURRENT_MAP


func read(path):
	var file = File.new()
	if path == "" or file.open(path, File.READ) != OK:
		return ""
	return file.get_as_text()


# Loads the layers over each other, stopping before the given one
func merge(fileName, layers, stopLayer = -1):
	var merged = CfgText.new("", fileName)
	for layer in layers:
		if layer == stopLayer:
			break
		merged = load_layer(merged, read(layers[layer]))
	return merged


func load_layer(base, text):
	if text == "":
		return base
	var over = CfgText.new(text, base.fileName)
	return over if base.text.strip_edges() == "" else CfgText.new(base.apply(over), base.fileName)


func get_text(fileName):
	if edits.has(fileName):
		return edits[fileName].text
	return merge(fileName, files.get(fileName, no_layers())).text


# What to write to the given layer so that it has the edits. The layers can have changed since, by the Slabset window or by saving into another campaign.
func get_minimal_text(fileName, layers, savedLayer):
	var edit = edits[fileName]
	var merged = merge(fileName, layers)
	if edit.has("minimal") and (edit.minimal == "" or (merged.text == edit.loaded and savedLayer == get_saved_layer(layers))):
		return edit.minimal
	return CfgText.new(rebase_text(edit, merged), fileName).diff(merge(fileName, layers, savedLayer)).text


# The edited text, including what changed in the files since they were loaded
func rebase_text(edit, merged):
	if merged.text == "" or merged.text == edit.loaded:
		return edit.text
	var fileName = merged.fileName
	var changes = CfgText.new(edit.text, fileName).diff(CfgText.new(edit.loaded, fileName))
	return merged.apply(CfgText.new(changes.text, fileName))


func refresh():
	for textEdit in [oCfgFullText, oCfgMinimalText]:
		textEdit.add_font_override("font", oScriptTextEdit.get_font("font"))
	var names = []
	var creatures = []
	for fileName in files:
		var basePath = files[fileName][oConfigFileManager.LOAD_CFG_FXDATA]
		if basePath.get_base_dir().get_file() == "creatrs":
			creatures.append(fileName)
		else:
			names.append(fileName)
	if not names.empty() and not creatures.empty():
		names.append("")
	names.append_array(creatures)
	while oCfgFileList.get_item_count() > names.size(): # Reusing the items keeps the list's scroll
		oCfgFileList.remove_item(names.size())
	for index in names.size():
		var fileName = names[index]
		var label = fileName.get_basename().capitalize() if fileName != "" else " "
		if index == oCfgFileList.get_item_count():
			oCfgFileList.add_item(label)
		else:
			oCfgFileList.set_item_text(index, label)
		oCfgFileList.set_item_metadata(index, fileName)
		oCfgFileList.set_item_selectable(index, fileName != "")
		if fileName == "":
			oCfgFileList.set_item_tooltip(index, "")
			continue
		var tooltip = PoolStringArray()
		for path in files[fileName].values():
			if path != "":
				tooltip.append(path)
		oCfgFileList.set_item_tooltip(index, "\n".join(tooltip))
		var layers = files[fileName]
		var savedLayer = get_saved_layer(layers)
		var content = get_minimal_text(fileName, layers, savedLayer) if edits.has(fileName) else read(layers[savedLayer])
		update_list_color(index, content)
	if not names.empty():
		var selected = currentFile if files.has(currentFile) else names[0]
		oCfgFileList.select(names.find(selected))
		show_file(selected)
	else:
		oCfgFullText.readonly = true
		oCfgMinimalText.readonly = true
		oCfgResetList.hide()


func update_list_color(index, content):
	var modified = content.strip_edges() != ""
	oCfgFileList.set_item_custom_fg_color(index, COLOR_MODIFIED if modified else COLOR_NORMAL)


func show_file(fileName):
	var layers = files[fileName]
	var isAnotherFile = fileName != currentFile
	currentFile = fileName
	currentIndex = oCfgFileList.get_selected_items()[0]
	oCfgFullText.readonly = false
	oCfgMinimalText.readonly = false
	oCfgResetList.hide()
	var savedLayer = get_saved_layer(layers)
	inherited = merge(fileName, layers, savedLayer)
	set_comment_mark(inherited.commentMark)
	loadedMinimal = read(layers[savedLayer]).replace("\r", "")
	var loaded = load_layer(inherited, loadedMinimal)
	loadedText = loaded.text
	if edits.has(fileName) and edits[fileName].loaded != loadedText:
		var edit = edits[fileName]
		if edit.get("minimal") == "": # Everything was cleared
			edit.text = inherited.text
		else:
			edit.text = rebase_text(edit, loaded)
			edit.erase("minimal")
		edit.loaded = loadedText
	var text = edits[fileName].text if edits.has(fileName) else loadedText
	defaults = inherited if inherited.text.strip_edges() != "" else loaded
	set_full_text(text, isAnotherFile)
	if isAnotherFile:
		oCfgMinimalText.clear_undo_history()
	for path in layers.values():
		if path != "":
			oCfgMinimalText.get_parent().visible = path != layers[savedLayer] # A standalone file only needs the full pane
			break
	var override = edits[fileName].get("minimal") if edits.has(fileName) else loadedMinimal
	update_minimal(loaded if text == loadedText else null, override)


func set_full_text(text, isAnotherFile = false):
	accepted = text.split("\n")
	if isAnotherFile or oCfgFullText.text != text:
		var line = 0 if isAnotherFile else oCfgFullText.cursor_get_line()
		var scroll = 0 if isAnotherFile else oCfgFullText.scroll_vertical
		replace_text(oCfgFullText, text)
		oCfgFullText.cursor_set_line(min(line, accepted.size() - 1))
		oCfgFullText.scroll_vertical = scroll
	update_actions()


# Godot 3 is slow to replace thousands of lines through the undo stack. MENU_CLEAR clears them directly.
func replace_text(textEdit, text):
	var readonly = textEdit.readonly
	textEdit.readonly = false
	textEdit.menu_option(TextEdit.MENU_CLEAR)
	textEdit.readonly = readonly
	textEdit.text = text
	textEdit.clear_undo_history()


# Replaces only the rows that differ, which is fast and can be undone
func replace_changed_rows(rows):
	var before = oCfgFullText.text.split("\n")
	var first = 0
	var end = min(before.size(), rows.size())
	while first < end and before[first] == rows[first]:
		first += 1
	if first == before.size() and first == rows.size():
		return
	var tail = CfgText.common_tail(before, rows, first)
	if first + tail == end: # Only adding or removing rows, so include a neighbour for the line break
		if first > 0:
			first -= 1
		else:
			tail = max(0, tail - 1)
	var last = before.size() - tail - 1
	var changed = PoolStringArray()
	for i in range(first, rows.size() - tail):
		changed.append(rows[i])
	var column = 0
	if changed.size() == 1 and first == last: # Leave the key alone, since undoing passes through the row without its replaced part
		while column < min(changed[0].length(), before[last].length()) and changed[0][column] == before[last][column]:
			column += 1
	oCfgFullText.select(first, column, last, before[last].length())
	oCfgFullText.insert_text_at_cursor("\n".join(changed).substr(column))
	oCfgFullText.deselect()


func update_minimal(current = null, override = null):
	oCfgMinimalTimer.stop()
	var layers = files[currentFile]
	var savedPath = layers[get_saved_layer(layers)]
	resetLines.clear()
	if current == null:
		current = CfgText.new(oCfgFullText.text, currentFile)
	var minimal = current.diff(inherited)
	var marked = minimal.changed if defaults == inherited else current.diff(defaults).changed
	for line in marked:
		if current.lines[line].type == CfgText.KEY:
			resetLines[line] = true
	minimalText = minimal.text if override == null else override
	update_list_color(currentIndex, minimalText)
	sources = minimal.sources
	if minimalText != minimal.text:
		sources = current.sources_for(CfgText.new(minimalText, currentFile))
	if oCfgMinimalText.text != minimalText:
		var scroll = oCfgMinimalText.scroll_vertical
		replace_text(oCfgMinimalText, minimalText)
		oCfgMinimalText.scroll_vertical = scroll
	oCfgFullMarks.marked = marked
	oCfgFullText.update()
	if savedPath == "" and minimalText != "" and oCurrentMap.path != "":
		savedPath = oCurrentMap.path.get_basename() + "." + currentFile
	oCfgMinimalLink.text = format_file_label(savedPath)
	oCfgMinimalLink.hint_tooltip = savedPath


func format_file_label(path):
	if path == "":
		return "(Your file)"
	return "/%s/%s" % [path.get_base_dir().get_file(), path.get_file()]


func _on_CfgHelpButton_pressed():
	var help = "The right pane contains all the default values. Edit them to update the left pane automatically."
	help += "\nEditing the right pane does not modify the /fxdata/ files, so don't worry about that."
	help += "\nSome lines in the right pane are not editable. But the values are."
	oMessage.big("Help", help)

func _on_link_pressed():
	var path = oCfgMinimalLink.hint_tooltip
	oMenu.open_externally(path if File.new().file_exists(path) else "", "Save the map to write this file.")


# ItemList stops at nonselectable rows when navigating with the arrow keys.
func _on_CfgFileList_gui_input(event):
	var step = int(event.is_action_pressed("ui_down", true)) - int(event.is_action_pressed("ui_up", true))
	if step == 0 or not oCfgFileList.is_anything_selected():
		return
	var next = oCfgFileList.get_selected_items()[0] + step
	if next > 0 and next < oCfgFileList.get_item_count() - 1 and not oCfgFileList.is_item_selectable(next):
		oCfgFileList.accept_event()
		oCfgFileList.select(next + step)
		oCfgFileList.ensure_current_is_visible()
		_on_CfgFileList_item_selected(next + step)


func _on_CfgFileList_item_selected(index):
	if oCfgFileList.is_item_selectable(index):
		if not oCfgMinimalTimer.is_stopped():
			update_minimal()
		show_file(oCfgFileList.get_item_metadata(index))


func update_actions():
	var number = oCfgFullText.cursor_get_line()
	if oCfgFullText.readonly or number >= accepted.size():
		return
	var list = inherited.list_at(accepted, number)
	oCfgResetList.visible = list != ""
	oCfgResetList.disabled = not defaults.sections.has(list)


func section_end(cfg, header):
	var end = header + 1
	while end < cfg.lines.size() and cfg.lines[end].section == cfg.lines[header].section:
		end += 1
	return end


func reset_line(first, wholeList = false):
	var current = CfgText.new(oCfgFullText.text, currentFile)
	var line = current.lines[first]
	var section = defaults.sections.get(line.section)
	var original = defaults.text.split("\n")
	var end = current.value_end(first)
	var replacement = PoolStringArray()
	if wholeList:
		first = current.sections[line.section].header + 1
		end = section_end(current, first - 1)
		for i in range(section.header + 1, section_end(defaults, section.header)):
			replacement.append(original[i])
	elif line.type != CfgText.KEY:
		return
	elif section != null:
		if current.is_list(line.section):
			# Match by position, accounting for an insertion before an unchanged tail.
			var edited = current.sections[line.section]
			var index = edited.entries.find(first)
			var tail = CfgText.common_tail(edited.list, section.list)
			if index >= edited.list.size() - tail:
				return
			if index < section.entries.size() - tail:
				replacement.append(original[section.entries[index]])
		elif section.keys.has(line.key):
			var number = section.keys[line.key]
			for i in range(number, defaults.value_end(number)):
				replacement.append(original[i])
	var rows = accepted
	for i in range(end - 1, first - 1, -1):
		rows.remove(i)
	for i in replacement.size():
		rows.insert(first + i, replacement[i])
	if rows == accepted:
		return
	var scroll = oCfgFullText.scroll_vertical
	replace_changed_rows(rows)
	oCfgFullText.cursor_set_line(min(first, rows.size() - 1))
	oCfgFullText.scroll_vertical = scroll
	oCfgFullText.grab_focus()
	accept_rows(rows)


func _on_CfgFullText_text_changed():
	var rows = oCfgFullText.text.split("\n")
	if rows == accepted:
		return
	# A standalone file has no other pane in which to add or remove keys.
	if inherited.text.strip_edges() != "" and not inherited.allows_edit(accepted, rows):
		oCfgFullText.undo()
		# Godot can group a protected keystroke with earlier valid edits.
		if oCfgFullText.text != "\n".join(accepted):
			var line = oCfgFullText.cursor_get_line()
			var scroll = oCfgFullText.scroll_vertical
			replace_changed_rows(accepted)
			oCfgFullText.cursor_set_line(line)
			oCfgFullText.scroll_vertical = scroll
		return
	accept_rows(rows)


func accept_rows(rows):
	if rows.size() != accepted.size():
		resetLines.clear()
	accepted = rows
	update_actions()
	record_edit()
	oCfgMinimalTimer.start() # Waits for a pause in typing, since large files take a moment


func record_edit(override = null):
	if oCfgFullText.text == loadedText and (override == null or override == loadedMinimal):
		edits.erase(currentFile)
	else:
		var layers = files[currentFile]
		edits[currentFile] = {"loaded": loadedText, "text": oCfgFullText.text, "path": layers[get_saved_layer(layers)]}
		if override != null:
			edits[currentFile].minimal = override
		oEditor.mapHasBeenEdited = true


func _on_CfgMinimalText_focus_entered():
	if not oCfgMinimalTimer.is_stopped():
		update_minimal()


func _on_CfgMinimalText_text_changed():
	if oCfgMinimalText.text == minimalText:
		return
	minimalText = oCfgMinimalText.text
	var current = load_layer(inherited, minimalText)
	set_full_text(current.text)
	record_edit(minimalText)
	update_minimal(current, minimalText)


func _on_CfgMinimalText_gui_input(event):
	if not (event is InputEventMouseButton and event.button_index == BUTTON_LEFT and event.pressed):
		return
	var line = int(oCfgMinimalText.get_line_column_at_pos(event.position).y)
	if line >= 0 and line < sources.size() and sources[line] != -1:
		oCfgFullText.deselect()
		oCfgFullText.cursor_set_line(sources[line])
		oCfgFullText.center_viewport_to_cursor()
