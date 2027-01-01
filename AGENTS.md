# Last Streetlight project rules

## 1. Scope lock
Touch only the requested files and systems. Never introduce unrelated refactors, weaken test assertions, or leave TODOs or stubs.

## 2. Wired telephones and the analog era
Set all world textures, 3D props and lore strictly in the late 1970s–1980s. Use rotary and wired wall phones, street payphone booths marked `ТАКСОФОН`, analog shortwave radios, CRT TVs, cassette recorders, incandescent and sodium bulbs, painted enamel or tin signs and weathered Soviet vehicles.

Forbid smartphones, tablets, QR codes, modern retail logos, LED neon strips, modern plastic storefronts and modern cars. Strip every modern sign, QR code and brand from samples taken from `TLS_PHOTO_REFS`. Android device UI is outside the fiction.

## 3. Three layers of lived-in detail
Build all three layers in every district D1–D11. Start with large-scale architecture, place period props at street level, then add small traces of daily life with `MultiMeshInstance3D` and ground and wall decals. Keep solid walkways unobstructed for at least 1.4 m of width and respect mobile GPU budgets including `draw_calls <= 150`.

## 4. Visual acceptance and original IP
Passing tests never establishes visual acceptance. Compare 1920x1080 renders with `C:\Users\Maxsim\Desktop\TLS_PHOTO_REFS\`. Keep *Last Streetlight* 100% original. Never use copyrighted names, creatures, logos or melodies from *Stranger Things*, *Insidious* or any other franchise.

## 5. Hard technical invariants
- Keep D1's internal ID `suburbs` for the forest-outskirts opening.
- Require `DARK_0px = 0/360,000` for 13/13 monsters.
- Keep simultaneous voices <= 24 and passing curbs at 60/60.
- Keep desktop p95 <= 20.0 ms.
- Require exit code 0 from `python tools/lint_changed.py`.
