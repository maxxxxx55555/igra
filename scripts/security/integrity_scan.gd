extends RefCounted
## The generator normalizes content JSON but records raw source-file hashes
## separately. Compiled/export-remapped scripts cannot be compared to source bytes.
const MANIFEST := "res://data/integrity_manifest.json"
const LIMIT := 4 * 1024 * 1024
const CRITICAL_SCRIPTS: Array[String] = [
	"res://scripts/autoload/SecurityVault" + ".gd", "res://scripts/systems/integrity_guard.gd",
	"res://scripts/security/integrity_scan.gd", "res://scripts/economy/coin_wallet.gd",
	"res://scripts/economy/shop_service.gd", "res://scripts/economy/upgrade_system.gd",
	"res://scripts/world/finale_director.gd", "res://scripts/enemies/boss_3d.gd",
	"res://scripts/overhaul/Wave2DistrictFlow.gd", "res://scripts/inventory/inventory_manager.gd",
	"res://scripts/player/player_3d.gd", "res://scripts/systems/endings_manager.gd",
]


static func _path_ok(path: Variant) -> bool:
	return path is String and path.begins_with("res://") and not path.contains("..") \
		and not path.trim_prefix("res://").contains(":") and not path.contains("\\") \
		and path == path.simplify_path()


static func _digest_ok(digest: Variant) -> bool:
	return digest is String and digest.length() == 64 and digest.is_valid_hex_number(false) and digest == digest.to_lower()


static func mismatches(manifest: Dictionary = {}) -> Array[String]:
	var loaded := manifest.is_empty()
	var document := _load() if loaded else manifest
	var files: Variant = document.get("files")
	if not files is Dictionary or files.is_empty() or files.size() > 8192:
		return ["manifest"]
	var bad: Array[String] = []
	for path: Variant in files:
		if not _path_ok(path) or not _digest_ok(files[path]):
			return ["manifest"]
		if hash_of(path) != String(files[path]):
			bad.append(path)
	if loaded:
		var sources: Variant = document.get("runtime_files")
		if document.get("version") != 1 or document.get("normalization") != "CRLF to LF" or not sources is Dictionary:
			return ["manifest"]
		for path: String in CRITICAL_SCRIPTS:
			# ResourceLoader follows .remap in exported packs. Existence is not
			# a byte-for-byte source verification; that is a build-time gate.
			if not _digest_ok(sources.get(path)) or not ResourceLoader.exists(path, "GDScript"):
				bad.append(path)
	return bad


static func hash_of(path: String) -> String:
	var text := ""
	if FileAccess.file_exists(path):
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null or file.get_length() > LIMIT:
			return ""
		text = file.get_as_text()
	elif path.ends_with(".json") and ResourceLoader.exists(path, "JSON"):
		# Hash only exact original text when the importer retained it, never
		# reserialize a dictionary and call it the hash of the shipped source.
		var json := ResourceLoader.load(path, "JSON") as JSON
		if json == null:
			return ""
		text = json.get_parsed_text()
		if text.is_empty() or text.length() > LIMIT:
			return ""
	else:
		return ""
	return text.replace("\r\n", "\n").sha256_text()


static func _load() -> Dictionary:
	var file := FileAccess.open(MANIFEST, FileAccess.READ)
	if file == null or file.get_length() <= 0 or file.get_length() > LIMIT:
		return {}
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK:
		return {}
	var parsed: Variant = parser.data
	return parsed as Dictionary if parsed is Dictionary else {}
