# Release v2.0.0 from Windows, without a cable

Six scripts for Windows PowerShell 5.1. Each one stands alone, finds its own tools (`git`, `python`, `godot`, `gh`) and stops at the first error. A copy lies in `Desktop\TLS_v2_release_out\release_scripts`. Results go to `Desktop\TLS_v2_release_out`, never into the repository. Every script takes `-Repo <path>` if the release folder is not `Desktop\TLS_c48_release`.

If Windows refuses to run them: `powershell -ExecutionPolicy Bypass -File .\0_check_release_env.ps1`

| Script | What it does |
| --- | --- |
| `0_check_release_env.ps1` | Shows tools, GitHub login, whether `main`, `release/v2.0.0-final` and `v2.0.0` are one commit, and which GitHub secrets are set. Changes nothing, prints no values. |
| `1_merge_and_tag_v2.ps1` | Moves both branches (fast-forward only) and the tag `v2.0.0` to HEAD. `main` is protected: it needs an open pull request with a green `static` check first. |
| `2_capture_desktop_perf.ps1` | Measures this PC after a warm-up run and writes `desktop.json`. |
| `3_build_mobile_perf_from_file.ps1` | Turns the phone's result into `mobile.json` and checks both reports. |
| `4_dispatch_play_aab.ps1` | Starts the signed Play AAB build on GitHub and prints its page. |
| `5_publish_apk_links.ps1` | Puts both test APKs on the pre-release `v2.0.0-android-test` and prints the links. |

## Finish the release

1. **Phone:** open the two links from script 5 (or send the APK files by Telegram, Drive or Quick Share) and install both. Play the game. Then open **TLS Perf Bench** and leave the phone alone until it says DONE. Quit, open it once more and use the second result: the first start also builds the shaders.
2. **Phone to PC:** the result is already copied. Paste it into a chat with yourself, or send `TLS_mobile_perf.log` from Downloads.
3. **PC:** copy that message and run `.\3_build_mobile_perf_from_file.ps1 -FromClipboard`, or put the file into `TLS_v2_release_out` and run the script without arguments. Set what script 0 still lists as missing, then run `.\4_dispatch_play_aab.ps1`.

The reports belong to one commit. After any new commit, run scripts 1, 2 and 5 again, rebuild both APKs and measure the phone again.
