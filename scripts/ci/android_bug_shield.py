#!/usr/bin/env python3
"""Compare Android source risks to the frozen 7644f697 audit, offline.

python3 scripts/ci/android_bug_shield.py --repo . --report tests/android_bug_shield/BUG_SHIELD_REPORT.md
"""
from __future__ import annotations

import argparse
from collections import Counter
from dataclasses import dataclass
import hashlib
import os
from pathlib import Path
import re
import sys
from typing import Iterator

PIN = "7644f69752ec270048235ddb0345e8658c7c2b74"
BASELINE = Path(__file__).resolve().parents[2] / "tests/android_bug_shield/audit_7644f697.txt"
FORMATS = {".gd", ".tscn", ".tres", ".json", ".gdshader", ".gdshaderinc"}
# Exact negative fixture, never a blanket exemption for tools/ or tests/.
OPTIONAL = {
    ("scripts/tools/rc16/sec23_checks.gd", "res://content/not_there.json"),
    ("scripts/tools/rc16/s28_attack_cases.gd", "res://data/no_such_file.json"),
    ("scripts/tools/rc16/s29_attack_cases.gd", "res://data/not_a_file.json"),
    ("scripts/tools/_asset_check.gd", "res://build/rewarded_android_source.zip"),
}
# These are output destinations (screenshots, logs, packaging), not game inputs.
TOOL_OUTPUTS = frozenset("""
.qa_logs/frames/ .qa_logs/b10_verify/ .qa_logs/b9_turntable.png .qa_logs/sweep/
.qa_logs/loop_frames/ .qa_logs/pt_state.json docs/stills/ docs/stills/density/
docs/stills/final/ docs/stills/playthrough/ docs/stills/polish/ docs/stills/mega_release/
docs/stills/terminal docs/stills/retention/ docs/stills/tzverify/ docs/stills/rc16_f1_raw
docs/stills/gui/ docs/shots/gameplay_shot.png docs/MENU_SCREENSHOT.png
store/screenshots/ store/screenshots/recipes/ build/ tools/autopilot_report
assets/art/shot_game.png assets/art/shot_game_3d.png assets/art/shot_menu.png assets/art/shot_menu_3d.png
""".split())
STRING = r"""(?:"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')"""
QUOTED = re.compile(STRING)
LEX = re.compile(r'"""[\s\S]*?"""|' + "'''[\\s\\S]*?'''" + "|" + STRING + r"|#[^\n]*")
GL_COMMENTS = re.compile(r"/\*[\s\S]*?\*/|//[^\n]*")
RESOURCE = re.compile(r"""["'](res://[^"'\n]*?)\\?["']""")
CONSTANT = re.compile(r"""\bconst\s+(\w+)\s*(?::\s*\w*)?\s*=\s*&?["']([^"']+)["']""")
ARG = r"\s*&?(" + STRING + r"|[\w.]+)"
GROUP = re.compile(r"\b(add_to_group|call_group|get_first_node_in_group)\s*\(" + ARG)
BUS = re.compile(r"\bEventBus\s*\.\s*(\w+)")
SIGNAL_METHODS = {"connect", "disconnect", "emit_signal", "has_signal", "is_connected"}
# https://docs.godotengine.org/en/stable/tutorials/shaders/shader_reference/shader_functions.html
GL_UNSAFE = re.compile(
    r"\b(?:hint_normal_roughness_texture|[iu]?samplerCubeArray|"
    r"(?:dFd[xy]|fwidth)(?:Coarse|Fine)(?=\s*\()|textureGather(?:Offset|Offsets)?(?=\s*\()|"
    r"image(?:Load|Store|Atomic\w+)(?=\s*\()|atomic(?:Add|Min|Max|Or|And|Xor)(?=\s*\())\b"
)
FUNCTION = re.compile(r"^(?:static\s+)?func\s+(\w+)\s*\(")
ACCESS = re.compile(
    r"(?:(?P<receiver>\b\w+)\.)?\b(?:get_tree|get_node|get_node_or_null|get_parent|"
    r"get_viewport|get_window|get_child|find_child|find_children|add_child|remove_child|"
    r"get_first_node_in_group|call_group|change_scene_to_file|create_timer|"
    r"queue_free|create_tween|grab_focus|show|hide|set_deferred|call_deferred)\s*\(|"
    r"\$(?=[A-Za-z_])|\b(?:global_position|global_transform)\b"
)
SCENE = r"get_tree\(\)\.current_scene"
CREATION = re.compile(r"\b(?:Node(?:2D|3D)?|AudioStreamPlayer(?:2D|3D)?|Tween)\.new\(\)|\bget_tree\(\)\.create_tween\(\)")
ASSIGNMENT = re.compile(r"(\w+)\s*(?::\s*\w*)?\s*=\s*$")
PAUSE = re.compile(r"\bget_tree\(\)\.paused\s*=\s*true\b")


@dataclass(frozen=True, order=True)
class Issue:
    file: str
    line: int
    rule: str
    message: str
    source: str

    def key(self) -> str:
        # A moved line is still the same debt. Count identical sites; duplicating
        # an accepted issue must fail the build.
        data = "\0".join((self.file, self.rule, self.message, self.source))
        return hashlib.sha256(data.encode("utf-8")).hexdigest()[:32]


def files(repo: Path) -> Iterator[Path]:
    for base, dirs, names in os.walk(repo):
        dirs[:] = sorted(d for d in dirs if d not in {".git", ".godot", ".import", ".venv", "__pycache__"})
        for name in sorted(names):
            if Path(name).suffix in FORMATS:
                yield Path(base) / name


def mask(match: re.Match) -> str:
    return re.sub(r"[^\n]", " ", match[0])


def clean(text: str, suffix: str) -> str:
    if suffix == ".gd":
        return LEX.sub(lambda m: mask(m) if m[0].startswith("#") else m[0], text)
    if suffix in {".gdshader", ".gdshaderinc"}:
        return GL_COMMENTS.sub(mask, text)
    if suffix in {".tscn", ".tres"}:
        return re.sub(r"(?m)^[ \t]*;[^\n]*", mask, text)
    return text


def argument(token: str, constants: dict[str, str]) -> str | None:
    return token[1:-1] if token[0] in "\"'" else constants.get(token)


def declarations(text: str, suffix: str, event_bus: bool) -> tuple[set[str], set[str]]:
    signals: set[str] = set()
    groups: set[str] = set()
    if suffix == ".gd":
        constants = dict(CONSTANT.findall(text))
        for match in GROUP.finditer(text):
            if match[1] == "add_to_group":
                name = argument(match[2], constants)
                if name:
                    groups.add(name)
        if event_bus:
            signals.update(re.findall(r"(?m)^\s*signal\s+(\w+)", text))
    elif suffix == ".tscn":
        for names in re.findall(r"\bgroups\s*=\s*\[([^]]*)\]", text):
            groups.update(m[0][1:-1] for m in QUOTED.finditer(names))
    return signals, groups


def wiring(text: str, path: str, signals: set[str], groups: set[str], methods: set[str]) -> Iterator[Issue]:
    constants = dict(CONSTANT.findall(text))
    code = QUOTED.sub(mask, text)
    for match in GROUP.finditer(text):
        if match[1] == "add_to_group" or not code[match.start()].strip():
            continue
        name = argument(match[2], constants)
        if name not in groups:
            line = text.count("\n", 0, match.start()) + 1
            label = f"undeclared group {name}" if name else f"dynamic group {match[2]}"
            yield Issue(path, line, "GROUP", f"{match[1]}: {label}", match[0])
    for match in BUS.finditer(code):
        name = match[1]
        if name in methods and re.match(r"\s*\(", text[match.end():]):
            continue
        if name in SIGNAL_METHODS:
            arg = re.match(r"\s*\(" + ARG, text[match.end():])
            if not arg:
                continue
            name = argument(arg[1], constants) or ("dynamic: " + arg[1])
        elif name in {"get_instance_id", "get_signal_list", "get_signal_connection_list", "get_script", "is_inside_tree"}:
            continue
        if name not in signals:
            line = text.count("\n", 0, match.start()) + 1
            yield Issue(path, line, "EVENT_BUS", f"undeclared signal {name}", match[0])


def resources(repo: Path, path: str, text: str) -> Iterator[Issue]:
    # Recover adjacent literals, e.g. "res://" + "sub/file.tscn".
    joined = re.sub(r"""(?<=[^\\])["'][ \t]*\+[ \t]*["']""", "", text.replace("\\/", "/"))
    for match in RESOURCE.finditer(joined):
        address = match[1].split("::", 1)[0]
        value = address[6:]
        if not value or (path, address) in OPTIONAL:
            continue
        if path.startswith(("tools/", "scripts/tools/")) and value in TOOL_OUTPUTS:
            continue
        if any(token in value for token in ("%s", "%d", "%0", "{", "*")):
            continue
        if re.match(r"\s*\+", joined[match.end():]) and not value.endswith("/"):
            continue  # not a complete literal
        target = repo / value
        if ".." in Path(value).parts or not target.exists():
            line = joined.count("\n", 0, match.start()) + 1
            yield Issue(path, line, "RESOURCE", f"missing {address}", match[0])


@dataclass(frozen=True)
class Statement:
    number: int
    indent: int
    code: str


def functions(text: str) -> Iterator[tuple[str, list[Statement]]]:
    scope = "<class>"
    body: list[Statement] = []
    for number, line in enumerate(text.expandtabs(4).splitlines(), 1):
        code = line.strip()
        if not code:
            continue
        start = FUNCTION.match(code)
        if start:
            yield scope, body
            scope, body = start[1], []
            code = re.sub(r"^.*?\)\s*(?:->\s*[\w\[\]]+)?\s*:", "", code).strip()
            if not code:
                continue
        body.append(Statement(number, len(line) - len(line.lstrip()), code))
    yield scope, body


def protected(body: list[Statement], i: int, token: str, start: int = 0) -> bool:
    """Allow guards on the use, enclosing conditions and early-return guards."""
    is_self = token == "self"
    token = rf"(?<!\w)(?:{token})(?!\w)"
    valid = rf"is_instance_valid\(\s*{token}\s*\)"
    if is_self:
        valid = rf"(?:{valid}|(?:self\.)?is_inside_tree\(\))"
    positive = rf"(?:{valid}|{token}\s*!=\s*null|null\s*!=\s*{token}|(?:if|and|while)\s+{token}\s*(?=:|and\b|else\b))"
    negative = rf"(?:not\s+{valid}|{token}\s*==\s*null|null\s*==\s*{token}|not\s+{token}(?=\s*:))"
    use = body[i]
    if re.search(positive, use.code) or re.search(negative + r"\s+or\b", use.code):
        return True
    depth = use.indent
    for j in range(i - 1, start - 1, -1):
        prev = body[j]
        if prev.indent > depth:
            continue
        if prev.code.startswith(("if ", "while ", "elif ")):
            if prev.indent < depth and re.search(positive, prev.code) and "not " not in prev.code:
                return True
            stops = re.search(r":\s*(return|break|continue)\b", prev.code)
            if not stops and j + 1 < i and body[j+1].indent > prev.indent:
                for step in body[j+1:i]:
                    if step.indent <= prev.indent:
                        break
                    if step.indent == body[j+1].indent and re.match(r"(return|break|continue)\b", step.code):
                        stops = True
                        break
            if stops and re.search(negative, prev.code):
                return True
        depth = min(depth, prev.indent)
    return False


def orphan(code: str, creation: re.Match, tail: str) -> bool:
    prefix = code[:creation.start()]
    if re.search(r"\breturn\s*$|add_child(?:\.call_deferred)?\(\s*$", prefix):
        return False
    tween = "tween" in creation[0].lower()
    if tween and ".bind_node(" in code[creation.end():]:
        return False
    match = ASSIGNMENT.search(prefix)
    if not match:
        return True
    var = re.escape(match[1])
    owner = rf"\b{var}\.(?:bind_node|kill)\(" if tween else (
        rf"(?:\badd_child(?:\.call_deferred)?\(\s*{var}\b|\b{var}\.(?:free|queue_free)\()"
    )
    return not re.search(rf"{owner}|\breturn\s+{var}\b", tail)


def lifecycle(text: str, path: str) -> Iterator[Issue]:
    # Keep a placeholder at the original column; otherwise a quoted
    # match arm appears more deeply nested than its body.
    code = LEX.sub(lambda m: "0" + mask(m)[1:], text)
    restores = re.findall(r"\b(\w+)\s*:?=\s*get_tree\(\)\.paused\b", code)
    releases_pause = re.search(r"get_tree\(\)\.paused\s*=\s*false\b", code) or any(
        re.search(rf"get_tree\(\)\.paused\s*=\s*{re.escape(name)}\b", code) for name in restores
    )
    for scope, body in functions(code):
        last_await: int | None = None
        previous_yield = 0
        aliases: dict[str, int] = {}
        for i, statement in enumerate(body):
            line = statement.code

            def problem(rule: str, detail: str, source: str = line) -> Issue:
                return Issue(path, statement.number, rule, f"{scope}: {detail}", source)

            for creation in CREATION.finditer(line):
                tail = "\n".join(row.code for row in body[i+1:])
                if orphan(line, creation, tail):
                    yield problem("OWNER", f"no attachment, disposal or transfer for {creation[0]}")
            if PAUSE.search(line) and not releases_pause:
                yield problem("PAUSE", "no matching unpause in script")
            if re.search(SCENE + r"\s*\.", line) and not protected(body, i, SCENE, previous_yield):
                yield problem("SCENE", "unchecked current_scene member access")
            alias = re.search(rf"\b(\w+)\s*(?::\s*\w*)?\s*=\s*{SCENE}(?!\.)\b", line)
            if alias:
                aliases[alias[1]] = i
            for name, assigned in list(aliases.items()):
                if i == assigned:
                    continue
                if re.search(rf"\b{name}\s*=(?!=)", line):
                    aliases.pop(name)
                elif re.search(rf"\b{name}\.", line) and not protected(body, i, name, max(assigned, previous_yield)):
                    yield problem("SCENE", f"unchecked current_scene alias {name}")
                    aliases.pop(name)  # report the first unsafe use of each assignment
            if last_await is not None and statement.indent < body[last_await].indent:
                # Cases of match and arms of if/else are mutually exclusive.
                if line.endswith(":") and (line.startswith(("else", "elif ")) or
                        any(r.indent < statement.indent and r.code.startswith("match ") for r in body[:i])):
                    last_await = None
            if last_await is not None or scope == "_exit_tree":
                for call in ACCESS.finditer(line):
                    receiver = call["receiver"] or "self"
                    if last_await is not None:
                        origin = body[last_await]
                        guarded = protected(body, i, receiver, last_await + 1)
                        if not guarded and receiver != "self":
                            guarded = protected(body, i, "self", last_await + 1)
                        if not guarded:
                            yield problem("ASYNC", f"{call[0]} after await without lifetime guard", origin.code + "\n" + line)
                            last_await = None
                    if scope == "_exit_tree" and call[0] == "get_tree(":
                        assigned_tree = re.search(r"\b(\w+)\s*:?=\s*get_tree\(\)$", line)
                        if assigned_tree and i+1 < len(body) and protected(body, i+1, assigned_tree[1], i):
                            continue
                    if scope == "_exit_tree" and call[0] != "queue_free(" and not protected(body, i, receiver):
                        yield problem("EXIT", f"{call[0]} during teardown without lifetime guard")
                    if last_await is None:
                        break
            if re.search(r"\bawait\b", line):
                last_await = i
                previous_yield = i + 1


def scan(repo: Path) -> tuple[Counter, list[Issue]]:
    sources: dict[str, str] = {}
    counts: Counter = Counter()
    signals: set[str] = set()
    groups: set[str] = set()
    methods: set[str] = set()
    config = repo / "project.godot"
    bus = re.search(r'(?m)^EventBus="\*?res://([^"]+)"', config.read_text("utf-8")) if config.is_file() else None
    for file in files(repo):
        path = file.relative_to(repo).as_posix()
        text = clean(file.read_text("utf-8-sig"), file.suffix)
        sources[path] = text
        counts[file.suffix] += 1
        is_bus = path == bus[1] if bus else file.name == "event_bus.gd"
        if is_bus:
            methods.update(re.findall(r"(?m)^\s*(?:static\s+)?func\s+(\w+)\s*\(", text))
        sig, names = declarations(text, file.suffix, is_bus)
        signals.update(sig)
        groups.update(names)
    findings: list[Issue] = []
    for path, text in sources.items():
        suffix = Path(path).suffix
        if suffix in {".gdshader", ".gdshaderinc"}:
            for line, code in enumerate(text.splitlines(), 1):
                for hit in GL_UNSAFE.finditer(code):
                    findings.append(Issue(path, line, "GLES3", hit[0].strip(), code.strip()))
        else:
            findings.extend(resources(repo, path, text))
            if suffix == ".gd":
                findings.extend(wiring(text, path, signals, groups, methods))
                findings.extend(lifecycle(text, path))
    return counts, sorted(findings)


def classify(findings: list[Issue], baseline: Counter) -> dict[str, list[Issue]]:
    remaining = baseline.copy()
    results: dict[str, list[Issue]] = {"BLOCKER": [], "EXISTING_AUDIT": []}
    for issue in findings:
        key = issue.key()
        if remaining[key] > 0:
            remaining[key] -= 1
            results["EXISTING_AUDIT"].append(issue)
        else:
            results["BLOCKER"].append(issue)
    return results


def render(counts: Counter, results: dict[str, list[Issue]]) -> str:
    out = [
        "# Android bug shield", "",
        f"Pinned audit: **{PIN}**. New findings fail CI. Line numbers refer to this checkout.", "",
        "Scanned: " + ", ".join(f"{counts[k]} {k}" for k in sorted(counts)) + ".", "",
        "Each site is compared by path, rule, function and evidence, including duplicate counts. "
        "The frozen ledger is not updated by a run. Existing sites remain visible for review.", "",
        "Lifecycle findings are source-level risks, not confirmed crashes. "
        "The scan checks literal resource paths (not runtime interpolation), local ownership and guards, "
        "project-wide signal/group declarations and known incompatible shader tokens. "
        "Runtime order, indirect aliases, driver behavior and all-path cleanup require integration testing.", "",
    ]
    for label, issues in results.items():
        out += [f"## {label}: {len(issues)}", ""]
        if not issues:
            out += ["None.", ""]
            continue
        by_rule = Counter(item.rule for item in issues)
        out += [", ".join(f"{key}: {by_rule[key]}" for key in sorted(by_rule)), ""]
        for item in issues:
            out.append(f"- {item.file}:{item.line} [{item.rule}] {item.message}")
        out.append("")
    return "\n".join(out)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=Path("."))
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    try:
        repo = args.repo.resolve(strict=True)
        if not (repo / "project.godot").is_file():
            parser.error("expected a Godot project in --repo")
        ledger = BASELINE.read_text("utf-8").splitlines()
        if not ledger or ledger[0] != PIN or any(not re.fullmatch("[0-9a-f]{32}", k) for k in ledger[1:]):
            parser.error("invalid frozen audit ledger")
        counts, findings = scan(repo)
        if not counts[".gd"]:
            parser.error("no scripts found")
        results = classify(findings, Counter(ledger[1:]))
        report = render(counts, results)
        if args.report:
            args.report.parent.mkdir(parents=True, exist_ok=True)
            args.report.write_text(report, encoding="utf-8", newline="\n")
        else:
            print(report)
        print(f"ANDROID_BUG_SHIELD files={sum(counts.values())} " + " ".join(
            f"{label}={len(items)}" for label, items in results.items()))
        return int(bool(results["BLOCKER"]))
    except (OSError, UnicodeError) as exc:
        print(f"android_bug_shield: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")
    sys.exit(main())
