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
			current_section = CfgText.section_name(stripped)
			if config.has(current_section):
				current_section = "" # KeeperFX reads only the first block of each name.
			else:
				config[current_section] = {}
			continue
		
		if current_section == "":
			continue
		# KeeperFX accepts spaces, tabs and any number of equals signs.
		var key = stripped.replace("\t", " ").replace("=", " ").split(" ", true, 1)[0]
		if key.empty() or key.length() == stripped.length():
			continue
		var value = stripped.substr(key.length()).lstrip("= \t")
		
		if is_creature_cfg and current_section == "common" and key.to_lower() == "creatures":
			config.common.Creatures = Array(value.split(";")[0].to_upper().replace("\t", " ").split(" ", false))
		elif key.to_upper().ends_with("_LOCATION") or key.to_upper() == "NAME_TEXT":
			config[current_section][key.to_upper()] = value
		elif key == "Name":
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
