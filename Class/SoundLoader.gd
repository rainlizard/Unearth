extends Reference
# Reads the values of a creature's [sounds] section: a number in sound.dat or an audio file, followed by the amount of variants.

const BANK_HEADER_SIZE = 18
const BANK_ENTRY_SIZE = 32

var game_directory = Nodelist.list["oGame"].GAME_DIRECTORY
var folders = [] # Where KeeperFX looks for audio files, in order

func _init():
	var common = Nodelist.list["oConfigFileManager"].current_mappack_cfg_data.get("common", {})
	folders.append(Nodelist.list["oCurrentMap"].path.get_base_dir())
	for folder in [common.get("CREATURES_LOCATION", ""), common.get("CONFIGS_LOCATION", ""), "creatrs", "fxdata", common.get("MEDIA_LOCATION", "")]:
		if folder != "":
			folders.append(game_directory.plus_file(folder))
	folders.append(game_directory)

func get_sounds(value, creature_folder):
	var first = value[0] if value is Array else value
	var sounds = []
	for i in value[1] if value is Array and value.size() > 1 else 1:
		var sound = load_bank_sound(first + i) if first is int else decode(read_audio_file(get_variant_path(first, i), creature_folder))
		if sound != null:
			sounds.append(sound)
	return sounds

func get_variant_path(path, i): # hit01.wav, hit02.wav, hit03.wav
	var base = path.get_basename()
	var digits = base.length()
	while digits > 0 and base[digits - 1].is_valid_integer():
		digits -= 1
	var number = base.substr(digits)
	if number == "":
		return path
	return base.left(digits) + str(int(number) + i).pad_zeros(number.length()) + path.trim_prefix(base)

func read_audio_file(path, creature_folder):
	var file = File.new()
	for extension in [""] if path.get_extension() != "" else [".wav", ".mp3", ".ogg"]:
		for folder in folders + [creature_folder]:
			if file.open(folder.plus_file(path + extension), File.READ) == OK:
				return file.get_buffer(file.get_len())
		var zip_path = "sound/" + (path + extension).to_lower().trim_prefix("sound/")
		var zip = Graphics.sprite_zip_loader.find_zip("zip_files", zip_path)
		if zip != null:
			return Graphics.sprite_zip_loader.read_zip_file(zip, zip_path)
	return PoolByteArray()

func load_bank_sound(id):
	var bank = File.new()
	if id <= 0 or bank.open(game_directory.plus_file("sound/sound.dat"), File.READ) != OK:
		return null
	bank.seek_end(-4)
	bank.seek(bank.get_32() + BANK_HEADER_SIZE + 32) # The first two directories are unused
	var entries_offset = bank.get_32()
	var data_offset = bank.get_32()
	if id >= bank.get_32() / BANK_ENTRY_SIZE:
		return null
	bank.seek(entries_offset + id * BANK_ENTRY_SIZE + 18) # Skip the file name
	var offset = bank.get_32()
	bank.get_32() # Sample rate, always 0
	var size = bank.get_32()
	bank.seek(data_offset + offset)
	return decode(bank.get_buffer(size))

func decode(bytes): # KeeperFX also ignores the file extension
	if bytes.size() < 44:
		return null
	var header = bytes.subarray(0, 7).get_string_from_ascii()
	if header.begins_with("RIFF"):
		return decode_wav(bytes)
	var sound
	if header.begins_with("OggS"):
		sound = AudioStreamOGGVorbis.new()
	elif header == "BMU V1.0": # An .mp3 with an extra header
		return decode(bytes.subarray(8, -1))
	elif header.begins_with("ID3") or bytes[0] == 0xFF:
		sound = AudioStreamMP3.new()
	else:
		return null
	sound.data = bytes
	return sound

func decode_wav(bytes):
	var sound = AudioStreamSample.new()
	var reader = StreamPeerBuffer.new()
	reader.data_array = bytes
	var position = 12
	while position + 8 <= bytes.size():
		reader.seek(position)
		var chunk = reader.get_data(4)[1].get_string_from_ascii()
		var size = reader.get_u32()
		if chunk == "fmt ":
			if reader.get_u16() != 1: # Only PCM
				return null
			sound.stereo = reader.get_u16() == 2
			sound.mix_rate = reader.get_u32()
			reader.seek(position + 22)
			sound.format = AudioStreamSample.FORMAT_8_BITS if reader.get_u16() == 8 else AudioStreamSample.FORMAT_16_BITS
		elif chunk == "data":
			var data = bytes.subarray(position + 8, min(position + 8 + size, bytes.size()) - 1)
			if sound.format == AudioStreamSample.FORMAT_8_BITS:
				for i in data.size():
					data[i] = data[i] ^ 0x80 # Godot expects signed samples
			sound.data = data
			return sound
		position += 8 + size
	return null
