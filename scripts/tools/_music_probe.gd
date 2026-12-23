extends Node
## Probe the required catalog even if a file has disappeared from disk.
const MUSIC_DIR := "res://assets/audio/music/"
const REQUIRED := [
	"cue_death", "cue_first_light", "cue_grid_cascade", "cue_victory",
	"gas_station", "hospital", "layer_action", "layer_dark", "layer_lit",
	"layer_threat_high", "layer_threat_low", "music_battle", "music_boss_dark_p1",
	"music_boss_dark_p2", "music_boss_dark_p3", "music_combat", "music_tension",
	"music_victory", "police", "power_station", "school", "scott_buckley_hymn",
	"scott_buckley_moonlight", "substation", "suburbs", "warehouses",
]

func _ready() -> void:
	var passed := 0
	for track: String in REQUIRED:
		if _probe(track):
			passed += 1
	var failures := REQUIRED.size() - passed
	print("[music-probe] %d/%d fails=%d" % [passed, REQUIRED.size(), failures])
	get_tree().quit(0 if failures == 0 else 1)

func _probe(track: String) -> bool:
	var path := MUSIC_DIR + track + ".ogg"
	if not ResourceLoader.exists(path):
		printerr("[music-probe] missing ", path)
		return false
	# Avoid inheriting or changing loop flags on cached resources used by the game.
	var stream := ResourceLoader.load(path, "AudioStream", ResourceLoader.CACHE_MODE_IGNORE) as AudioStream
	if not (stream is AudioStreamOggVorbis or stream is AudioStreamWAV):
		printerr("[music-probe] invalid stream ", path)
		return false
	var duration := stream.get_length()
	var imported_loop := _loops(stream)
	# MusicManager applies looping at runtime. Stings and victory must end naturally.
	var bed := not track.begins_with("cue_") and track != "music_victory"
	if bed:
		MusicDirector._force_loop(stream)
	var loops := _loops(stream)
	var valid := is_finite(duration) and duration > 0.0 and loops == bed
	print("[m] %s %s len=%.2fs imported_loop=%s runtime_loop=%s %s" % [
		track, stream.get_class(), duration, imported_loop, loops, "PASS" if valid else "FAIL"])
	return valid

func _loops(stream: AudioStream) -> bool:
	if stream is AudioStreamOggVorbis:
		return (stream as AudioStreamOggVorbis).loop
	return (stream as AudioStreamWAV).loop_mode != AudioStreamWAV.LOOP_DISABLED
