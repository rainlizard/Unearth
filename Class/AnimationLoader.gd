extends Reference
# Reads the first person view of KeeperFX's animations, either from creature.tab and creature.jty or from the sprite zips.

const TAB_ENTRY_SIZE = 16
const VIEWS = 5 # From front to back. The other three directions are mirrored.

var zip_loader = Graphics.sprite_zip_loader
var palette = Nodelist.list["oReadPalette"].get_palette_data()
var tab = StreamPeerBuffer.new()
var jty = File.new()
var first_frames = [] # Where each numbered animation starts in creature.tab, same as creature_list in KeeperFX

func _init():
	var data_directory = Nodelist.list["oGame"].DK_DATA_DIRECTORY
	var tab_file = File.new()
	if jty.open(data_directory.plus_file("creature.jty"), File.READ) != OK or tab_file.open(data_directory.plus_file("creature.tab"), File.READ) != OK:
		return
	tab.data_array = tab_file.get_buffer(tab_file.get_len())
	var frame = 0
	while frame < tab.get_size() / TAB_ENTRY_SIZE:
		var entry = read_tab_entry(frame)
		frame += entry.frames * (VIEWS if entry.rotatable else 1)
		if first_frames.size() in [950, 951]:
			frame += 3 # KeeperFX skips the unused frames after these two
		first_frames.append(entry.id)

func read_tab_entry(id):
	tab.seek(id * TAB_ENTRY_SIZE)
	var entry = {"id": id, "offset": tab.get_u32(), "width": tab.get_u8(), "height": tab.get_u8()}
	var box_width = tab.get_u8()
	tab.get_u8() # Box height
	entry.rotatable = tab.get_u8() == 2
	entry.frames = int(max(1, tab.get_u8()))
	var box_x = tab.get_u8()
	var box_y = tab.get_u8()
	var x = tab.get_16()
	entry.left = x + box_x
	entry.mirrored_left = x + box_width - box_x - entry.width
	entry.top = tab.get_16() + box_y
	return entry

# The id is a number or a name from sprites.json. Returns null if it doesn't exist.
func get_animation(id):
	if id is int:
		if id <= 0 or id >= first_frames.size():
			return null
		var entry = read_tab_entry(first_frames[id])
		return {"first_frame": entry.id, "frames": entry.frames, "rotatable": entry.rotatable, "loaded": {}}
	var name = str(id).split(":")[0].to_upper() # Objects can have a direction after the name
	var zip = zip_loader.find_zip("animations", name)
	if zip == null:
		return null
	var entry = zip["animations"][name]
	return {"zip": zip, "entry": entry, "frames": entry.fp[0].size(), "rotatable": entry.get("rotatable", false), "loaded": {}}

# Returns the texture and its position relative to the feet, or null if it can't be loaded
func get_frame(animation, view, frame):
	var key = view * animation.frames + frame
	if animation.loaded.has(key) == false:
		animation.loaded[key] = load_zip_frame(animation, view, frame) if animation.has("zip") else load_frame(animation.first_frame + key)
	return animation.loaded[key]

func load_zip_frame(animation, view, frame):
	var views = animation.entry.fp
	if view >= views.size() or frame >= views[view].size():
		return null
	var item = views[view][frame]
	var image = zip_loader.load_zip_png(animation.zip, item.file)
	if image == null:
		return null
	var left = -item.get("offset_x", animation.entry.get("fp_offset_x", image.get_width() / 2))
	var top = -item.get("offset_y", animation.entry.get("fp_offset_y", image.get_height() - 1))
	return {"texture": create_texture(image), "left": left, "mirrored_left": left, "top": top}

func load_frame(id):
	var entry = read_tab_entry(id)
	if entry.width == 0 or entry.height == 0:
		return null
	var image = Image.new()
	image.create(entry.width, entry.height, false, Image.FORMAT_RGBA8)
	image.lock()
	jty.seek(entry.offset)
	for y in entry.height:
		var x = 0
		var run = jty.get_8()
		while run != 0: # Each row consists of runs of pixels, and ends with a zero
			if run > 127: # Transparent
				x += 256 - run
			else:
				for colour in jty.get_buffer(run):
					image.set_pixel(x, y, palette[colour])
					x += 1
			run = jty.get_8()
	image.unlock()
	entry.texture = create_texture(image)
	return entry

func create_texture(image):
	var texture = ImageTexture.new()
	texture.create_from_image(image, 0) # No filter, to keep the pixels sharp
	return texture
