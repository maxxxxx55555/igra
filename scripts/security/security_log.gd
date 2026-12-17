extends RefCounted
## Local diagnostic history. The installation key and path-specific authentication
## isolate this log from the profile. No shared log password or store identifiers.

const PATH := "user://security.log"
const MAX_ENTRIES: int = 50
const MAX_BYTES := 32768

static func record(kind: String, detail: String, path: String = PATH) -> void:
	var entries: Array = read(path)
	entries.append({"t": Time.get_unix_time_from_system(), "kind": kind.left(64), "detail": detail.left(256)})
	if entries.size() > MAX_ENTRIES:
		entries = entries.slice(entries.size() - MAX_ENTRIES)
	var bytes := JSON.stringify(entries).to_utf8_buffer()
	while bytes.size() > MAX_BYTES and entries.size() > 1:
		entries.pop_front()
		bytes = JSON.stringify(entries).to_utf8_buffer()
	if bytes.size() <= MAX_BYTES:
		SecurityVault.write_checkpoint(path, bytes)


static func read(path: String = PATH) -> Array:
	if not SecurityVault.has_checkpoint(path):
		return []
	var raw := SecurityVault._checkpoint_bytes(path, 0)
	if raw.is_empty() or raw.size() > MAX_BYTES:
		return []
	var parsed: Variant = JSON.parse_string(raw.get_string_from_utf8())
	return parsed as Array if parsed is Array and parsed.size() <= MAX_ENTRIES else []
