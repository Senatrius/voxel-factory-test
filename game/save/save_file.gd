class_name SaveFile
extends RefCounted
## Reads and writes one save file: a Dictionary of plain values, zstd-compressed, behind a small
## header (magic, format version, raw size, MD5 of the compressed data).
##
## Writing never puts the only copy at risk: the new save goes to a temporary file, the old one
## becomes the backup, then the new one takes its place. Reading falls back to the backup when
## the file is missing or damaged. Objects are never decoded, so a save file can't run code.

enum Result { OK, MISSING, DAMAGED, TOO_NEW }

const MAGIC := 0x56535947 # "GYSV"
## Raise when the data's layout changes in a way get(key, default) can't absorb, and add the
## step from the old layout to _migrate().
const VERSION := 2
## Refuse to unpack more than this (bytes): a damaged size field.
const MAX_SIZE := 256 * 1024 * 1024

var path: String


func _init(p_path: String) -> void:
	path = p_path


func get_backup_path() -> String:
	return path + ".bak"


func exists() -> bool:
	return FileAccess.file_exists(path) or FileAccess.file_exists(get_backup_path())


## Writes `data`. Safe on a worker thread.
func write(data: Dictionary) -> Error:
	var raw := var_to_bytes(data)
	var packed := raw.compress(FileAccess.COMPRESSION_ZSTD)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_32(MAGIC)
	file.store_32(VERSION)
	file.store_64(raw.size())
	file.store_buffer(_digest(packed))
	file.store_64(packed.size())
	file.store_buffer(packed)
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK:
		return error
	# A damaged file must not replace a good backup.
	if FileAccess.file_exists(path) and _read(path, {}) == Result.OK:
		error = DirAccess.rename_absolute(path, get_backup_path())
		if error != OK:
			return error
	return DirAccess.rename_absolute(temporary, path)


## Reads the save into `out`, from the backup if need be.
func read(out: Dictionary) -> Result:
	var result := _read(path, out)
	if result == Result.OK or result == Result.TOO_NEW:
		return result
	if result == Result.DAMAGED:
		push_warning("Save file %s is damaged; trying the backup" % path)
	var backup := _read(get_backup_path(), out)
	return result if backup == Result.MISSING else backup


## Puts the save and its backup aside (a new game): nothing is lost by a wrong click.
func set_aside() -> void:
	if FileAccess.file_exists(path):
		DirAccess.rename_absolute(path, path + ".old")
	elif FileAccess.file_exists(get_backup_path()):
		DirAccess.rename_absolute(get_backup_path(), path + ".old")
	if FileAccess.file_exists(get_backup_path()):
		DirAccess.remove_absolute(get_backup_path())


static func _read(from: String, out: Dictionary) -> Result:
	if not FileAccess.file_exists(from):
		return Result.MISSING
	var file := FileAccess.open(from, FileAccess.READ)
	if file == null or file.get_length() < 40 or file.get_32() != MAGIC:
		return Result.DAMAGED
	var version := file.get_32()
	if version > VERSION:
		return Result.TOO_NEW
	var raw_size := file.get_64()
	var digest := file.get_buffer(16)
	var packed_size := file.get_64()
	if raw_size <= 0 or raw_size > MAX_SIZE or packed_size != file.get_length() - file.get_position():
		return Result.DAMAGED
	var packed := file.get_buffer(packed_size)
	if _digest(packed) != digest:
		return Result.DAMAGED
	var data: Variant = bytes_to_var(packed.decompress(raw_size, FileAccess.COMPRESSION_ZSTD))
	if not data is Dictionary:
		return Result.DAMAGED
	out.assign(_migrate(data, version))
	return Result.OK


## Brings data of an older version up to date, one version at a time.
static func _migrate(data: Dictionary, version: int) -> Dictionary:
	if version < 2:
		# The yard was laid out anew: what stood where means nothing in it. Money, slag, upgrades
		# and unlocks stay; the level starts fresh.
		data.erase("worlds")
	return data


static func _digest(bytes: PackedByteArray) -> PackedByteArray:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_MD5)
	hashing.update(bytes)
	return hashing.finish()
