"""Isolated negative/positive fixtures for the Android static gate."""
from collections import Counter
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts/ci"))
import android_bug_shield as shield


class ShieldTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.write("project.godot", '[autoload]\nEventBus="*res://events.gd"')
        self.write("events.gd", "signal changed(a)\nfunc helper(): pass\n")

    def write(self, name, code):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(code, encoding="utf-8")

    def findings(self, code):
        self.write("scripts/example.gd", code)
        return shield.scan(self.root)[1]

    def rules(self, code):
        return [x.rule for x in self.findings(code)]

    def test_unguarded_and_guarded_lifetime(self):
        self.assertEqual(self.rules("""
func demo():
    await start
    get_tree().quit()
    await go
    $Child.show()
func _exit_tree():
    get_node("target").hide()
"""), ["ASYNC", "ASYNC", "EXIT"])
        self.assertEqual(self.rules("""
func demo():
    await start
    if not is_inside_tree():
        return
    get_tree().quit()
    await go
    if is_instance_valid(self):
        $Child.show()
func _exit_tree():
    if is_inside_tree():
        get_tree().quit()
"""), [])
        self.assertEqual(self.rules("""
func demo():
    await event
    if is_instance_valid(other):
        other.show()
    get_tree().quit()
"""), ["ASYNC"])

    def test_current_scene_direct_and_alias(self):
        self.assertEqual(self.rules("""
func demo():
    get_tree().current_scene.add_child(player)
    var scene: Node = get_tree().current_scene
    scene.get_node("x")
"""), ["SCENE", "SCENE"])
        self.assertEqual(self.rules("""
func demo():
    if get_tree().current_scene != null:
        get_tree().current_scene.hide()
    var scene := get_tree().current_scene
    if scene == null:
        return
    scene.hide()
func another():
    if get_tree().current_scene == null or get_tree().current_scene.name == "":
        return
"""), [])
        self.assertEqual(self.rules("""
func demo():
    var scene := get_tree().current_scene
    if other == null:
        return
    scene.show()
"""), ["SCENE"])

    def test_pause_node_audio_and_tween(self):
        self.assertEqual(self.rules("""
func open():
    get_tree().paused = true
    var child := Node.new()
    var sound := AudioStreamPlayer.new()
    var anim = Tween.new()
    var other = get_tree().create_tween()
"""), ["PAUSE"] + ["OWNER"] * 4)
        self.assertEqual(self.rules("""
func open():
    var before := get_tree().paused
    get_tree().paused = true
    var child := Node.new()
    add_child.call_deferred(child)
    var sound := AudioStreamPlayer.new()
    sound.queue_free()
    var anim := get_tree().create_tween().bind_node(self)
    var bound := create_tween()
    get_tree().paused = before
"""), [])

    def test_groups_and_signals(self):
        self.write("map.tscn", '[node name="Store" groups=["shop", "merchant"]]')
        self.assertEqual(self.rules("""
const COHORT := &"visible"
func demo():
    add_to_group(COHORT)
    get_tree().call_group("shop", "show")
    get_tree().get_first_node_in_group(COHORT)
    EventBus.changed.emit(3)
    EventBus.connect(&"changed", callback)
    EventBus.helper()
    EventBus.unknown.emit()
    EventBus.emit_signal("absent")
    get_tree().get_first_node_in_group("missing")
    get_tree().call_group("absent", "hide")
"""), ["EVENT_BUS", "EVENT_BUS", "GROUP", "GROUP"])

    def test_paths_and_comments(self):
        self.write("scenes/a.tscn", '; path="res://ignored"\n[ext_resource path="res://bad.gd"]')
        self.write("assets/a.tres", '[ext_resource path="res://bad.tres"]')
        self.write("data/options.json", '{"icon":"res://missing.png","known":"res://events.gd"}')
        issues = self.findings('''# "res://comment.gd"
var comment := "EventBus.bad.emit()"
var text := "res://" + "typo.gd"
var normal := load("res://events.gd")
''')
        self.assertEqual([(x.file, x.line) for x in issues], [
            ("assets/a.tres", 1), ("data/options.json", 1), ("scenes/a.tscn", 2), ("scripts/example.gd", 3)])
        self.assertEqual({x.rule for x in issues}, {"RESOURCE"})

    def test_shader(self):
        self.write("assets/shaders/probe.gdshader", """
// dFdxFine(1.0)
float v = dFdyCoarse(k);
uniform sampler2D normal_buffer : hint_normal_roughness_texture;
float w = dFdx(k); /* fwidthFine(k) */
""")
        self.assertEqual(self.rules(""), ["GLES3", "GLES3"])

    def test_frozen_ledger_counts_duplicates_not_line_moves(self):
        a = self.findings("func demo():\n    EventBus.missing.emit()")[0]
        b = self.findings("\nfunc demo():\n    EventBus.missing.emit()")[0]
        c = self.findings("func demo():\n    EventBus.other.emit()")[0]
        frozen = Counter([a.key()])
        results = shield.classify([b, b, c], frozen)
        self.assertEqual(results, {"EXISTING_AUDIT": [b], "BLOCKER": [b, c]})
        self.assertEqual(frozen, Counter([a.key()]))

    def test_cli_unicode_and_repeated_report(self):
        self.write("scripts/проверка.gd", 'var bad = load("res://фонарь_💡.webp")')
        report = self.root / "audit.md"
        cmd = [sys.executable, shield.__file__, "--repo", str(self.root)]
        reports = []
        for cp in ("cp1251", "cp1252"):
            env = dict(os.environ, PYTHONIOENCODING=cp, PYTHONDONTWRITEBYTECODE="1")
            result = subprocess.run(cmd, env=env, capture_output=True, timeout=10)
            self.assertEqual(result.returncode, 1)
            self.assertEqual(result.stderr, b"")
            self.assertIn("фонарь_💡", result.stdout.decode("utf-8"))
            result = subprocess.run(cmd + ["--report", str(report)], env=env, capture_output=True, timeout=10)
            self.assertEqual(result.returncode, 1)
            self.assertIn(b"BLOCKER=1", result.stdout)
            reports.append(report.read_bytes())
        self.assertEqual(reports[0], reports[1])


if __name__ == "__main__":
    unittest.main()
