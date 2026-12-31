extends Reference
class_name CfgText
# The text of a .cfg or .toml file, understood the way KeeperFX loads it: a file only overrides the keys it has.
# KeeperFX uses the first section of each name and the last value of each key, so other copies of them are IGNORED.

enum {IGNORED, COMMENT, SECTION, KEY, CONTINUED}

const LIST_SECTIONS = ["research", "sacrifices"] # KeeperFX empties these when a file has them, so they're only ever saved whole
const WHOLE_BLOCK_FILES = ["slabset.toml", "playerstates.toml", "textureanim.toml", "translation.toml", "spritecolors.toml"] # KeeperFX also resets what a block in these leaves out
const ARRAYS_FILE = "spritecolors.toml" # Has arrays instead of blocks, so each array is treated as a section
const COLUMN_BITS = ["Lintel", "Height"] # KeeperFX rebuilds these together for every column it reads

var fileName = ""
var isToml = false
var commentMark = ";"
var text = ""
var lines = []
var sections = {} # {section: {"header": line number, "last_key": line number, "keys": {key: line number}, "list": [values], "entries": [line numbers], "comments": [comments]}}
var comments = {}


static func section_name(header):
	return header.substr(1).split("]")[0].strip_edges().to_lower()


# Returns null if the row doesn't start a section. TOML names are case-sensitive.
func header_name(row):
	if fileName == ARRAYS_FILE:
		return row.split("=")[0].strip_edges() if "=" in row and not row[0] in ["[", "#"] else null
	if not row.begins_with("["):
		return null
	if not isToml:
		return section_name(row)
	row = row.split("#")[0].strip_edges()
	if fileName == "slabset.toml" and row.begins_with("[[") and row.ends_with("]]"):
		return row.substr(2, row.length() - 4).strip_edges()
	if row.begins_with("[[") or "," in row or not row.ends_with("]"): # Belongs to the current block
		return null
	return row.substr(1, row.length() - 2).strip_edges()


func is_list(sectionName):
	return sectionName != "" and fileName in WHOLE_BLOCK_FILES if isToml else sectionName in LIST_SECTIONS


func list_at(rows, number):
	for i in range(number, -1, -1):
		var name = header_name(rows[i].strip_edges())
		if name != null:
			return name if is_list(name) else ""
	return ""


static func common_tail(before, after, first = 0):
	var tail = 0
	var limit = min(before.size(), after.size()) - first
	while tail < limit and before[-1 - tail] == after[-1 - tail]:
		tail += 1
	return tail


# A list can grow or shrink, but its boundaries stay fixed.
func allows_edit(before, after):
	var first = 0
	var end = min(before.size(), after.size())
	while first < end and before[first] == after[first]:
		first += 1
	var tail = common_tail(before, after, first)
	var listName = list_at(before, first - 1)
	var inList = listName != ""
	if inList:
		for rows in [before, after]:
			for i in range(first, rows.size() - tail):
				var header = header_name(rows[i].strip_edges())
				if header != null and not (fileName == "slabset.toml" and header == listName and header.ends_with("_objects")):
					return false
	if before.size() != after.size():
		return inList
	for i in range(first, end - tail):
		if before[i] == after[i]:
			continue
		var equals = before[i].find("=")
		if equals < 0 or before[i].strip_edges().left(1) in ["[", commentMark] or not after[i].begins_with(before[i].left(equals + 1)):
			if inList: # List entries can be replaced entirely.
				continue
			return false
		var valueStart = equals + 1
		if before[i].substr(valueStart, 1) == " " and after[i].substr(valueStart, 1) != " ":
			return false
	return true


# Only brackets outside strings and comments contribute to array depth.
static func scan_value(row, state):
	var quote = state.quote
	var i = 0
	while i < row.length():
		var c = row[i]
		if quote != "":
			if c == "\\" and quote[0] == '"':
				i += 2
				continue
			if c == quote[0] and row.substr(i, quote.length()) == quote:
				i += quote.length()
				quote = ""
				continue
		elif c == "#":
			break
		elif c == '"' or c == "'":
			quote = c
			if row.substr(i, 3) == c + c + c:
				quote = c + c + c
				i += 2
		elif c == "[":
			state.depth += 1
		elif c == "]" and state.depth > 0:
			state.depth -= 1
		i += 1
	state.quote = quote if quote.length() == 3 else ""


# Where the value that starts on the given line ends
func value_end(number):
	number += 1
	while number < lines.size() and lines[number].type == CONTINUED:
		number += 1
	return number


func _init(setText, setFileName = ""):
	fileName = setFileName
	isToml = fileName.ends_with("toml")
	commentMark = "#" if isToml else ";"
	text = setText.replace("\r", "")
	var section = {"comments": []}
	var sectionName = ""
	var state = {"quote": "", "depth": 0}
	for lineText in text.split("\n"):
		var number = lines.size()
		var isContinued = state.quote != "" or state.depth > 0
		if state.quote == "":
			lineText = lineText.strip_edges()
		var header = null if isContinued else header_name(lineText)
		if header == sectionName and lineText.begins_with("[["): # Further objects in the same array
			header = null
		var line = {"text": lineText, "type": IGNORED, "section": sectionName, "key": "", "value": ""}
		lines.append(line)
		if isToml and header == null and (isContinued or not lineText.begins_with("#")):
			scan_value(lineText, state)
			if is_list(sectionName):
				state.depth = 0
		if header != null:
			sectionName = header
			line.section = sectionName
			section = {"header": number, "last_key": number, "keys": {}, "list": [], "entries": [], "comments": []}
			if sections.has(sectionName):
				section.erase("header") # A repeated section
			else:
				line.type = SECTION
				sections[sectionName] = section
		elif isContinued and not is_list(sectionName): # Joined into one line
			line.type = CONTINUED
			if section.has("header"):
				var start = lines[section.keys.values().max()]
				start.text += "\n" + lineText
				start.value = start.text.substr(start.text.find("=") + 1).strip_edges()
				section.last_key = number
		elif (lineText == "" and not isContinued) or (section.has("header") == false and sectionName != ""):
			continue
		elif lineText.begins_with(commentMark) and not isContinued:
			line.type = COMMENT
			comments[lineText] = number
			section.comments.append(lineText)
		elif section.has("header"):
			line.type = KEY
			if isToml:
				line.key = lineText.split("=")[0].strip_edges()
				line.value = lineText.substr(lineText.find("=") + 1).strip_edges()
			else:
				var words = lineText.replace("\t", " ").replace("=", " = ").split(" ", false)
				line.key = words[0].to_lower()
				words.remove(0)
				while words.empty() == false and words[0] == "=": # KeeperFX accepts any number of "=", or none
					words.remove(0)
				line.value = " ".join(words)
			if is_list(sectionName):
				section.list.append(line.key + " " + line.value)
				section.entries.append(number)
			elif section.keys.has(line.key):
				lines[section.keys[line.key]].type = IGNORED
			section.keys[line.key] = number
			section.last_key = number


# Returns this file's text after loading another one over it
func apply(over):
	if text.strip_edges() == "":
		return over.text
	var top = []
	var output = [] # What replaces each line
	for lineText in text.split("\n"):
		output.append([lineText])
	var end = top # Where the current section continues
	var pending = [] # New sections go before the next shared header, or at the end.
	var newComments = []
	for line in over.lines:
		match line.type:
			COMMENT:
				if comments.has(line.text) == false:
					if line.section == "":
						top.append(line.text)
					else:
						newComments.append(line.text)
			SECTION:
				if not pending.empty():
					pending.append("")
				pending.append_array(newComments)
				newComments = []
				if fileName == "slabset.toml" and not over.sections.has(line.section + "_objects"):
					# A style without an object array clears its inherited objects.
					var objects = sections.get(line.section + "_objects")
					if objects != null:
						for i in range(objects.header, objects.last_key + 1):
							output[i].clear()
				if sections.has(line.section) == false:
					end = pending
					pending.append(line.text)
					continue
				var section = sections[line.section]
				if fileName == "columnset.toml":
					var supplied = over.sections[line.section]
					for key in COLUMN_BITS:
						if section.keys.has(key) and not supplied.keys.has(key):
							output[section.keys[key]][0] = key + " = 0"
				if fileName == ARRAYS_FILE:
					output[section.header][0] = line.text
				if not pending.empty():
					output[section.header].push_front("\n".join(pending))
					pending = []
				end = output[section.last_key]
				if is_list(line.section) and section.keys.empty() == false:
					var first = section.entries[0]
					for number in range(first, section.last_key + 1):
						output[number].clear()
					end = output[first - 1]
			KEY:
				var keys = sections[line.section].keys if sections.has(line.section) else {}
				if keys.has(line.key) and not is_list(line.section):
					var number = keys[line.key]
					output[number][0] = "\n".join(newComments + [line.text])
					for i in range(number + 1, value_end(number)):
						output[i].pop_front()
				else:
					end.append_array(newComments + [line.text])
				newComments = []
	end.append_array(newComments)
	for part in output:
		top.append_array(part)
	if not pending.empty():
		top.append("")
		top.append_array(pending)
	return "\n".join(top)


# A changed style must carry its objects, even unchanged ones. Removing the
# entire array requires writing the style even when its columns haven't changed.
func slab_overrides(inherited):
	var required = {}
	for name in sections:
		var before = inherited.sections.get(name)
		if before == null or is_list_changed(before, sections[name], inherited.comments):
			required[name] = true
			required[name + "_objects"] = true
		elif inherited.sections.has(name + "_objects") and not sections.has(name + "_objects"):
			required[name] = true
	return required


func key_changed(line, section, inherited):
	return not section.keys.has(line.key) or inherited.lines[section.keys[line.key]].value != line.value


# Returns the shortest text that gives this file when loaded over the inherited one.
# "changed" has the changed line numbers of this file, "sources" has this file's line number for each line of the shortest text.
func diff(inherited):
	if inherited.text.strip_edges() == "":
		return {"text": text, "changed": {}, "sources": range(lines.size())}
	if self == inherited:
		return {"text": "", "changed": {}, "sources": []}
	var changed = {}
	var sources = []
	var output = PoolStringArray()
	var header = -1 # Not written until something in its section is
	var wholeSection = false
	var slabs = slab_overrides(inherited) if fileName == "slabset.toml" else {}
	for number in lines.size():
		var line = lines[number]
		var isChanged = false
		var section = inherited.sections.get(line.section)
		match line.type:
			IGNORED, CONTINUED:
				continue
			COMMENT:
				isChanged = inherited.comments.has(line.text) == false
				# Comments between sections don't require an empty override of the previous section.
				if header != -1 and number > sections[line.section].last_key:
					header = -1
			SECTION:
				header = number
				if fileName == "slabset.toml":
					wholeSection = slabs.has(line.section)
				else:
					wholeSection = section != null and is_list(line.section) and is_list_changed(section, sections[line.section], inherited.comments)
				if section != null and fileName == ARRAYS_FILE and inherited.lines[section.header].text != line.text:
					wholeSection = true
				isChanged = section == null or wholeSection
			KEY:
				if section == null:
					isChanged = true
				elif is_list(line.section):
					isChanged = section.list.has(line.key + " " + line.value) == false
				else:
					isChanged = key_changed(line, section, inherited)
		if isChanged:
			changed[number] = true
		elif wholeSection == false or line.type != KEY:
			continue
		if header != -1:
			if output.empty() == false:
				output.append("")
				sources.append(-1)
			output.append(lines[header].text)
			sources.append(header)
			if fileName == "columnset.toml" and section != null:
				for key in COLUMN_BITS:
					var index = sections[line.section].keys.get(key)
					if index != null and not key_changed(lines[index], section, inherited):
						output.append(lines[index].text)
						sources.append(index)
			header = -1
			if line.type == SECTION:
				continue
		output.append(line.text)
		sources.append_array(range(number, value_end(number)))
	if output.empty() == false:
		output.append("")
	return {"text": "\n".join(output), "changed": changed, "sources": sources}


# A hand-written override may have a different order and spacing from diff().
func sources_for(over):
	var sources = []
	var entry = 0
	for line in over.lines:
		var number = -1
		var section = sections.get(line.section)
		if line.type == COMMENT:
			number = comments.get(line.text, -1)
		elif section != null:
			if line.type == SECTION:
				number = section.header
				entry = 0
			elif line.type == KEY:
				if is_list(line.section):
					if entry < section.entries.size():
						number = section.entries[entry]
					entry += 1
				else:
					number = section.keys.get(line.key, -1)
		sources.append(number)
	return sources


func is_list_changed(before, after, inheritedComments):
	for comment in after.comments:
		if inheritedComments.has(comment) == false:
			return true
	return before.list != after.list
