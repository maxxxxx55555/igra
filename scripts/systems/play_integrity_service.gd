extends Node
## Offline builds have no backend to verify Play Integrity attestations.

signal integrity_checked(result: Dictionary)

func request_integrity_token(nonce: String = "") -> void:
	integrity_checked.emit({
		"verdict": "STUB_NO_SERVER",
		"platform": OS.get_name(),
		"has_real_attestation": false,
		"allows_remote_actions": false,
		"nonce": nonce,
	})

func is_available() -> bool:
	return false
