extends Node

var cfg_cache = {}

func read_dkcfg_file(file_path: String) -> Dictionary:
	var config = {}
	var current_section = ""
	
	var file = File.new()
	if not file.file_exists(file_path) or file.open(file_path, File.READ) != OK:
		return config
	
	var content = file.get_as_text()
	file.close()
	if cfg_cache.has(file_path) and cfg_cache[file_path]["content"] == content:
		return cfg_cache[file_path]["config"].duplicate(true)
	
	var lines = content.split("\n")
	var is_creature_cfg = file_path.get_file().to_lower().ends_with("creature.cfg")
	
	for line in lines:
		var stripped = line.strip_edges()
		
		if stripped.empty() or stripped.begins_with(";"):
			continue
		
		if stripped.begins_with("["):
			current_section = stripped.substr(1, stripped.length() - 2)
			# KeeperFX ignores the case of section names.
			var lower_section = current_section.to_lower()
			if lower_section in ["common", "attributes"] or (lower_section.begins_with("map") and lower_section.substr(3).is_valid_integer()):
				current_section = lower_section
			config[current_section] = {}
			continue
		
		var delimiter_pos = stripped.find("=")
		if delimiter_pos == -1:
			continue
		
		var key = stripped.substr(0, delimiter_pos).strip_edges()
		var value = stripped.substr(delimiter_pos).lstrip("= \t") # KeeperFX also accepts multiple "="
		
		if not config.has(current_section):
			continue
		
		if key.to_upper() in ["LEVELS_LOCATION", "NAME_TEXT"]:
			key = key.to_upper()

		if is_creature_cfg and current_section == "common" and key.to_lower() == "creatures":
			key = "Creatures"
			config.common.Creatures = Array(value.split(";")[0].to_upper().replace("\t", " ").split(" ", false))
		elif key in ["Name", "LEVELS_LOCATION", "NAME_TEXT"]:
			config[current_section][key] = value
		else:
			var items = value.replace("\t", " ").split(" ")
			if items.size() > 1:
				var result = []
				for item in items:
					var clean_item = item.strip_edges()
					if not clean_item.empty():
						result.append(int(clean_item) if clean_item.is_valid_integer() else clean_item)
				config[current_section][key] = result
			else:
				config[current_section][key] = int(value) if value.is_valid_integer() else value
	
	cfg_cache[file_path] = {
		"content": content,
		"config": config.duplicate(true),
	}
	return config
