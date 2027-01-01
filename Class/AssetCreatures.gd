extends Reference
# Creatures in the "assets" folders of KeeperFX and Unearth, and in KeeperFX's "mods" folder, can be placed on any map.
# Saving copies the files of the placed ones next to the map, and removes them again once the last one was deleted.

var oGame = Nodelist.list["oGame"]
var oCurrentMap = Nodelist.list["oCurrentMap"]
var oMessage = Nodelist.list["oMessage"]
var oDataScript = Nodelist.list["oDataScript"]
var oDataLua = Nodelist.list["oDataLua"]
var oReadCfg = Nodelist.list["oReadCfg"]
var oConfigFileManager = Nodelist.list["oConfigFileManager"]
var oCfgEditor = Nodelist.list["oCfgEditor"]
var oScriptGenerator = Nodelist.list["oScriptGenerator"]

var available = {} # {species: cfg path}, only those which the game and the map pack don't have
var sprite_zips = {} # {species: source zip path}
var placed = {}
var imported = {} # {species: bool}, false once the last one was deleted
var is_new_map = true
var update_queued = false

func find():
	var found = {}
	sprite_zips.clear()
	for folder in [oGame.GAME_DIRECTORY.plus_file("assets"), Settings.unearth_path.plus_file("assets"), oGame.GAME_DIRECTORY.plus_file("mods")]:
		if Directory.new().dir_exists(folder) == false:
			continue
		var paths = Utils.get_filetype_in_directory(folder, "cfg", true)
		paths.sort()
		for path in paths:
			var species = path.get_file().get_basename().to_upper()
			if found.has(species) or species.is_valid_identifier() == false or species.length() >= 64 or species == "NOCREATURE":
				continue
			var cfg = oReadCfg.read_dkcfg_file(path)
			if cfg.has("attributes"):
				sprite_zips[species] = find_zip(path, cfg.get("sprites", {}))
				found[species] = path
	return found

func find_zip(cfg_path, sprites):
	var folder = cfg_path.get_base_dir()
	var name = cfg_path.get_file().get_basename()
	var zip = Utils.case_insensitive_file(folder, name, "zip")
	var fxdata = folder.get_base_dir().plus_file("fxdata") # Where mods keep the graphics of their "creatrs" folder
	if zip == "" and folder.get_file().to_lower() == "creatrs" and Directory.new().dir_exists(fxdata):
		zip = Utils.case_insensitive_file(fxdata, name, "zip")
		var mod_zips = Utils.get_filetype_in_directory(fxdata, "zip")
		if zip == "" and mod_zips.size() == 1:
			zip = mod_zips[0]
	if zip != "" or sprites.empty():
		return zip

	# Variants can use another creature's sprites without having their own zip.
	var candidates = Utils.get_filetype_in_directory(folder, "zip")
	candidates.sort()
	for candidate in candidates:
		var data = Graphics.sprite_zip_loader.get_zip_data(candidate)
		if data == null:
			continue
		for sprite in sprites.values():
			if sprite is String and (data.animations.has(sprite.to_upper()) or data.sprite_paths.has(sprite.to_upper())):
				return candidate
	return ""

func get_zip_name(species):
	var zip = sprite_zips[species]
	if zip == "":
		return ""
	if zip.get_base_dir() != available[species].get_base_dir():
		return species.to_lower() # Keep the existing map filename for mod fxdata archives
	return zip.get_file().get_basename().to_lower()

func get_required_zips():
	var required = {}
	for species in imported:
		var zip = sprite_zips[species]
		if imported[species] and zip != "":
			required[get_zip_name(species)] = zip
	return required

func get_map_file(map_path, species, extension):
	return Utils.case_insensitive_file(map_path.get_base_dir(), map_path.get_file().get_basename() + "." + species, extension)

func start(map_path, new_available):
	available = new_available
	placed = {}
	imported = {}
	is_new_map = true
	for species in available:
		if map_path != "" and get_map_file(map_path, species, "cfg") != "":
			imported[species] = true

func queue_update():
	if update_queued == false and available.empty() == false:
		update_queued = true
		call_deferred("update")

# Compares the creatures on the map with those of the previous update, so this also covers undo.
func update():
	update_queued = false
	var previously_placed = placed
	placed = {}
	for id in Nodelist.list["oInstances"].get_tree().get_nodes_in_group("Creature"):
		var species = Things.fetch_id_string(Things.TYPE.CREATURE, id.subtype).to_upper()
		if available.has(species):
			placed[species] = true
	var previous_zips = get_required_zips()
	var changes = []
	for species in available:
		if placed.has(species) and imported.get(species, false) == false:
			imported[species] = true
			changes.append(species)
		elif previously_placed.has(species) and placed.has(species) == false and is_removable(oCurrentMap.path, species):
			imported[species] = false
			changes.append(species)
	Things.unimported_creatures = []
	for species in available:
		if imported.get(species, false) == false:
			Things.unimported_creatures.append(species)
	if changes.empty() == false and is_new_map == false:
		show_changes(changes, previous_zips)
		oScriptGenerator.update_options_based_on_mapformat()
	is_new_map = false

func show_changes(changes, previous_zips):
	var required = get_required_zips()
	for species in changes:
		var names = get_target_path(oCurrentMap.path, species, "cfg").get_file()
		var change = get_change(species, "cfg", imported[species])
		var zip_name = get_zip_name(species)
		if previous_zips.has(zip_name) != required.has(zip_name):
			if is_unedited(oCurrentMap.path, zip_name, sprite_zips[species]):
				var zip_change = get_change(zip_name, "zip", required.has(zip_name))
				names += " and " + (zip_change if zip_change != change else "")
				names += get_target_path(oCurrentMap.path, zip_name, "zip").get_file()
			# Mention a shared zip only once when several creatures change together.
			previous_zips.erase(zip_name)
			required.erase(zip_name)
		oMessage.quick("Saving will " + change + names)

func get_target_path(map_path, species, extension):
	var prefix = "" if map_path == "" else map_path.get_basename() + "."
	return prefix + species.to_lower() + "." + extension

# The files only change when the map is saved
func get_change(name, extension, needed):
	var on_disk = oCurrentMap.path != "" and get_map_file(oCurrentMap.path, name, extension) != ""
	var change = "remove " if on_disk else "add "
	if needed == on_disk: # Back to how it was last saved
		change = "no longer " + change
	return change

# Never delete a creature that was edited or that the script or rules use
func is_removable(map_path, species):
	if oCfgEditor.edits.has(species.to_lower() + ".cfg"):
		return false
	return is_referenced(species) == false and is_unedited(map_path, species, available[species])

func is_unedited(map_path, species, source):
	var map_file = "" if map_path == "" else get_map_file(map_path, species, source.get_extension())
	return map_file == "" or File.new().get_md5(map_file) == File.new().get_md5(source)

func is_referenced(species):
	var regex = RegEx.new()
	regex.compile("(?i)\\b" + species + "\\b")
	for text in [oDataScript.data, oDataLua.data, oCfgEditor.get_text("rules.cfg")]:
		if regex.search(text) != null:
			return true
	return false

func save(map_path):
	if update_queued:
		update()
	var required = get_required_zips()
	for name in required:
		if copy_to_map(required[name], map_path, name) == false:
			return false
	var removal_candidates = {}
	for species in imported:
		if imported[species]:
			if copy_to_map(available[species], map_path, species) == false:
				return false
			continue
		var map_cfg = get_map_file(map_path, species, "cfg")
		if map_cfg == "":
			continue
		var zip = sprite_zips[species]
		var name = get_zip_name(species)
		if is_removable(map_path, species) and remove_from_map(map_cfg):
			if zip != "":
				removal_candidates[name] = zip
		else:
			required[name] = zip
	for name in removal_candidates:
		var map_zip = get_map_file(map_path, name, "zip")
		if not required.has(name) and map_zip != "" and is_unedited(map_path, name, removal_candidates[name]):
			remove_from_map(map_zip)
	return true

func copy_to_map(source, map_path, species):
	var extension = source.get_extension().to_lower()
	if get_map_file(map_path, species, extension) != "":
		return true
	var target = get_target_path(map_path, species, extension)
	if Directory.new().copy(source, target) != OK:
		return false
	oConfigFileManager.notify_file_created(target, target.get_file())
	return true

func remove_from_map(path):
	if Directory.new().remove(path) == OK:
		oConfigFileManager.notify_file_deleted(path, path.get_file())
		return true
	return false
