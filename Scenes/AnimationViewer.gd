extends WindowDialog
onready var oViewerThingList = Nodelist.list["oViewerThingList"]
onready var oViewerPreview = Nodelist.list["oViewerPreview"]
onready var oViewerBackground = Nodelist.list["oViewerBackground"]
onready var oViewerAnimationList = Nodelist.list["oViewerAnimationList"]
onready var oViewerSoundList = Nodelist.list["oViewerSoundList"]
onready var oViewerAudio = Nodelist.list["oViewerAudio"]
onready var oConfigFileManager = Nodelist.list["oConfigFileManager"]
onready var oMessage = Nodelist.list["oMessage"]

const AnimationLoader = preload("res://Class/AnimationLoader.gd")
const SoundLoader = preload("res://Class/SoundLoader.gd")
const SoundIcon = preload("res://Art/IconSound.png")

const TURNS_PER_SECOND = 20
const FULL_SPEED = 256 # One frame per game turn
const STATE_SPEEDS = {"Sleep": 128, "Roar": 128, "Piss": 128, "DropDead": 64}
const VISIBLE_AREA = Vector2(180, 170) # In pixels of the sprites, large enough for the original creatures

var animation_loader
var sound_loader
var thing # Sections of the creature's cfg file, or those of an object in the same format
var animations = [] # The first person and the top-down version
var animation_name = "Ambulate"
var speed = 0
var time = 0.0
var direction = 4.0 # 0 to 8, where 4 faces the viewer
var tilt = 0.0 # 0 is first person, 1 is top-down

func _on_ViewerBackground_color_changed(color):
	oViewerPreview.color = color

func _on_ViewerBackground_popup_closed():
	Settings.write_cfg("animation_viewer_background", oViewerBackground.color)

func open():
	oViewerPreview.color = Settings.read_cfg("animation_viewer_background", get_stylebox("panel").bg_color)
	oViewerBackground.color = oViewerPreview.color
	animation_loader = AnimationLoader.new()
	sound_loader = SoundLoader.new()
	var selected = oViewerThingList.get_selected_items()
	fill_thing_list()
	if oViewerThingList.get_item_count() == 0:
		oMessage.quick("The animation viewer requires KeeperFX.")
		return
	Utils.popup_centered(self)
	select_item(oViewerThingList, min(selected[0], oViewerThingList.get_item_count() - 1) if selected.size() > 0 else 0)

func fill_thing_list():
	oViewerThingList.clear()
	var stats = oConfigFileManager.current_data.get("creature_stats", {})
	for subtype in Things.DATA_CREATURE:
		var file = Things.fetch_id_string(Things.TYPE.CREATURE, subtype).to_lower() + ".cfg"
		if stats.has(file):
			add_thing(Things.fetch_name(Things.TYPE.CREATURE, subtype), stats[file], oConfigFileManager.current_data.creature_stats_paths[file])
	var objects = oConfigFileManager.current_data.get("objects.cfg", {})
	for section in objects:
		var object = objects[section]
		var sprites = {"AnimationID": object.get("AnimationID", 0), "HandAnimationID": object.get("HandAnimationID", 0)}
		add_thing(Things.fetch_name(Things.TYPE.OBJECT, int(section)), {"sprites": sprites, "speed": object.get("AnimationSpeed", 0)})

func add_thing(thing_name, data, cfg_path = ""):
	if get_used_keys(data.get("sprites", {})).empty() == false:
		oViewerThingList.add_item(thing_name)
		oViewerThingList.set_item_metadata(oViewerThingList.get_item_count() - 1, [data, cfg_path.get_base_dir()])

func get_used_keys(section):
	var keys = []
	for key in section:
		var value = section[key][0] if section[key] is Array else section[key]
		if not str(value).to_upper() in ["", "0", "NONE"] and not key in ["QuerySymbol", "HandSymbol"]: # The symbols are icons
			keys.append(key)
	return keys

func select_item(list, index):
	list.select(index)
	list.ensure_current_is_visible()
	list.emit_signal("item_selected", index)

func _on_ViewerThingList_item_selected(index):
	thing = oViewerThingList.get_item_metadata(index)[0]
	oViewerSoundList.clear()
	for key in get_used_keys(thing.get("sounds", {})):
		oViewerSoundList.add_item(key, SoundIcon)
	oViewerAnimationList.clear()
	var animation_names = get_used_keys(thing.sprites)
	for key in animation_names:
		oViewerAnimationList.add_item(key)
	select_item(oViewerAnimationList, max(0, animation_names.find(animation_name))) # Keep the animation when switching between creatures

func _on_ViewerAnimationList_item_selected(index):
	animation_name = oViewerAnimationList.get_item_text(index)
	animations = animation_loader.get_animations(thing.sprites[animation_name])
	time = 0.0
	if animations.empty():
		oMessage.quick("Animation not found: " + str(thing.sprites[animation_name]))
	else:
		speed = get_speed()
	oViewerPreview.update()

# See update_creature_graphic_anim and set_creature_instance in KeeperFX
func get_speed():
	if thing.has("speed"):
		return thing.speed
	if STATE_SPEEDS.has(animation_name):
		return STATE_SPEEDS[animation_name]
	var appearance = thing.get("appearance", {})
	var walking_speed = appearance.get("WalkingAnimSpeed", 32)
	match animation_name:
		"Stand":
			return walking_speed
		"Ambulate", "Drag":
			if animation_name == "Ambulate" and appearance.get("FixedAnimSpeed", 0) == 1:
				return FULL_SPEED
			return thing.get("attributes", {}).get("BaseSpeed", 32) * FULL_SPEED / (walking_speed + 1)
	var instance = find_instance()
	if instance == null:
		return FULL_SPEED
	return animations[0].frames * FULL_SPEED / instance.Time - instance.Time * instance.get("NoAnimationLoop", 0)

# Returns the creature's own power that uses the animation, otherwise the first one which does
func find_instance():
	var powers = thing.get("experience", {}).get("Powers", [])
	var found = null
	var sections = oConfigFileManager.current_data.get("creature.cfg", {})
	for section in sections:
		var instance = sections[section]
		if section.begins_with("instance") and str(instance.get("Graphics", "")).to_upper() == animation_name.to_upper() and instance.get("Time", 0) > 0:
			if instance.get("Name", "") in powers:
				return instance
			if found == null:
				found = instance
	return found

func _process(delta):
	if visible and animations.empty() == false:
		time += delta * TURNS_PER_SECOND * speed / FULL_SPEED
		oViewerPreview.update()

func _on_ViewerPreview_draw():
	if animations.empty():
		return
	var animation = animations[int(round(tilt))]
	var octant = int(round(direction)) % 8
	var view = int(abs(4 - octant)) if animation.rotatable else 0
	var frame = int(fposmod(time, animation.frames))
	if animation_name == "DropDead" and time >= animation.frames: # Stay dead
		frame = animation.frames - 1
	var sprite = animation_loader.get_frame(animation, view, frame)
	if sprite == null:
		return
	var area = oViewerPreview.rect_size
	var zoom = max(1, floor(min(area.x / VISIBLE_AREA.x, area.y / VISIBLE_AREA.y)))
	var feet = (area * Vector2(0.5, 0.8)).floor()
	var mirrored = octant > 4
	var offset = Vector2(sprite.mirrored_left if mirrored else sprite.left, sprite.top)
	var size = sprite.texture.get_size() * Vector2(-1 if mirrored else 1, 1)
	oViewerPreview.draw_texture_rect(sprite.texture, Rect2(feet + offset * zoom, size * zoom), false)

func _on_ViewerPreview_gui_input(event):
	if event is InputEventMouseButton:
		tilt = round(tilt) # So small vertical movements don't add up over several drags
	elif event is InputEventMouseMotion and event.button_mask & BUTTON_MASK_LEFT:
		direction = fposmod(direction - event.relative.x / 40, 8)
		tilt = clamp(tilt + event.relative.y / 100, 0, 1)

func _on_ViewerSoundList_item_selected(index):
	var variants = oViewerSoundList.get_item_metadata(index)
	if variants == null:
		var value = thing.sounds[oViewerSoundList.get_item_text(index)]
		var folder = oViewerThingList.get_item_metadata(oViewerThingList.get_selected_items()[0])[1]
		variants = sound_loader.get_sounds(value, folder)
		if variants.empty():
			oViewerAudio.stop()
			oMessage.quick("Sound not found: " + str(value))
			return
		oViewerSoundList.set_item_metadata(index, variants)
	oViewerAudio.stream = variants.pop_front()
	variants.append(oViewerAudio.stream)
	oViewerAudio.play()

func _on_AnimationViewer_popup_hide():
	oViewerAudio.stop()
