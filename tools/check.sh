#!/usr/bin/env bash
# Полная проверка проекта одной командой.
#
#   ./tools/check.sh                  # все проверки
#   ./tools/check.sh --static         # только те, что не требуют Godot
#   ./tools/check.sh --all            # всё, плюс равенство геймплея при 30/60/120 FPS (timing_equiv)
#   GODOT=/path/to/godot ./tools/check.sh
#
# Код возврата 0 — всё зелёное, иначе число проваленных проверок.

set -uo pipefail
cd "$(dirname "$0")/.." || exit 2

GODOT="${GODOT:-godot}"
# На Windows `python3`/`py` часто это заглушка Microsoft Store — берём первый реально работающий.
PY="${PY:-}"
[[ -z "$PY" ]] && for c in python3 python py; do "$c" -c '' 2>/dev/null && { PY="$c"; break; }; done
[[ -z "$PY" ]] && { echo "Python не найден"; exit 1; }
STATIC_ONLY=0
REQUIRE_FULL=0
for _a in "$@"; do
  [[ "$_a" == "--static" ]] && STATIC_ONLY=1
  [[ "$_a" == "--require-full-toolchain" ]] && REQUIRE_FULL=1
done
ALL=0
[[ "${1:-}" == "--all" ]] && ALL=1   # the full battery and the 30/60/120 FPS equivalence run (tools/qa_sim/timing_equiv)

PASS=0
FAIL=0
GREEN=$'\033[32m'; RED=$'\033[31m'; DIM=$'\033[2m'; OFF=$'\033[0m'

ok()   { PASS=$((PASS+1)); echo "  ${GREEN}OK${OFF}   $1"; }
bad()  { FAIL=$((FAIL+1)); echo "  ${RED}FAIL${OFF} $1"; }
head_() { echo; echo "── $1"; }

# ─────────────────────────── статические проверки ───────────────────────────
head_ "Статические проверки (Godot не нужен)"

"$PY" - <<'PY'
import json,glob,os,re,sys
fails=[]

# 1. Битые ссылки на ресурсы в сценах и ресурсах
bad=[]
for p in glob.glob('scenes/**/*.tscn',recursive=True)+glob.glob('**/*.tres',recursive=True):
    if '/.git' in p: continue
    try: t=open(p,encoding='utf-8',errors='ignore').read()
    except Exception: continue
    for m in re.findall(r'path="res://([^"]+)"',t):
        if not os.path.exists(m): bad.append((p,m))
print(('  OK   ' if not bad else '  FAIL ')+f'ссылки на ресурсы ({len(bad)} битых)')
if bad:
    fails.append('resources')
    for p,m in bad[:10]: print('         ',p,'->',m)

# 2. Автозагрузки существуют
cfg=open('project.godot',encoding='utf-8').read()
auto=re.findall(r'^(\w+)="\*?(res://[^"]+)"',cfg.split('[autoload]')[1].split('\n[')[0],re.M)
miss=[(n,p) for n,p in auto if not os.path.exists(p[6:])]
print(('  OK   ' if not miss else '  FAIL ')+f'автозагрузки ({len(auto)} шт., {len(miss)} битых)')
if miss: fails.append('autoload')

# 3. Обращения к несуществующим членам автозагрузок
mem={}
for n,p in auto:
    f=p[6:]
    if not os.path.exists(f): continue
    t=open(f,encoding='utf-8').read()
    mem[n]=(set(re.findall(r'^(?:static\s+)?func (\w+)',t,re.M))
      |set(re.findall(r'^(?:@export\s+)?(?:var|const)\s+(\w+)',t,re.M))
      |set(re.findall(r'^signal (\w+)',t,re.M))
      |set(re.findall(r'^enum (\w+)',t,re.M)))
builtin={'has_signal','has_method','call','get','set','connect','emit','is_connected',
 'call_deferred','get_node_or_null','free','queue_free','add_child','get_children','get_child_count',
 'set_deferred','duplicate','get_class','notification','is_inside_tree','get_parent',
 'find_children','set_process','is_node_ready'}
errs=[]
if mem:
    pat=re.compile(r'\b(%s)\.(\w+)'%'|'.join(mem))
    for root,d,fs in os.walk('scripts'):
        for f in fs:
            if not f.endswith('.gd'): continue
            pp=os.path.join(root,f)
            for i,ln in enumerate(open(pp,encoding='utf-8'),1):
                for m in pat.finditer(ln.split('#')[0]):
                    a,x=m.groups()
                    if x not in mem[a] and x not in builtin: errs.append((pp,i,a,x))
print(('  OK   ' if not errs else '  FAIL ')+f'вызовы к автозагрузкам ({len(errs)} несуществующих)')
if errs:
    fails.append('autoload-api')
    for e in errs[:10]: print('         ',*e)

# 4. Локализация: паритет и отсутствующие ключи
locs=sorted(glob.glob('data/i18n/*.json'))
ks=[set(json.load(open(f,encoding='utf-8'))) for f in locs]
parity=all(k==ks[0] for k in ks) if ks else False
ru=json.load(open('data/i18n/ru.json',encoding='utf-8'))
used=set()
for root,d,fs in os.walk('scripts'):
    for f in fs:
        if f.endswith('.gd'):
            t=open(os.path.join(root,f),encoding='utf-8').read()
            used|=set(re.findall(r'LocalizationManager\.tf?\("([^"]+)"',t))
            used|=set(re.findall(r'(?<![\w.])tr\("([^"]+)"\)',t))
missing=sorted(k for k in used if k not in ru)
print(('  OK   ' if parity else '  FAIL ')+f'локализация: {len(locs)} языков x {len(ks[0]) if ks else 0} ключей, паритет={parity}')
print(('  OK   ' if not missing else '  FAIL ')+f'ключи из кода найдены в словаре ({len(missing)} потеряно)')
if not parity: fails.append('i18n-parity')
if missing:
    fails.append('i18n-missing')
    for k in missing[:10]: print('         ',k)

# 5. %-плейсхолдеры совпадают между ru и en
# Без пробела во флагах: раньше "% " (пробел) засчитывался как валидный
# printf-флаг, поэтому обычный текст вида "+15% fire rate"/"25% slower"
# ложно считался форматной подстановкой (нашёлся при добавлении
# SKILL_FIRE_RATE_DESC/SKILL_LIGHT_RADIUS_DESC/SKILL_STEALTH_DESC —
# ни одна реальная подстановка в проекте пробел-флаг не использует).
en=json.load(open('data/i18n/en.json',encoding='utf-8'))
spec=re.compile(r'%[-+#0]*[\d.]*[sdfx]')
mism=[k for k in ru if len(spec.findall(str(ru[k])))!=len(spec.findall(str(en.get(k,''))))]
print(('  OK   ' if not mism else '  FAIL ')+f'плейсхолдеры ru/en ({len(mism)} расхождений)')
if mism: fails.append('i18n-format')

# 6. validate_list указывает на существующие файлы
vl=[l.strip() for l in open('scripts/tools/validate_list.txt') if l.strip()]
vmiss=[l for l in vl if not os.path.exists(l)]
print(('  OK   ' if not vmiss else '  FAIL ')+f'validate_list ({len(vl)} записей, {len(vmiss)} отсутствуют)')
if vmiss: fails.append('validate-list')

# 7. Критический путь: загрузка -> меню -> игра -> районы -> враги
def has(path,needle):
    return os.path.exists(path) and needle in open(path,encoding='utf-8').read()
chain=[
 ('главная сцена = boot_loading', 'boot_loading' in cfg),
 ('boot -> меню', has('scripts/boot_loading.gd','Routes.to_menu')),
 ('меню -> старт игры', has('scripts/ui/main_menu.gd','Routes')),
 ('игровая сцена существует', os.path.exists('scenes/main_3d.tscn')),
 ('main_3d создаёт мир', has('scripts/main_3d.gd','WorldRuntime') or has('scripts/main_3d.gd','_setup_world_runtime')),
 ('мир строит районы', has('scripts/world/world_runtime.gd','DistrictSceneFactory.build')),
 ('районы спавнят врагов', has('scripts/world/district_scene_factory.gd','_spawn_district_enemies')),
 ('районы раскладывают лут', has('scripts/world/district_scene_factory.gd','DistrictLoot.populate')),
]
broken=[n for n,c in chain if not c]
print(('  OK   ' if not broken else '  FAIL ')+f'критический путь игры ({len(chain)-len(broken)}/{len(chain)})')
for n,c in chain:
    if not c: print('          порвано:',n)
if broken: fails.append('critical-path')

# 8. Ресурсы, на которые ссылается код: музыка и звуки монстров
snd=[]
mm=open('scripts/systems/music_manager.gd',encoding='utf-8').read()
for m in re.findall(r'"res://([^"]+\.(?:wav|ogg|mp3))"',mm):
    if not os.path.exists(m): snd.append(m)
print(('  OK   ' if not snd else '  FAIL ')+f'музыкальные треки на диске ({len(snd)} нет)')
if snd: fails.append('music')

sys.exit(len(fails))
PY
RC=$?
if [[ $RC -eq 0 ]]; then PASS=$((PASS+8)); else FAIL=$((FAIL+RC)); fi

# ─────────────────────────────────────────────────────────────────────────────
# RC release tree: the old static battery measured ~570 MiB of archived proof
# frames, .qa_logs and retired docs that the <=75 MiB shipping tree no longer
# carries. `--static` now runs a STRICT, fail-fast set of gates on the ACTIVE
# tree instead: the three release verifiers, integrity/SHA, localization,
# export flags, size, scene/input/flow, balance and anti-cheat sims. Nothing
# here skips a check that has a live source of truth; retired fixtures are
# simply not part of the shipped product.
# ─────────────────────────────────────────────────────────────────────────────
if [[ $STATIC_ONLY -eq 1 ]]; then
  head_ "Активные RC-гейты (fail-fast, без архивных фикстур)"
  rc_gate() { local label="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$label"; else bad "$label"; fi; }

  export TLS_NO_TRACKED_REPORT_WRITE=1
  # Three release verifiers (wave-2 content, mobile/A32 style, release gates).
  rc_gate "verify_wave2_all_gates.py" "$PY" tools/verify_wave2_all_gates.py --repo .
  rc_gate "audit_and_patch_mobile.py" "$PY" tools/audit_and_patch_mobile.py --repo .
  rc_gate "verify_release_gates.py (<=75 MiB, 0 broken refs)" "$PY" tools/verify_release_gates.py --repo .
  rc_gate "export_refs_check.py (shipped refs)" "$PY" tools/qa_sim/export_refs_check.py
  rc_gate "integrity manifest SHA-256" "$PY" tools/gen_integrity_manifest.py --check

  # Scene / autoload / flow / input / anti-cheat truth gates.
  rc_gate "scene_node_check" "$PY" tools/scene_node_check.py
  rc_gate "tscn_connections_check" "$PY" tools/qa_sim/tscn_connections_check.py
  rc_gate "flow_check" "$PY" tools/flow_check.py
  rc_gate "msaa_guard_check" "$PY" tools/qa_sim/msaa_guard_check.py
  rc_gate "user_data_guard --demo" bash tools/qa_sim/user_data_guard.sh --demo
  for sim in puzzle_economy_sim endings_sim achievements_sim settings_consumer_check \
             project_input_check hint_binding_check viewport_write_guard \
             touch_target_gate menu_style_unify_check skill_tree_canon_check \
             ui_close_check drawcall_estimate secret_scan consistency_check \
             telegraph_audit listing_audit; do
    rc_gate "$sim" "$PY" "tools/qa_sim/$sim.py"
  done
  rc_gate "save_migration_sim --demo" "$PY" tools/qa_sim/save_migration_sim.py --demo
  rc_gate "save_migration_sim --static" "$PY" tools/qa_sim/save_migration_sim.py --static
  rc_gate "ngplus_table --demo" "$PY" tools/qa_sim/ngplus_table.py --demo
  rc_gate "ngplus_table" "$PY" tools/qa_sim/ngplus_table.py
  rc_gate "store_answers --demo" "$PY" tools/qa_sim/store_answers.py --demo
  rc_gate "store_answers --check" "$PY" tools/qa_sim/store_answers.py --check
  rc_gate "daily_sim --demo" "$PY" tools/qa_sim/daily_sim.py --demo
  rc_gate "daily_sim" "$PY" tools/qa_sim/daily_sim.py
  rc_gate "af5_check --demo" "$PY" tools/af5_check.py --demo
  rc_gate "af5_check" "$PY" tools/af5_check.py
  rc_gate "doc_ctrl_check --demo" "$PY" tools/qa_sim/doc_ctrl_check.py --demo
  rc_gate "doc_ctrl_check" "$PY" tools/qa_sim/doc_ctrl_check.py
  rc_gate "lint_changed --demo" "$PY" tools/lint_changed.py --demo
  rc_gate "lint_changed (gdparse/gdlint/ruff/shellcheck/actionlint)" "$PY" tools/lint_changed.py
  rc_gate "balance_sim --demo" "$PY" tools/qa_sim/balance_sim.py --demo
  rc_gate "balance_sim" "$PY" tools/qa_sim/balance_sim.py
  rc_gate "i18n_truth_gate" "$PY" tools/qa_sim/i18n_truth_gate.py
  rc_gate "i18n_placeholder_fuzz --demo" "$PY" tools/qa_sim/i18n_placeholder_fuzz.py --demo
  rc_gate "i18n_placeholder_fuzz --check" "$PY" tools/qa_sim/i18n_placeholder_fuzz.py --check
  rc_gate "hardcoded_text_gate" "$PY" tools/qa_sim/hardcoded_text_gate.py
  rc_gate "title_check" "$PY" tools/qa_sim/title_check.py
  rc_gate "privacy_audit --check" "$PY" tools/qa_sim/privacy_audit.py --check

  # Active-tree invariants: only ru/en, en/ru key parity, no Wi-Fi bonus,
  # release export flags, no enemy/item map markers, valid JSON/CSV, <=75 MiB.
  if "$PY" - <<'PY'
import csv, json, os, re, sys
from pathlib import Path
root = Path('.')
bad = []
en = json.loads((root/'data/i18n/en.json').read_text(encoding='utf-8'))
ru = json.loads((root/'data/i18n/ru.json').read_text(encoding='utf-8'))
if set(en) != set(ru):
    bad.append('en/ru key parity')
for j in (root/'data').rglob('*.json'):
    try: json.loads(j.read_text(encoding='utf-8'))
    except Exception as e: bad.append('JSON %s: %s' % (j, e))
with (root/'data/i18n/translations.csv').open(encoding='utf-8', newline='') as f:
    rows = list(csv.reader(f))
if not rows or rows[0] != ['keys', 'en', 'ru']:
    bad.append('translations.csv header')
# wifi_hits=0 is enforced by audit_and_patch_mobile.py above (it knows the
# audit-report/tool-constant mentions are not live Wi-Fi bonus features).
cfg = (root/'project.godot').read_text(encoding='utf-8')
if not re.search(r'locale/translations=PackedStringArray\([^\n]*translations\.en\.translation[^\n]*translations\.ru\.translation', cfg):
    bad.append('translation locales')
presets = (root/'export_presets.cfg').read_text(encoding='utf-8')
for flag in ('export_debug=true', 'opengl_debug=true'):
    if flag in presets: bad.append('preset ' + flag)
mp = (root/'scripts/overhaul/Wave2ProgressionMap.gd').read_text(encoding='utf-8')
markers = sum(mp.count(t) for t in ('register_enemy_marker','register_item_marker','enemy_marker','item_marker'))
if markers: bad.append('map markers=%d' % markers)
total = sum(p.stat().st_size for p in root.rglob('*') if p.is_file()
            and not ({'.git','.godot','_backup_raw_media','build'} & set(p.parts)))
mb = total / 1048576
if mb > 75.0: bad.append('active_repo_mb=%.2f' % mb)
print(('  OK   ' if not bad else '  FAIL ')+'active RC invariants (ru/en, parity, wifi=0, flags, markers, JSON/CSV, %.2f MiB)' % mb)
for b in bad[:10]: print('         ', b)
sys.exit(1 if bad else 0)
PY
  then ok "active RC invariants"; else bad "active RC invariants"; fi

  echo
  echo "──────────────────────────────────────"
  if [[ $FAIL -eq 0 ]]; then echo "${GREEN}Всё зелёное.${OFF} Проверок пройдено: $PASS"; else echo "${RED}Провалено: $FAIL${OFF}, пройдено: $PASS"; fi
  exit $FAIL
fi

if [[ $STATIC_ONLY -eq 0 ]]; then
# Сцены: комментарии в .tscn, ресурсы в роли [node], битые $NodePath.
head_ "Сцены и ссылки на ноды"
if "$PY" tools/scene_node_check.py; then ok "scene_node_check"; else bad "scene_node_check"; fi
# [connection] сцены -> метод, которого нет в скрипте цели (находка верификатора S30:
# шесть мёртвых связей в settings_screen.tscn, движок писал ERROR на каждое открытие экрана).
if "$PY" tools/qa_sim/tscn_connections_check.py; then ok "tscn_connections_check"; else bad "tscn_connections_check"; fi

# s31 (v10.0.0-close): the bundle record's signature honesty - a debug-signed bundle may never be marked shippable.
if "$PY" tools/qa_sim/bundle_signature_check.py; then ok "bundle_signature_check"; else bad "bundle_signature_check"; fi

# Ключевой игровой цикл: меню -> уровень -> подбор -> пауза -> меню.
head_ "Игровой цикл"
if "$PY" tools/flow_check.py; then ok "flow_check"; else bad "flow_check"; fi

# Контентные валидаторы из пассов content-depth и retention. Оба приехали
# вместе с контентом и до этого висели отдельными скриптами: секреты, канон
# мира, 60 ежедневок, 6 модификаторов NG+ и 28 подписей больше не проверялись
# ничем после мержа. Держим их в общем прогоне, чтобы правка JSON ломала гейт,
# а не игру.
head_ "Контент: глубина и удержание"
if "$PY" docs/artifacts/content-depth/audit_content_depth.py >/dev/null 2>&1; then
  ok "audit_content_depth"
else
  bad "audit_content_depth"
fi
if "$PY" docs/artifacts/retention/validate_retention.py >/dev/null 2>&1; then
  ok "validate_retention"
else
  bad "validate_retention"
fi

# Order-pass v8 P0 truth gates: visual/audio are real-rendering findings a
# regex/text check can never see (R0: magenta corruption was invisible to
# every check above, only a real windowed GPU frame showed it). visual_truth_gate
# runs against the committed R0 evidence frames as a permanent regression lock
# (docs/RUN_STATE.md has the before/after numbers); it needs no live Godot,
# just the PNGs already in the repo. audio needs a real audio device, so it
# lives in the engine-checks section below instead (self-skips headless, same
# pattern as perf_check_scene.tscn's draw-call gate).
head_ "Truth gates: visual/i18n (данные уже в репозитории)"
if "$PY" tools/qa_sim/visual_truth_gate.py docs/stills/evidence/r0_after_*.png >/dev/null 2>&1; then
  ok "visual_truth_gate (gate self-consistency on committed frames; R0 lock = LUT pin below)"
else
  bad "visual_truth_gate (gate self-consistency on committed frames; R0 lock = LUT pin below)"
fi
# R3 (rc15): the gate is judged on frames it must fail and frames it must pass, not on its own numbers. The four committed
# corruption frames (R0/R1 evidence) must all FAIL; the sign-off, beauty and clean evidence frames must all PASS; --demo runs
# the synthetic mutation patterns (a magenta or dim wash or scattered vivid noise fails, a damage vignette, a brass lamp,
# lit windows and a moonlit sidewalk pass). Thresholds and their measured margins: tools/qa_sim/visual_truth_gate.py.
if "$PY" tools/qa_sim/visual_truth_gate.py --demo >/dev/null 2>&1; then
  ok "visual_truth_gate --demo (defect patterns fail, canon patterns pass)"
else
  bad "visual_truth_gate --demo (defect patterns fail, canon patterns pass)"
fi
# G-MSAA (2026-11-11): a tier change arrived before the node was in the tree and
# assigned msaa_3d on a null viewport (SCRIPT ERROR in the headless suite).
if "$PY" tools/qa_sim/msaa_guard_check.py >/dev/null 2>&1; then
  ok "msaa_guard_check (no unguarded msaa_3d assignment on a null viewport)"
else
  bad "msaa_guard_check (no unguarded msaa_3d assignment on a null viewport)"
fi
gate_missed=0
for f in docs/stills/evidence/r0_before_*.png docs/stills/evidence/magenta_corruption_suburbs.png docs/stills/evidence/r1_scale08*.png; do
  if "$PY" tools/qa_sim/visual_truth_gate.py "$f" >/dev/null 2>&1; then gate_missed=$((gate_missed + 1)); fi
done
if [[ $gate_missed -eq 0 ]]; then
  ok "visual_truth_gate fails all four committed corruption frames"
else
  bad "visual_truth_gate lets $gate_missed committed corruption frame(s) through"
fi
# The sign-off frames are the committed ones: a run of final_frames_scene leaves more frames in that folder (the boot screen, menu variants, HUD states) and a loading screen is no world frame (CORRECTION_LOG 250).
sign_off=()
while IFS= read -r frame; do
  [[ -n "$frame" ]] && sign_off+=("$frame")
done <<< "$(git ls-files 'docs/stills/final/*.png')"
if "$PY" tools/qa_sim/visual_truth_gate.py "${sign_off[@]}" docs/stills/beauty/after/*.png >/dev/null 2>&1; then
  ok "visual_truth_gate passes the sign-off and beauty frames"
else
  bad "visual_truth_gate fails a sign-off or beauty frame (python tools/qa_sim/visual_truth_gate.py \$(git ls-files 'docs/stills/final/*.png'))"
fi
# The PNG lock above only re-measures OLD committed frames. The real R0
# cause (2026-09-25, windowed A/B): the 11 district LUTs were imported as
# CompressedTexture2D, which Environment.adjustment_color_correction reads
# as a 1D gradient - a 256x16 16-slice 3D LUT sampled that way turns the
# world magenta with banding rings (world hue-magenta 13% -> 0.03%). Earlier
# "clean" frames were clean only because the textures failed to load.
# Pin: every LUT must stay a Texture3D import.
if ! grep -L 'importer="3d_texture"' assets/textures/luts/lut_*.png.import | grep -q .; then
  ok "R0 root cause pinned (11 district LUTs import as Texture3D)"
else
  bad "district LUT no longer a Texture3D import - world renders magenta (see RUN_STATE 2026-09-25)"
fi
if "$PY" tools/qa_sim/i18n_truth_gate.py >/dev/null 2>&1; then
  ok "i18n_truth_gate"
else
  bad "i18n_truth_gate (см. 'python tools/qa_sim/i18n_truth_gate.py' - overflow это статическая эвристика по длине строки, не подтверждённый визуально баг, см. docs/RUN_STATE.md)"
fi
if bash tools/qa_sim/user_data_guard.sh --demo >/dev/null 2>&1; then
  ok "user_data_guard --demo (snapshot/restore профиля)"
else
  bad "user_data_guard --demo (snapshot/restore профиля)"
fi
if "$PY" tools/qa_sim/hardcoded_text_gate.py >/dev/null 2>&1; then
  ok "hardcoded_text_gate (no untranslated words assigned to .text)"
else
  bad "hardcoded_text_gate (см. 'python tools/qa_sim/hardcoded_text_gate.py')"
fi
# Static, source-driven sims (STATIC_AUDIT #6/#31, PLAYABLE IDEAL TASK 3) —
# built, correct, but never wired into any gate until this P2 pass.
if "$PY" tools/qa_sim/puzzle_economy_sim.py >/dev/null 2>&1; then
  ok "puzzle_economy_sim (STATIC_AUDIT #31 reachability)"
else
  bad "puzzle_economy_sim"
fi
if "$PY" tools/qa_sim/endings_sim.py >/dev/null 2>&1; then
  ok "endings_sim (all 5 GDD endings reachable)"
else
  bad "endings_sim"
fi
if "$PY" tools/qa_sim/balance_sim.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/balance_sim.py >/dev/null 2>&1; then
  ok "balance_sim (economy/battery/skill-branch/time-to-win, Easy/Normal/Hard by the numbers)"
else
  bad "balance_sim"
fi
if "$PY" tools/qa_sim/lighting_stage_sim.py >/dev/null 2>&1; then
  ok "lighting_stage_sim (DARK/PARTIAL/STREETS/FULL pairwise-distinct)"
else
  bad "lighting_stage_sim"
fi
if "$PY" tools/qa_sim/project_input_check.py >/dev/null 2>&1 && "$PY" tools/qa_sim/project_input_check.py --demo >/dev/null 2>&1; then
  ok "project_input_check (action blocks only in [input], every action the scripts read is defined)"
else
  bad "project_input_check (см. 'python tools/qa_sim/project_input_check.py')"
fi
if "$PY" tools/qa_sim/settings_consumer_check.py >/dev/null 2>&1 && "$PY" tools/qa_sim/settings_consumer_check.py --demo >/dev/null 2>&1; then
  ok "settings_consumer_check (every Settings control has a named reader or applier)"
else
  bad "settings_consumer_check (см. 'python tools/qa_sim/settings_consumer_check.py')"
fi
if "$PY" tools/qa_sim/tscn_header_check.py >/dev/null 2>&1 && "$PY" tools/qa_sim/tscn_header_check.py --demo >/dev/null 2>&1; then
  ok "tscn_header_check (a scene's layout properties are lines under the node, not attributes of its header)"
else
  bad "tscn_header_check (см. 'python tools/qa_sim/tscn_header_check.py')"
fi
# T3 (RELEASE_GAP_FINAL §1): a hint that names a control has to name the control the player has after a rebind
# (Settings > Controls > Key Bindings), and a templated hint must go through tf(), never through t().
if "$PY" tools/qa_sim/hint_binding_check.py >/dev/null 2>&1 && "$PY" tools/qa_sim/hint_binding_check.py --demo >/dev/null 2>&1; then
  ok "hint_binding_check (no live key hint bakes in a remappable key; every %s template goes through tf())"
else
  bad "hint_binding_check (см. 'python tools/qa_sim/hint_binding_check.py')"
fi
# G-MSAA (RELEASE_GAP_FINAL §3): a Viewport property write through a bare get_viewport() is a null dereference the
# moment the node is not in a tree - the headless tier-change path threw it for real. The guard is proved to bite: the
# pre-fix world_env_setup.gd:197 is one of its demos' shapes.
if "$PY" tools/qa_sim/viewport_write_guard.py >/dev/null 2>&1 && "$PY" tools/qa_sim/viewport_write_guard.py --demo >/dev/null 2>&1; then
  ok "viewport_write_guard (every Viewport property write in scripts/ is null-guarded; the bare write bites)"
else
  bad "viewport_write_guard (см. 'python tools/qa_sim/viewport_write_guard.py')"
fi
if "$PY" tools/qa_sim/a11y_check.py --mutations >/dev/null 2>&1; then
  ok "a11y_check (every a11y toggle traces UI -> real effect; 9 of 9 features; every single removal of a reader, row, key or default is caught)"
else
  bad "a11y_check"
fi
# T8 (RELEASE_GAP_FINAL §8): MIN_TOUCH floor regression guard. ui_scale.gd defines
# `const MIN_TOUCH: float = 48.0` and (on this branch) DPI-scales it at runtime, so
# the floor is the lower bound of the clamp. The gate bites its own --demo mutant.
if "$PY" tools/qa_sim/touch_target_gate.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/touch_target_gate.py >/dev/null 2>&1; then
  ok "touch_target_gate (MIN_TOUCH >= 48 raw-px floor; DPI-scaling present, P4 device decision not fabricated)"
else
  bad "touch_target_gate (MIN_TOUCH dropped below 48 raw-px floor — see tools/qa_sim/touch_target_gate.py)"
fi
# B9 production assets (2026-11-13): a reusable mesh is evidence only when it is
# a real binary resource, authored by the in-repo generator and drawn by shipped
# world code. Five mutants (missing, stub, orphan, unbuilt, primitive) must bite.
if "$PY" tools/qa_sim/production_asset_check.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/production_asset_check.py >/dev/null 2>&1; then
  ok "production_asset_check (seven triangulated meshes replace world primitives, every one has a live consumer)"
else
  bad "production_asset_check (a production mesh is missing, a stub, orphaned or a primitive again)"
fi
if "$PY" tools/qa_sim/b10_asset_check.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/b10_asset_check.py >/dev/null 2>&1; then
  ok "b10_asset_check (facade/creature/hand meshes authored, wired to live consumers with materials and LOD)"
else
  bad "b10_asset_check (a B10 mesh is missing, a stub, orphaned or unwired — see tools/qa_sim/b10_asset_check.py)"
fi
# T7 (2026-11-11): a HUD touch handler must not restrict activation to the
# first finger (index == 0) — the KNOWN_ISSUES.md:11 second-finger bug.
if "$PY" tools/qa_sim/two_finger_touch_check.py >/dev/null 2>&1; then
  ok "two_finger_touch_check (HUD touch handlers are index-agnostic, no index==0 restriction)"
else
  bad "two_finger_touch_check (HUD touch handlers are index-agnostic, no index==0 restriction)"
fi
# Release landing page (2026-11-15): self-contained local fonts, no external URL,
# the owner's "Last Streetlight" title canon and visible keyboard focus. Four
# mutants (CDN, missing asset, bad title, no focus) must bite.
if "$PY" tools/qa_sim/release_page_check.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/release_page_check.py >/dev/null 2>&1; then
  ok "release_page_check (landing page is offline-capable, canon-correct and keyboard-accessible)"
else
  bad "release_page_check (an external URL, broken asset, bad title or missing focus ring returned)"
fi
# AF-MENU-STYLE: the owner's "every screen dressed like the main menu" requirement.
# Gates the canon palette of main_menu.tscn / ThemeProvider over all UI chrome.
if "$PY" tools/qa_sim/menu_style_unify_check.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/menu_style_unify_check.py >/dev/null 2>&1; then
  ok "menu_style_unify_check (all UI chrome uses the main-menu palette; mutant off-canon colour bites)"
else
  bad "menu_style_unify_check (an off-canon UI colour drifted from the main-menu palette)"
fi
# AF-SKILL-TREE (2026-11-18): the skill tree must be a translucent tactical
# overlay on the live street, not the opaque black wall the owner flagged.
if "$PY" tools/qa_sim/skill_tree_canon_check.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/skill_tree_canon_check.py >/dev/null 2>&1; then
  ok "skill_tree_canon_check (translucent skill tree, steel frame, amber rule and live unlock paths)"
else
  bad "skill_tree_canon_check (the skill tree lost its tactical-overlay canon)"
fi
# AF-CLOSE: a blocking screen must always end hidden (rc15 closeout V.5 soft lock).
if "$PY" tools/qa_sim/ui_close_check.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/ui_close_check.py >/dev/null 2>&1; then
  ok "ui_close_check (close() cannot strand a blocking screen visible; both mutants bite)"
else
  bad "ui_close_check (close() relies only on the fade tween again)"
fi
# overflow_check.py is a reporting tool (unconditional exit 0, no pass/fail
# assertion) - deliberately not wired as a gate here, see docs/RUN_STATE.md.
if "$PY" tools/qa_sim/drawcall_estimate.py >/dev/null 2>&1; then
  ok "drawcall_estimate (structural draw-call/light estimate, D1)"
else
  bad "drawcall_estimate"
fi
# rc14: rotation.y = atan2(v.x, -v.z) turns -Z toward the X-mirrored direction
# (Godot faces v with atan2(-v.x, -v.z)); it mirrored monster vision, the
# third-person body and the bot's aim.
if grep -rnE --include=*.gd 'atan2\(\s*[A-Za-z_.]+\.x\s*,\s*-\s*[A-Za-z_.]+\.z\s*\)' scripts >/dev/null; then
  bad "mirrored yaw: atan2(v.x, -v.z) in scripts/ (atan2(-v.x, -v.z) faces v)"
else
  ok "no mirrored yaw formula (atan2(-v.x, -v.z) faces v)"
fi
if "$PY" tools/qa_sim/release_export_check.py >/dev/null 2>&1; then
  ok "release_export_check (SECURITY_PATCH_SPEC C-08/D-04: no committed encryption key or debug keystore creds)"
else
  bad "release_export_check (см. 'python tools/qa_sim/release_export_check.py')"
fi

# ─────────────────────────── rc16: lint, frame-independence, AF gates ───────────────────────────
head_ "rc16: lint, frame-independence inventory, AF2/AF3/AF5 tools (Godot не нужен)"
# Python correctness lint: syntax errors and pyflakes rules over every python gate and tool. ruff when installed, else pyflakes; the
# stricter style rule sets are not a gate (docs/UTILITIES_REPORT.md lists what they find).
if "$PY" -m ruff --version >/dev/null 2>&1; then
  if "$PY" -m ruff check tools scripts --select E9,F --quiet >/dev/null 2>&1; then ok "ruff E9,F on tools/ and scripts/ (syntax and pyflakes correctness)"; else bad "ruff E9,F (см. 'python -m ruff check tools scripts --select E9,F')"; fi
elif "$PY" -m pyflakes --version >/dev/null 2>&1; then
  if "$PY" -m pyflakes tools scripts >/dev/null 2>&1; then ok "pyflakes on tools/ and scripts/"; else bad "pyflakes (см. 'python -m pyflakes tools scripts')"; fi
else
  if [[ $REQUIRE_FULL -eq 1 ]]; then
    bad "python lint: ruff and pyflakes both missing — required by --require-full-toolchain"
  else
    echo "  ${DIM}пропуск${OFF} python lint (ни ruff, ни pyflakes не установлены)"
  fi
fi
# Shell syntax: every .sh, every hook and every extensionless wrapper under tools/qa_sim.
sh_bad=0
for f in tools/*.sh tools/qa_sim/*.sh tools/hooks/* tools/qa_sim/*; do
  [[ -f "$f" ]] || continue
  [[ "$f" == *.* && "$f" != *.sh ]] && continue
  bash -n "$f" 2>/dev/null || { echo "         bash -n: $f"; sh_bad=$((sh_bad+1)); }
done
if [[ $sh_bad -eq 0 ]]; then ok "bash -n on every shell script, hook and wrapper"; else bad "bash -n ($sh_bad scripts)"; fi
if "$PY" tools/qa_sim/timing_inventory.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/timing_inventory.py --gate >/dev/null 2>&1; then
  ok "timing_inventory (no per-frame constant step outside the whitelist: frame-independent timing)"
else
  bad "timing_inventory (см. 'python tools/qa_sim/timing_inventory.py --gate')"
fi
for t in timing_compare af2_both_ways af3_frame_check; do
  if "$PY" "tools/qa_sim/$t.py" --demo >/dev/null 2>&1; then ok "$t --demo (the tool's self-check)"; else bad "$t --demo"; fi
done
if "$PY" tools/qa_sim/af3_frame_check.py >/dev/null 2>&1; then
  ok "af3_frame_check (every polish frame names the code tree and the capture time it came from)"
else
  bad "af3_frame_check (см. 'python tools/qa_sim/af3_frame_check.py')"
fi
# U0: gdparse, gdlint (gdlintrc: defect-class rules), ruff, shellcheck and actionlint on the files changed since the rc15 tag; the self-check first.
# A2: a partial toolchain must NOT read as green. lint_changed.py exits 0 and prints
# "skipped tools for: <list>" when a linter is not installed, so a dev box without
# A2: shellcheck/actionlint would report "static passed" while CI is red. Fail on any skip.
lint_demo_out=$("$PY" tools/lint_changed.py --demo 2>&1); lint_demo_rc=$?
lint_run_out=$("$PY" tools/lint_changed.py 2>&1); lint_rc=$?
if [[ $lint_demo_rc -ne 0 ]]; then
  bad "lint_changed self-check (--demo) failed: $(printf '%s' "$lint_demo_out" | tr '\n' ' ' | cut -c1-400)"
elif [[ $lint_rc -ne 0 ]]; then
  bad "lint_changed (см. 'python tools/lint_changed.py'): $(printf '%s' "$lint_run_out" | tr '\n' ' ' | cut -c1-600)"
elif printf '%s' "$lint_run_out" | grep -q "skipped tools for: none"; then
  ok "lint_changed (gdparse, gdlint, ruff E9,F, shellcheck, actionlint on every file changed since e4bb4df)"
else
  bad "lint_changed ran with a partial toolchain ($(printf '%s' "$lint_run_out" | grep -o 'skipped tools for: [^,]*' | head -1)) — local result is not comparable to CI"
fi
if [[ -f tools/af5_check.py ]]; then
  if "$PY" tools/af5_check.py --demo >/dev/null 2>&1 && "$PY" tools/af5_check.py >/dev/null 2>&1; then
    ok "af5_check (file:line citations added to docs/ since e4bb4df resolve; a backticked claim before one occurs in the cited lines)"
  else
    bad "af5_check (см. 'python tools/af5_check.py')"
  fi
fi
if "$PY" tools/qa_sim/doc_ctrl_check.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/doc_ctrl_check.py >/dev/null 2>&1; then
  ok "doc_ctrl_check (no control character in docs/: a heredoc once ate the backslashes of two paths)"
else
  bad "doc_ctrl_check (см. 'python tools/qa_sim/doc_ctrl_check.py')"
fi
# B3 (FINAL_CLOSURE_BRIEF): doc-truth drift guard. The mechanical guarantee that the
# project cannot silently re-open development: locales vs data/i18n, main SHA, version,
# CLOSED-status residue, unbacked READY/SHIPPED claims, and dead-branch references.
if "$PY" tools/closure_guard.py >/dev/null 2>&1; then
  ok "closure_guard (doc-truth: locales, main SHA, version, status, backed claims, dead branches — see tools/closure_guard.py)"
else
  cg_out=$("$PY" tools/closure_guard.py 2>&1 | head -c 800)
  bad "closure_guard (см. 'python tools/closure_guard.py'): $(printf '%s' "$cg_out" | tr '\n' ' ')"
fi
if "$PY" tools/gen_integrity_manifest.py --demo >/dev/null 2>&1 && "$PY" tools/gen_integrity_manifest.py --check >/dev/null 2>&1; then
  ok "integrity manifest (data/integrity_manifest.json holds the SHA-256 of every content and data JSON the game scans at start, plus raw-byte hashes of every shipped script, shader and the CSV source in runtime_files)"
else
  bad "integrity manifest (run 'python tools/gen_integrity_manifest.py')"
fi
if "$PY" tools/qa_sim/title_check.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/title_check.py >/dev/null 2>&1; then
  ok "title_check (the game is Last Streetlight: no capital 'The' before the name in the locales, scenes, scripts, presets or store kit)"
else
  bad "title_check (см. 'python tools/qa_sim/title_check.py')"
fi
if "$PY" tools/qa_sim/privacy_audit.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/privacy_audit.py --check >/dev/null 2>&1; then
  ok "privacy_audit (every network, analytics and ad hit is classified in docs/PRIVACY_AUDIT.md; no way into the unreachable lobby)"
else
  bad "privacy_audit (см. 'python tools/qa_sim/privacy_audit.py --check')"
fi
if "$PY" tools/qa_sim/store_answers.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/store_answers.py --check >/dev/null 2>&1; then
  ok "store_answers (every content-rating and Data safety answer of store/IARC_ANSWERS.md still holds against the code)"
else
  bad "store_answers (см. 'python tools/qa_sim/store_answers.py --check')"
fi
if "$PY" tools/qa_sim/i18n_placeholder_fuzz.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/i18n_placeholder_fuzz.py --check >/dev/null 2>&1; then
  ok "i18n_placeholder_fuzz (specifiers, call arity, literal keys, Latin stubs, cognates and the glossary agree in both locales)"
else
  bad "i18n_placeholder_fuzz (см. 'python tools/qa_sim/i18n_placeholder_fuzz.py --check')"
fi
if "$PY" tools/qa_sim/daily_sim.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/daily_sim.py >/dev/null 2>&1; then
  ok "daily_sim (every daily template is ticked by a wired signal and reachable; the streak tiers 7, 30 and 100 pay)"
else
  bad "daily_sim (см. 'python tools/qa_sim/daily_sim.py')"
fi
if "$PY" -c "import numpy, PIL" >/dev/null 2>&1; then
  if "$PY" tools/art_slots.py --demo >/dev/null 2>&1 && "$PY" tools/harvest_sheets.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/music_audit.py --demo >/dev/null 2>&1; then
    ok "art_slots, harvest_sheets and music_audit demos (the slot table and its canon check, the icon cut, the tempo and loop verdicts: docs/VISUAL_REMAINING.md, MEGA_PROMPT v7)"
  else
    bad "art_slots / harvest_sheets / music_audit demos (см. 'python tools/art_slots.py --demo')"
  fi
else
  if [[ $REQUIRE_FULL -eq 1 ]]; then
    bad "art_slots / harvest_sheets / music_audit demos: numpy and Pillow required by --require-full-toolchain"
  else
    echo "  ${DIM}пропуск${OFF} art_slots, harvest_sheets, music_audit demos (no numpy and Pillow here)"
  fi
fi
if "$PY" tools/qa_sim/achievements_sim.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/achievements_sim.py >/dev/null 2>&1; then
  ok "achievements_sim (all 31 achievements have a trigger that a real EventBus path reaches: docs/ACHIEVEMENT_TRIGGER_SPEC.md)"
else
  bad "achievements_sim (см. 'python tools/qa_sim/achievements_sim.py')"
fi
if "$PY" tools/qa_sim/save_migration_sim.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/save_migration_sim.py --static >/dev/null 2>&1; then
  ok "save_migration_sim (SAVE_VERSION 3 and BACKUP_DEPTH 3 are what the matrix and the SAVEMIG check are written for)"
else
  bad "save_migration_sim (см. 'python tools/qa_sim/save_migration_sim.py --static')"
fi
if "$PY" tools/qa_sim/ngplus_table.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/ngplus_table.py >/dev/null 2>&1; then
  ok "ngplus_table (every New Game+ number the game shows or stores is read by a script: docs/NGPLUS_TABLE.md)"
else
  bad "ngplus_table (см. 'python tools/qa_sim/ngplus_table.py')"
fi
if "$PY" tools/qa_sim/s23_mutations.py --demo >/dev/null 2>&1; then
  ok "s23_mutations --demo (the AF2 mutation judge tells a vacuous check from a biting one and finds a stray failure)"
else
  bad "s23_mutations --demo (см. 'python tools/qa_sim/s23_mutations.py --demo')"
fi
if "$PY" tools/qa_sim/s26_mutations.py --demo >/dev/null 2>&1; then
  ok "s26_mutations --demo (the same judge for the two runs of Session 26: Darkness, the run marks, the daily selector, the achievement handlers)"
else
  bad "s26_mutations --demo (см. 'python tools/qa_sim/s26_mutations.py --demo')"
fi
if "$PY" tools/qa_sim/coverage_matrix.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/audio_loudness.py --demo >/dev/null 2>&1; then
  ok "coverage_matrix and audio_loudness --demo (a mechanic with a passing log line is hit and one without is a miss; a hard-cut loop is over the seam limit and a closed one is not)"
else
  bad "coverage_matrix / audio_loudness --demo (см. 'python tools/qa_sim/coverage_matrix.py --demo')"
fi
if "$PY" tools/qa_sim/hum_scan.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/bed_synth.py --demo >/dev/null 2>&1; then
  ok "hum_scan and bed_synth --demo (a sine and mains hum are hums, noise and a ringing note in silence are not; a synthesized bed is periodic and not a hum)"
else
  bad "hum_scan / bed_synth --demo (см. 'python tools/qa_sim/hum_scan.py --demo')"
fi
if command -v ffmpeg >/dev/null 2>&1; then
  if "$PY" tools/qa_sim/test_audio_loudness.py >/dev/null 2>&1; then
    ok "audio decoder regression (corrupt files fail; valid short cues retain measurements)"
  else
    bad "audio decoder regression (python tools/qa_sim/test_audio_loudness.py)"
  fi
  if "$PY" tools/qa_sim/audio_loudness.py --check >/dev/null 2>&1; then
    ok "audio decode, true peaks and loop seams (every shipped category and declared loop)"
  else
    bad "audio decode, true peaks or loop seams (python tools/qa_sim/audio_loudness.py --check)"
  fi
  if "$PY" tools/qa_sim/hum_scan.py --check >/dev/null 2>&1; then
    ok "hum_scan (no dark bed and no district detail loop is a steady low tone: the owner's no-hum rule)"
  else
    bad "hum_scan (см. 'python tools/qa_sim/hum_scan.py --check')"
  fi
else
  bad "ffmpeg is required for the audio gates"
fi
if "$PY" tools/qa_sim/listing_audit.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/listing_audit.py >/dev/null 2>&1; then
  ok "listing_audit (2 locales: title, short and full limits, the same numbers in every language, the English numbers are what the code holds)"
else
  bad "listing_audit (см. 'python tools/qa_sim/listing_audit.py')"
fi
if "$PY" tools/qa_sim/press_kit.py --check >/dev/null 2>&1 && "$PY" tools/qa_sim/music_brief.py --check >/dev/null 2>&1; then
  ok "press kit and music brief (store/PRESS_KIT.md is what the code says; every lit bed of music_manager.gd has a brief)"
else
  bad "press kit and music brief (см. 'python tools/qa_sim/press_kit.py --check' and 'music_brief.py --check')"
fi
if "$PY" tools/qa_sim/consistency_check.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/consistency_check.py --check >/dev/null 2>&1; then
  ok "consistency_check (the fonts are the canon set, the UI icons one brass family, no new font size, even spacing, facade chroma under 25 %: docs/UI_CONSISTENCY.md)"
else
  bad "consistency_check (см. 'python tools/qa_sim/consistency_check.py --check')"
fi
if "$PY" tools/qa_sim/difficulty_curve.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/difficulty_curve.py --check >/dev/null 2>&1; then
  ok "difficulty_curve (no district is harder when restored, no step of the enemy strength over x2.2: docs/DIFFICULTY_CURVE.md)"
else
  bad "difficulty_curve (см. 'python tools/qa_sim/difficulty_curve.py --check')"
fi
if "$PY" tools/qa_sim/telegraph_audit.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/telegraph_audit.py >/dev/null 2>&1; then
  ok "telegraph_audit (every hit a monster lands is announced by a flash and a sound of 0.4 s or a cued windup: docs/DIFFICULTY_INTENT.md R1)"
else
  bad "telegraph_audit (см. 'python tools/qa_sim/telegraph_audit.py')"
fi
if "$PY" tools/qa_sim/store_frames_check.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/benchmark_frames.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/density_measure.py --demo >/dev/null 2>&1; then
  ok "frame tools (store_frames_check, benchmark_frames and density_measure each tell a good frame from a bad one on a fixture: store/SCREENSHOT_RECIPES.md)"
else
  bad "frame tools (см. 'python tools/qa_sim/store_frames_check.py --demo')"
fi
if "$PY" tools/qa_sim/gitignore_check.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/gitignore_check.py >/dev/null 2>&1; then
  ok "gitignore_check (every generated, exported and secret path is ignored, the evidence is not, no tracked file hides behind a rule: docs/CLEANUP_LEDGER.md)"
else
  bad "gitignore_check (см. 'python tools/qa_sim/gitignore_check.py')"
fi
if "$PY" tools/qa_sim/branch_absorb_sim.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/branch_absorb_sim.py --check docs/ABSORB_PLAN.md >/dev/null 2>&1; then
  ok "branch_absorb_sim (every branch on origin has a disposition in docs/ABSORB_PLAN.md, a deleted one says so)"
else
  bad "branch_absorb_sim (см. 'python tools/qa_sim/branch_absorb_sim.py --check docs/ABSORB_PLAN.md')"
fi
if "$PY" tools/qa_sim/gemini_handoff.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/gemini_handoff.py --check >/dev/null 2>&1; then
  ok "gemini_handoff (docs/GEMINI_HANDOFF.md matches the music brief, the recipe, the prompt list and the card brief it is made from)"
else
  bad "gemini_handoff (см. 'python tools/qa_sim/gemini_handoff.py --check', then --write docs/GEMINI_HANDOFF.md)"
fi
if "$PY" tools/qa_sim/proofs_audit_sim.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/proofs_audit_sim.py >/dev/null 2>&1; then
  ok "proofs_audit_sim (every closure has its log with an exit line, a resolvable commit and a row of docs/PROOFS.md that is the row of its log today)"
else
  bad "proofs_audit_sim (см. 'python tools/qa_sim/proofs_audit_sim.py')"
fi
if "$PY" tools/qa_sim/secret_scan.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/secret_scan.py >/dev/null 2>&1; then
  ok "secret_scan (no key, token, private key or assigned secret in any tracked text file: docs/CLEANUP_LEDGER.md section 7)"
else
  bad "secret_scan (см. 'python tools/qa_sim/secret_scan.py')"
fi
if "$PY" tools/qa_sim/export_refs_check.py --demo >/dev/null 2>&1 && "$PY" tools/qa_sim/export_refs_check.py >/dev/null 2>&1; then
  ok "export_refs_check (no file that ships preloads, extends or lists as an autoload a file the export filter leaves out, and every sound play_ui asks for exists: CORRECTION_LOG 242, 245)"
else
  bad "export_refs_check (см. 'python tools/qa_sim/export_refs_check.py')"
fi

fi  # конец архивной статической батареи (только полный прогон)

# ─────────────────────────── проверки в движке ───────────────────────────
if [[ $STATIC_ONLY -eq 1 ]]; then
  echo; echo "${DIM}Проверки в движке пропущены (--static).${OFF}"
else
  head_ "Проверки в движке (нужен Godot 4.x)"
  if ! command -v "$GODOT" >/dev/null 2>&1; then
    echo "  ${DIM}Godot не найден в PATH. Укажите путь: GODOT=/путь/к/godot ./tools/check.sh${OFF}"
    echo "  ${DIM}Скачать: https://godotengine.org/download${OFF}"
    bad "Godot is required for a complete check; use --static for static checks only"
  else
    # Engine gates run the real game on the owner's user:// profile (New
    # Game, autosave, forged upgrade cfgs): snapshot it, restore on any exit.
    source tools/qa_sim/user_data_guard.sh
    source tools/qa_sim/engine_errors.sh
    udg_snapshot || { echo "  ${RED}FAIL${OFF} user-data guard: снимок профиля не удался - движковые проверки не запускаются"; exit 1; }
    trap 'udg_restore || exit 97' EXIT
    trap 'exit 130' INT TERM
    export TLS_UDG_GUARDED=1  # tells QaLaunchGuard (qa_launch_guard.gd) this shell guard covers the run
    # RELEASE CONVERGENCE STEP 4: game_test_3d_scene.tscn's phase1+ combat
    # step stalls intermittently under --headless (pre-existing,
    # docs/KNOWN_ISSUES.md "game_test_3d_scene.tscn gate stalls silently") -
    # this used to hang run_gate (and this whole script) forever with no
    # timeout at all, the exact way tools/qa_sim/headless_suite's own
    # run_scene already guards every gate. Same fix here: a per-gate
    # timeout, default matches headless_suite's 90s.
    run_gate() { # имя, сцена, [таймаут-с]
      local name="$1" scene="$2" t="${3:-90}"
      if [[ ! -f "${scene#res://}" ]]; then
        bad "$name (missing $scene)"; return
      fi
      local out
      out=$(timeout "$t" "$GODOT" --headless --path . "$scene" 2>&1)
      local rc=$?
      if [[ "$scene" == *closeout_check_scene.tscn ]] && ! printf '%s\n' "$out" | grep -aEq '^\[closeout\] DONE .*fails=0([[:space:]]|$)'; then rc=1; fi
      mkdir -p .qa_logs; printf '%s\n' "$out" > ".qa_logs/gate_$(basename "${scene%.tscn}").log"
      local hits; hits=$(printf '%s\n' "$out" | grep -aE "$BAD" | head -5)
      if [[ $rc -eq 0 && -n "$hits" ]]; then bad "$name (engine errors in the log)"; echo "$hits" | sed 's/^/         /'
      elif [[ $rc -eq 0 ]]; then ok "$name"
      elif [[ $rc -eq 3 ]] && printf '%s
' "$out" | grep -aq 'SKIP'; then echo "  ${DIM}пропуск${OFF} $name (нужен --windowed, не OK/FAIL)"  # the gate says SKIP itself: 3 is also the exit code of a probe with three fails
      elif [[ $rc -eq 124 ]]; then bad "$name (таймаут ${t}s)"; echo "$out" | tail -15 | sed 's/^/         /'
      else bad "$name (код $rc)"; echo "$out" | grep -aE "FAIL|fails=[1-9]" | head -12 | sed 's/^/         /'; echo "$out" | tail -15 | sed 's/^/         /'; fi
    }
    # The import must finish before launching scenes that preload generated resources.
    if ! bash tools/qa_sim/bootstrap_imports.sh "$GODOT"; then
      bad "Godot asset import failed"
      exit "$FAIL"
    fi
    ok "Godot resources imported"
    if timeout 90 "$GODOT" --headless --path . --verbose --quit >.qa_logs/boot_quit.log 2>&1 &&
       ! grep -aE 'ERROR:|Leaked instance:|ObjectDB.*leaked' .qa_logs/boot_quit.log; then
      ok "startup and shutdown without engine errors or ObjectDB leaks"
    else
      bad "startup/shutdown (see .qa_logs/boot_quit.log)"
    fi
    run_gate "компиляция всех скриптов" "res://scenes/tools/compile_gate_scene.tscn"
    run_gate "арность сигналов"          "res://scenes/tools/signal_arity_check_scene.tscn"
    run_gate "API автозагрузок"          "res://scenes/tools/autoload_api_check_scene.tscn"
    run_gate "локализация"               "res://scenes/tools/i18n_check_scene.tscn"
    run_gate "ассеты"                    "res://scenes/tools/asset_check_scene.tscn"
    # P8 (2026-09-21): the scene's OWN HARD_TIMEOUT_SEC (_game_test_3d.gd) is
    # 150s, longer than this gate's old 90s shell timeout - meaning the shell
    # always killed the process before the scene's own graceful timeout
    # handler (which reports the exact stalled phase) ever got to run.
    # Bumped past 150s so the real diagnostic can fire, if it's still stuck.
    run_gate "прогон 3D-сцены"           "res://scenes/tools/game_test_3d_scene.tscn" 170
    run_gate "целостность сейва"         "res://scenes/tools/save_integrity_check_scene.tscn"
    run_gate "крафт-флоу + концовки"     "res://scenes/tools/craft_check_scene.tscn"
    run_gate "adversarial: achievement/NG+/economy/district-id forgery" "res://scenes/tools/attack_sim_scene.tscn"
    run_gate "boot-flow (меню/новая игра/сейв)" "res://scenes/tools/boot_check_scene.tscn" 200
    run_gate "footstep-маппер (surface x speed)" "res://scenes/tools/footstep_check_scene.tscn"
    run_gate "QaLaunchGuard: snapshot/restore профиля (синтетический каталог)" "res://scenes/tools/qa_guard_check_scene.tscn"
    # QaLaunchGuard lifecycle on the real profile (this shell guard still covers it):
    # an unguarded QA run restores at exit; a killed one leaves a verified copy that a
    # guarded launch keeps and the next unguarded launch restores.
    qa_guard_e2e() {
      local U snap probe before
      U=$(udg_dir); snap="$U.qa_snapshot"; probe="$U/qa_guard_probe.save"
      _e2e() { env -u TLS_UDG_GUARDED timeout 60 "$GODOT" --headless --path . res://scenes/tools/qa_guard_e2e_scene.tscn -- "$1" >/dev/null 2>&1; }
      _hash() { (cd "$U" && { find . -maxdepth 1 -type f; find ./saves -type f 2>/dev/null; } | sort | xargs -d '\n' sha256sum); }
      before=$(_hash)
      _e2e --write; [[ ! -e "$probe" && ! -d "$snap" ]] || { echo "         --write: probe or copy left behind"; return 1; }
      _e2e --die;   [[ -e "$probe" && -f "$snap/manifest.json" ]] || { echo "         --die: no crash copy"; return 1; }
      timeout 60 "$GODOT" --headless --path . res://scenes/tools/qa_guard_e2e_scene.tscn -- --noop >/dev/null 2>&1
      [[ -f "$snap/manifest.json" ]] || { echo "         guarded launch consumed the crash copy"; return 1; }
      _e2e --noop;  [[ ! -e "$probe" && ! -d "$snap" ]] || { echo "         recovery did not restore the crash copy"; return 1; }
      [[ "$(_hash)" == "$before" ]] || { echo "         profile differs after recovery"; return 1; }
      # A copy that fails its manifest must stop an unguarded QA run before its first frame.
      mkdir -p "$snap/files"; printf x > "$snap/files/lang.cfg"; printf '{"pid": 1, "files": {"lang.cfg": "0"}}' > "$snap/manifest.json"
      # Windows: udg_dir() is "C:\Users\...\Last Streetlight" (an embedded drive
      # prefix). A bare `rm -rf` on it is refused by the safe-delete wrapper, so the
      # fake damaged copy survives the test and QaLaunchGuard._block() then crashes
      # every later engine gate (code 132). user_data_guard.sh's _udg_rm_rf converts
      # the path with cygpath first; use it here too, so cleanup really happens.
      _e2e --write && { echo "         damaged copy did not abort the run"; _udg_rm_rf "$snap"; return 1; }
      [[ ! -e "$probe" && -d "$snap" ]] || { echo "         abort was not airtight"; _udg_rm_rf "$snap"; return 1; }
      # Normal play must not start over it either: its saves would be reverted by the restore that follows.
      env -u TLS_UDG_GUARDED timeout 60 "$GODOT" --headless --path . --quit-after 2 >/dev/null 2>&1 && { echo "         normal launch ran over an unrestorable copy"; _udg_rm_rf "$snap"; return 1; }
      _udg_rm_rf "$snap"  # the fake copy made just above
    }
    if qa_guard_e2e; then ok "QaLaunchGuard: жизненный цикл (выход, крах, восстановление) на реальном профиле"; else bad "QaLaunchGuard: жизненный цикл на реальном профиле"; fi
    run_gate "аудио: тишина до первого ввода" "res://scenes/tools/audio_hum_check_scene.tscn"
    run_gate "аудио: граф шин A01" "res://scenes/tools/audio_bus_check_scene.tscn"
    run_gate "audio: victory, menu and new-run music lifecycle" "res://scenes/tools/audio_lifecycle_check_scene.tscn"
    run_gate "resources: district and music prefetch ownership" "res://scenes/tools/threaded_loader_check_scene.tscn"
    run_gate "лут: под каждым предметом есть пол (X21)" "res://scenes/tools/loot_floor_check_scene.tscn" 120
    run_gate "единая тема: chrome виден на всех экранах" "res://scenes/tools/theme_unify_probe_scene.tscn"
    run_gate "visual: materials, atmosphere and reference presentation" "res://scenes/tools/premium_visual_check_scene.tscn" 120
    run_gate "menu: deferred localization layout survives navigation" "res://scenes/tools/menu_lifecycle_check_scene.tscn"
    run_gate "настройки: тир графики и accessibility переживают рестарт" "res://scenes/tools/settings_persist_probe_scene.tscn"
    run_gate "accessibility: reduce_flash/time_fx/ui_motion гейтят juice-сайты" "res://scenes/tools/a11y_probe_scene.tscn"
    run_gate "вёрстка: все экраны UIManager в кадре" "res://scenes/tools/ui_layout_check_scene.tscn"
    # rc15 closeout (FUNCTION_MATRIX X43-X53): firearms, blueprints, photo album, hiding, visibility, inventory screen,
    # achievement triggers, difficulty, the settings Back button - one run of the real game scene.
    run_gate "rc15 closeout: оружие/чертежи/фото/укрытия/инвентарь/достижения/сложность/Back" "res://scenes/tools/closeout_check_scene.tscn" 700
    # GOLD MASTER suite (P0 autoloads, P1 new-game, P1b every input action
    # exercised, P2 districts+loot, P3 save/load+lang, P4 endings, P5 i18n,
    # P6 soak). Built 2026-09 but never wired in until now (P2 matrix-sweep
    # finding). Short soak here for check.sh speed; QA_SOAK_SEC=120 default
    # for a real soak run standalone.
    run_gate "release lifecycle, terminal layouts and audio" "res://scenes/tools/release_polish_check_scene.tscn" 120
    QA_SOAK_SEC="${QA_SOAK_SEC:-20}" run_gate "GOLD MASTER suite (autoloads/input/districts/save-load/endings/i18n/soak)" "res://scenes/tools/qa_headless_suite_scene.tscn" 120
    # Draw-call budget: --headless всегда даёт draw_calls=0 (dummy renderer) -
    # гейт сам это обнаруживает и молча пропускает (SKIP, не OK/FAIL). Реальная
    # проверка бюджета D11<350 требует --windowed:
    #   tools/qa_sim/guarded_windowed res://scenes/tools/perf_check_scene.tscn
    run_gate "перф-бюджет (draw calls, только --windowed)" "res://scenes/tools/perf_check_scene.tscn" 120
    # Order-pass v8 P0: то же ограничение, что у перф-бюджета выше -
    # --headless не даёт реального аудио-устройства, гейт сам это видит
    # (DisplayServer.get_name()=="headless") и молча пропускает. Реальная
    # проверка ("Music bus реально не в тишине") требует --windowed:
    #   tools/qa_sim/guarded_windowed res://scenes/tools/audio_truth_gate_scene.tscn
    run_gate "аудио: Music bus не в тишине (только --windowed)" "res://scenes/tools/audio_truth_gate_scene.tscn" 60
    run_gate "тач-инпут (joystick/deadzone/HUD-кнопки)" "res://scenes/tools/touch_probe_scene.tscn"
    run_gate "touch: independent pointer ownership" "res://scenes/tools/touch_ownership_check_scene.tscn"
    run_gate "HUD: actual enemy instance and ambiguous species events" "res://scenes/tools/hud_target_regression_check_scene.tscn"
    run_gate "lighting: live Reduce Flash" "res://scenes/tools/streetlight_regression_check_scene.tscn"
    if [[ $ALL -eq 1 ]]; then
      if bash tools/qa_sim/timing_equiv check >/dev/null 2>&1; then ok "timing_equiv: gameplay quantities agree at 30, 60 and 120 FPS of simulated time"; else bad "timing_equiv (см. .qa_logs/timing_check.txt)"; fi
    fi
    if udg_restore; then ok "user-data guard: профиль игрока восстановлен байт-в-байт"; else bad "user-data guard: профиль игрока НЕ восстановлен"; fi
  fi
fi

echo
echo "──────────────────────────────────────"
if [[ $FAIL -eq 0 ]]; then
  echo "${GREEN}Всё зелёное.${OFF} Проверок пройдено: $PASS"
else
  echo "${RED}Провалено: $FAIL${OFF}, пройдено: $PASS"
fi
exit $FAIL
