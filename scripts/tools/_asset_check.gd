extends Node
## Проверка ассетов: иконки предметов подключены, генераторы звука дают непустой поток.

var _fails: int = 0

func _ready() -> void:
	await get_tree().process_frame
	_check_icons()
	_check_audio()
	_check_sfx_bank()
	_check_music()
	_check_app_icon()
	print("[asset-check] DONE fails=", _fails)
	# Гейт всегда выходил с кодом 0, поэтому в CI не мог ничего провалить.
	get_tree().quit(0 if _fails == 0 else 1)

## S9.2/S9.3: per-surface footsteps + monster cues must exist and be non-empty.
## Reads the actual sample names from FootstepSystem.MATERIALS / each monster's
## _set_cues() call sites (via the same literal file names) so this tests what
## the game really loads, not a frozen snapshot of an old naming convention.
func _check_sfx_bank() -> void:
	var surfaces := ["asphalt_dry", "asphalt_wet", "concrete", "wood", "metal", "puddle", "glass"]
	var fs = load("res://scripts/systems/footstep_system.gd").new()
	var missing: Array = []
	var sample_names: Array = []
	for s in surfaces:
		var sample: String = String(fs.MATERIALS.get(s, {}).get("sample", "step_" + s))
		sample_names.append(sample)
		if BaseMonster.cue_path(sample).is_empty():
			missing.append(sample)
	_ok(missing.is_empty(), "S9.2 шаги по поверхностям (%d/%d)%s" % [
		surfaces.size() - missing.size(), surfaces.size(),
		"" if missing.is_empty() else " нет: " + ", ".join(missing)])
	_ok(ResourceLoader.exists("res://assets/audio/sfx/step_clank.ogg"), "S9.2 лязг для тяжёлого груза")

	# monster_id -> cue file, mirrors each monster script's _set_cues() call.
	var cues := ["monster_shadow_click", "monster_crawler_scrape", "monster_watcher_breath",
		"mon_watcher_scream", "mon_hunter_roar", "monster_destroyer_hum"]
	var cue_missing: Array = []
	for c in cues:
		if BaseMonster.cue_path(c).is_empty():
			cue_missing.append(c)
	_ok(cue_missing.is_empty(), "S9.3 звуки монстров (%d/%d)%s" % [
		cues.size() - cue_missing.size(), cues.size(),
		"" if cue_missing.is_empty() else " нет: " + ", ".join(cue_missing)])

	# Sample data must be non-empty, else playback is silent.
	var empty: Array = []
	for n in (sample_names + cues):
		var p: String = BaseMonster.cue_path(n)
		if not p.is_empty():
			var w := load(p) as AudioStream
			if w == null or w.get_length() < 0.005:
				empty.append(n)
	_ok(empty.is_empty(), "все новые WAV непустые%s" % ("" if empty.is_empty() else " пустые: " + ", ".join(empty)))

	# play_cue() now force-disables loop_mode before playback regardless of
	# what's baked into the source WAV (see base_monster.gd comment — a
	# looping AudioStreamPlayer3D never fires .finished, so it never frees;
	# that was a real leak). Source-file loop flags are no longer a
	# requirement, so there's nothing to assert here anymore.

	# FootstepSystem must map every generated surface.
	var unmapped: Array = []
	for s in surfaces:
		if not fs.MATERIALS.has(s):
			unmapped.append(s)
	_ok(unmapped.is_empty(), "FootstepSystem знает все поверхности%s" % ("" if unmapped.is_empty() else " нет: " + ", ".join(unmapped)))
	fs.free()

func _ok(cond: bool, what: String) -> void:
	if cond:
		print("[asset-check] OK  ", what)
	else:
		_fails += 1
		print("[asset-check] FAIL ", what)

func _check_icons() -> void:
	var ids: Array = ItemDatabase.all_ids()
	_ok(ids.size() > 0, "ItemDatabase заполнен (%d предметов)" % ids.size())
	var with_icon: int = 0
	var missing: Array = []
	for id in ids:
		var item: ItemData = ItemDatabase.get_item(id)
		if item != null and item.icon != null:
			with_icon += 1
		else:
			missing.append(String(id))
	_ok(missing.is_empty(), "у всех предметов есть icon (%d/%d)%s" % [with_icon, ids.size(),
		"" if missing.is_empty() else " нет: " + ", ".join(missing)])

	# Иконки на диске для всех .tres в data/items
	var d := DirAccess.open("res://data/items")
	var no_png: Array = []
	if d:
		d.list_dir_begin()
		var f := d.get_next()
		while f != "":
			if f.ends_with(".tres"):
				var iid := f.get_basename()
				# The item database loads .webp first and falls back to .png; check the same two
				# paths so the gate follows the shipped icon format instead of a stale .png one.
				var has_icon := ResourceLoader.exists("res://assets/textures/items/%s.webp" % iid)
				if not has_icon:
					has_icon = ResourceLoader.exists("res://assets/textures/items/%s.png" % iid)
				if not has_icon:
					no_png.append(iid)
			f = d.get_next()
		d.list_dir_end()
	_ok(no_png.is_empty(), "PNG есть для всех предметов%s" % ("" if no_png.is_empty() else " нет: " + ", ".join(no_png)))

	# draw_icon отдаёт текстуру, а не векторную заглушку
	var icons := preload("res://scripts/ui/item_icons.gd")
	for id: StringName in ItemDatabase.ICON_ALIASES:
		var item: ItemData = ItemDatabase.get_item(id)
		var original := ItemDatabase.ICON_DIR + String(id) + ".webp"
		var shared := ItemDatabase.icon_webp_path(id)
		var digest := FileAccess.get_sha256(original)
		var same_bytes := not digest.is_empty() and digest == FileAccess.get_sha256(shared)
		var host := Control.new()
		icons.draw_icon(host, id, 32.0)
		var sprite := host.get_node_or_null("IconTex_" + String(id)) as TextureRect
		var matches := item != null and item.id == id and item.icon != null and item.icon.resource_path == shared
		_ok(same_bytes and matches and sprite != null and sprite.texture == item.icon, "Shared icon for %s" % id)
		host.free()
	for probe_id in ["battery", "gear", "serum", "blueprint_backpack_slots"]:
		var host := Control.new()
		add_child(host)
		icons.draw_icon(host, StringName(probe_id), 32.0)
		var has_tex := false
		for c in host.get_children():
			if c is TextureRect and (c as TextureRect).texture != null:
				has_tex = true
		_ok(has_tex, "draw_icon(%s) рисует спрайт" % probe_id)
		host.queue_free()

func _check_audio() -> void:
	var gens: Array = ["_gen_pickup", "_gen_coin", "_gen_success", "_gen_fanfare",
		"_gen_chime", "_gen_powerup", "_gen_error", "_gen_thud", "_gen_boom"]
	for g in gens:
		_ok(AudioManager.has_method(g), "AudioManager.%s есть" % g)
	var s: AudioStream = AudioManager.call("_gen_pickup")
	_ok(s != null and (s as AudioStreamWAV).data.size() > 0, "_gen_pickup даёт непустой WAV")

	# Событийные хуки подключены
	_ok(EventBus.item_picked_up.get_connections().size() > 0, "item_picked_up озвучен")
	_ok(EventBus.puzzle_solved.get_connections().size() > 0, "puzzle_solved озвучен")
	_ok(EventBus.achievement_unlocked.get_connections().size() > 0, "achievement_unlocked озвучен")
	_ok(EventBus.player_damaged.get_connections().size() > 0, "player_damaged озвучен")

## Музыка: все треки на диске, импортированы, зациклены; эмбиент меняется по району.
func _check_music() -> void:
	var moods: Dictionary = MusicDirector.TRACKS
	var missing: Array = []
	for m in moods:
		var p: String = moods[m]
		if not ResourceLoader.exists(p):
			missing.append(p.get_file())
	_ok(missing.is_empty(), "все треки настроений на диске%s" % ("" if missing.is_empty() else " нет: " + ", ".join(missing)))

	var no_import: Array = []
	for m in moods:
		var p: String = moods[m]
		if not FileAccess.file_exists(p + ".import"):
			no_import.append(p.get_file())
	for table in [MusicDirector.AMBIENCE_DARK_BY_DISTRICT, MusicDirector.AMBIENCE_LIT_BY_DISTRICT]:
		for d in table.values():
			if not FileAccess.file_exists(String(d) + ".import"):
				no_import.append(String(d).get_file())
	_ok(no_import.is_empty(), "треки импортированы (попадут в APK)%s" % ("" if no_import.is_empty() else " нет: " + ", ".join(no_import)))

	## .import не в репозитории (см. .gitignore) - на свежем клоне loop_mode/
	## loop ВСЕГДА сбрасывается на дефолт при реимпорте, поэтому проект
	## принципиально не полагается на запечённый флаг: MusicDirector.
	## _force_loop() форсирует цикл в коде при каждой загрузке. Проверка
	## должна отражать РЕАЛЬНОЕ поведение рантайма, а не сырой .import-дефолт -
	## иначе она гарантированно красная на чистом клоне независимо от формата.
	var not_looped: Array = []
	for m in moods:
		var res: Resource = load(moods[m])
		if res is AudioStreamWAV or res is AudioStreamOggVorbis or res is AudioStreamMP3:
			MusicDirector._force_loop(res)
		if res is AudioStreamWAV:
			var wav := res as AudioStreamWAV
			if wav.data.size() == 0:
				not_looped.append(String(moods[m]).get_file() + "(пустой)")
			elif wav.loop_mode != AudioStreamWAV.LOOP_FORWARD:
				not_looped.append(String(moods[m]).get_file() + "(без лупа)")
		elif res is AudioStreamMP3:
			var mp3 := res as AudioStreamMP3
			if mp3.data.size() == 0:
				not_looped.append(String(moods[m]).get_file() + "(пустой)")
			elif not mp3.loop:
				not_looped.append(String(moods[m]).get_file() + "(без лупа)")
		elif res is AudioStreamOggVorbis:
			var ogg := res as AudioStreamOggVorbis
			if ogg.get_length() <= 0.0:
				not_looped.append(String(moods[m]).get_file() + "(пустой)")
			elif not ogg.loop:
				not_looped.append(String(moods[m]).get_file() + "(без лупа)")
		else:
			not_looped.append(String(moods[m]).get_file() + "(не загрузился)")
	_ok(not_looped.is_empty(), "треки непустые и зациклены%s" % ("" if not_looped.is_empty() else ": " + ", ".join(not_looped)))

	var districts: Dictionary = MusicDirector.AMBIENCE_LIT_BY_DISTRICT
	_ok(districts.size() >= 2, "эмбиент задан для %d районов" % districts.size())
	var uniq: Dictionary = {}
	for k in districts:
		uniq[districts[k]] = true
	_ok(uniq.size() >= 2, "районы звучат по-разному (%d уникальных трека)" % uniq.size())
	_ok(EventBus.district_entered.get_connections().size() > 0, "смена района переключает музыку")

	# Реальная подмена трека при входе в район (RESCUE WAVE P2.2: теперь
	# районные ambience-подложки docs/PRODUCTION_BIBLE.md, не общие треки).
	MusicManager._on_district_entered(&"suburbs")
	var suburbs_path: String = MusicManager._ambient_path
	MusicManager._on_district_entered(&"substation")
	var after: String = MusicManager._ambient_path
	_ok(after != suburbs_path and after.ends_with("substation_dark.ogg"), "substation даёт свой эмбиент")
	MusicManager._on_district_entered(&"suburbs")
	_ok(MusicManager._ambient_path == suburbs_path, "возврат в suburbs возвращает трек")

## Иконка приложения: основная + adaptive для Android, привязаны в конфигах.
func _check_app_icon() -> void:
	# Main square icon (512) + the GOLD MASTER v2 adaptive layers (1080,
	# derived from store/icon-512.png by tools/gen_adaptive_icon.py).
	var tex := load("res://assets/ui/icon.png") as Texture2D
	_ok(tex != null, "иконка есть: icon.png")
	if tex != null:
		_ok(tex.get_width() == 512 and tex.get_height() == 512,
			"icon.png размер %dx%d (нужно 512)" % [tex.get_width(), tex.get_height()])
	# store/icon-adaptive/*.png are export-only assets Godot doesn't import,
	# so load() would fail — read the PNG IHDR (bytes 16..24) directly.
	for p in ["res://store/icon-adaptive/foreground_1080x1080.png",
			"res://store/icon-adaptive/background_1080x1080.png"]:
		var f := FileAccess.open(p, FileAccess.READ)
		_ok(f != null, "иконка есть: %s" % p.get_file())
		if f != null:
			var hdr := f.get_buffer(24)
			f.close()
			var w: int = (hdr[16] << 24) | (hdr[17] << 16) | (hdr[18] << 8) | hdr[19]
			var h: int = (hdr[20] << 24) | (hdr[21] << 16) | (hdr[22] << 8) | hdr[23]
			_ok(w == 1080 and h == 1080, "%s размер %dx%d (нужно 1080)" % [p.get_file(), w, h])
	_ok(ProjectSettings.get_setting("application/config/icon", "") == "res://assets/ui/icon.png",
		"project.godot использует icon.png")
	var presets := ConfigFile.new()
	var loaded := presets.load("res://export_presets.cfg") == OK
	_ok(loaded, "export_presets.cfg is readable")
	if not loaded:
		return
	var rewarded_wired := _rewarded_export_wired()
	var android_presets := 0
	for section: String in presets.get_sections():
		if presets.get_value(section, "platform", "") != "Android":
			continue
		android_presets += 1
		var preset_name := String(presets.get_value(section, "name", section))
		var options := section + ".options"
		_ok(presets.get_value(options, "launcher_icons/adaptive_foreground_432x432", "") == "res://store/icon-adaptive/foreground_1080x1080.png"
			and presets.get_value(options, "launcher_icons/adaptive_background_432x432", "") == "res://store/icon-adaptive/background_1080x1080.png",
			"%s adaptive launcher icons are configured" % preset_name)
		_check_android_permissions(presets, options, preset_name, rewarded_wired)
	_ok(android_presets > 0, "Android export presets were checked")


func _check_android_permissions(presets: ConfigFile, options: String, preset_name: String, rewarded_wired: bool) -> void:
	_ok(presets.has_section(options), "%s Android options are present" % preset_name)
	if not presets.has_section(options):
		return
	var enabled_plugins: Variant = presets.get_value(options, "gradle_build/plugins_enabled", null)
	_ok(enabled_plugins is PackedStringArray and enabled_plugins.is_empty(),
		"%s has no additional Gradle plugins that can merge permissions" % preset_name)
	var uses_rewarded_template: bool = presets.get_value(options, "gradle_build/use_gradle_build", false) == true \
		and presets.get_value(options, "gradle_build/android_source_template", "") == "res://build/rewarded_android_source.zip"
	var rewarded := uses_rewarded_template and rewarded_wired
	_ok(not uses_rewarded_template or rewarded, "%s rewarded export template is backed by the native ad integration" % preset_name)
	var allowed := PackedStringArray(["permissions/vibrate"])
	if rewarded:
		allowed.append_array(["permissions/internet", "permissions/access_network_state"])
	for key: String in presets.get_section_keys(options):
		if not key.begins_with("permissions/"):
			continue
		var value: Variant = presets.get_value(options, key)
		if key == "permissions/custom_permissions":
			_ok((value is PackedStringArray or value is String) and value.is_empty(), "%s has no custom permissions" % preset_name)
		else:
			_ok(value is bool and (not value or allowed.has(key)), "%s permission allowlist: %s=%s" % [preset_name, key, value])
	for network_key: String in ["permissions/internet", "permissions/access_network_state"]:
		_ok(presets.get_value(options, network_key, false) == rewarded,
			"%s %s matches its rewarded-ads integration" % [preset_name, network_key])


func _rewarded_export_wired() -> bool:
	var native_root := "res://android/rewarded/"
	var gradle := FileAccess.get_file_as_string(native_root + "dependencies.gradle")
	var native := FileAccess.get_file_as_string(native_root + "MapRewardAds.java")
	var manifest := FileAccess.get_file_as_string(native_root + "manifest-entries.xml")
	var builder := FileAccess.get_file_as_string("res://tools/release/prepare_rewarded_android.py")
	var client := FileAccess.get_file_as_string("res://scripts/economy/map_bonuses.gd")
	var wired := gradle.contains("implementation 'com.google.android.gms:play-services-ads:") \
		and native.contains("class MapRewardAds extends GodotPlugin") and native.contains("RewardedAd.load(") and native.contains("ad.show(") \
		and manifest.contains("org.godotengine.plugin.v2.MapRewardAds") and manifest.contains("com.google.android.gms.ads.APPLICATION_ID") \
		and builder.contains('ROOT / "build/rewarded_android_source.zip"') \
		and builder.contains("apply from: 'rewarded-dependencies.gradle'") \
		and builder.contains("PlayStoreBilling.java") and builder.contains("BILLING_BRIDGE") \
		and builder.contains("rewarded-dependencies.gradle") \
		and client.contains('Engine.get_singleton("MapRewardAds")') and client.contains('_bridge.call("requestReward",')
	var billing := FileAccess.get_file_as_string("res://android/billing/PlayStoreBilling.java")
	var billing_service := FileAccess.get_file_as_string("res://scripts/economy/billing_service.gd")
	wired = wired and billing.contains("enableOneTimeProducts()") \
		and billing.contains("com.android.billingclient.api.BillingClient") \
		and manifest.contains("com.android.vending.BILLING") \
		and manifest.contains("org.godotengine.plugin.v2.PlayStoreBilling") \
		and billing_service.contains('Engine.has_singleton("PlayStoreBilling")')
	return wired and _manifest_only_removes_permissions(manifest)


func _manifest_only_removes_permissions(manifest: String) -> bool:
	var parser := XMLParser.new()
	if parser.open_buffer(manifest.to_utf8_buffer()) != OK:
		return false
	var result := parser.read()
	while result == OK:
		if parser.get_node_type() == XMLParser.NODE_ELEMENT and parser.get_node_name().begins_with("uses-permission"):
			var permission_name := parser.get_named_attribute_value_safe("android:name")
			# Google Play Billing is the one deliberately declared permission.
			if permission_name == "com.android.vending.BILLING":
				continue
			if not parser.has_attribute("tools:node") or parser.get_named_attribute_value("tools:node") != "remove":
				return false
		result = parser.read()
	return result == ERR_FILE_EOF
