extends Reference
class_name CfgText
# The text of a .cfg file, understood the way KeeperFX loads it: a file only overrides the keys it has.
# KeeperFX uses the first section of each name and the last value of each key, so other copies of them are IGNORED.

enum {IGNORED, COMMENT, SECTION, KEY}

const LIST_SECTIONS = ["research", "sacrifices"] # KeeperFX empties these when a file has them, so they're only ever saved whole

var text = ""
var lines = []
var sections = {} # {section: {"header": line number, "last_key": line number, "keys": {key: line number}, "list": [values], "entries": [line numbers], "comments": [comments]}}
var comments = {}


static func section_name(header):
	return header.substr(1).split("]")[0].strip_edges().to_lower()


static func list_at(rows, number):
	for i in range(number, -1, -1):
		var row = rows[i].strip_edges()
		if row.begins_with("["):
			var name = section_name(row)
			return name if name in LIST_SECTIONS else ""
	return ""


static func common_tail(before, after, first = 0):
	var tail = 0
	var limit = min(before.size(), after.size()) - first
	while tail < limit and before[-1 - tail] == after[-1 - tail]:
		tail += 1
	return tail


# A list can grow or shrink, but its boundaries stay fixed.
static func allows_edit(before, after):
	var first = 0
	var end = min(before.size(), after.size())
	while first < end and before[first] == after[first]:
		first += 1
	var tail = common_tail(before, after, first)
	var inList = list_at(before, first - 1) != ""
	if inList:
		for rows in [before, after]:
			for i in range(first, rows.size() - tail):
				if rows[i].strip_edges().begins_with("["):
					return false
	if before.size() != after.size():
		return inList
	for i in range(first, end - tail):
		if before[i] == after[i]:
			continue
		var equals = before[i].find("=")
		if equals < 0 or before[i].strip_edges().left(1) in ["[", ";"] or not after[i].begins_with(before[i].left(equals + 1)):
			if inList: # List entries can be replaced entirely.
				continue
			return false
		var valueStart = equals + 1
		if before[i].substr(valueStart, 1) == " " and after[i].substr(valueStart, 1) != " ":
			return false
	return true


func _init(setText):
	text = setText.replace("\r", "")
	var section = {"comments": []}
	var sectionName = ""
	for lineText in text.split("\n"):
		var number = lines.size()
		lineText = lineText.strip_edges()
		var line = {"text": lineText, "type": IGNORED, "section": sectionName, "key": "", "value": ""}
		lines.append(line)
		if lineText.begins_with("["):
			sectionName = section_name(lineText)
			line.section = sectionName
			section = {"header": number, "last_key": number, "keys": {}, "list": [], "entries": [], "comments": []}
			if sections.has(sectionName):
				section.erase("header") # A repeated section
			else:
				line.type = SECTION
				sections[sectionName] = section
		elif lineText == "" or (section.has("header") == false and sectionName != ""):
			continue
		elif lineText.begins_with(";"):
			line.type = COMMENT
			comments[lineText] = number
			section.comments.append(lineText)
		elif section.has("header"):
			line.type = KEY
			var words = lineText.replace("\t", " ").replace("=", " = ").split(" ", false)
			line.key = words[0].to_lower()
			words.remove(0)
			while words.empty() == false and words[0] == "=": # KeeperFX accepts any number of "=", or none
				words.remove(0)
			line.value = " ".join(words)
			if sectionName in LIST_SECTIONS:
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
				if sections.has(line.section) == false:
					end = pending
					pending.append(line.text)
					continue
				var section = sections[line.section]
				if not pending.empty():
					output[section.header].push_front("\n".join(pending))
					pending = []
				end = output[section.last_key]
				if line.section in LIST_SECTIONS and section.keys.empty() == false:
					var first = section.entries[0]
					for number in range(first, section.last_key + 1):
						output[number].clear()
					end = output[first - 1]
			KEY:
				var keys = sections[line.section].keys if sections.has(line.section) else {}
				if keys.has(line.key) and not line.section in LIST_SECTIONS:
					output[keys[line.key]][0] = "\n".join(newComments + [line.text])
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
	for number in lines.size():
		var line = lines[number]
		var isChanged = false
		var section = inherited.sections.get(line.section)
		match line.type:
			IGNORED:
				continue
			COMMENT:
				isChanged = inherited.comments.has(line.text) == false
				# Comments between sections don't require an empty override of the previous section.
				if header != -1 and number > sections[line.section].last_key:
					header = -1
			SECTION:
				header = number
				wholeSection = section != null and line.section in LIST_SECTIONS and is_list_changed(section, sections[line.section], inherited.comments)
				isChanged = section == null or wholeSection
			KEY:
				if section == null:
					isChanged = true
				elif line.section in LIST_SECTIONS:
					isChanged = section.list.has(line.key + " " + line.value) == false
				else:
					isChanged = section.keys.has(line.key) == false or inherited.lines[section.keys[line.key]].value != line.value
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
			header = -1
			if line.type == SECTION:
				continue
		output.append(line.text)
		sources.append(number)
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
				if line.section in LIST_SECTIONS:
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
