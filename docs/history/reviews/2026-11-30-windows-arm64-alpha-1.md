# Windows ARM64 installed checks — 0.6.0-alpha.1

On 30 November 2026, the maintainer approved shipping this version without the Windows ARM64 installer. Windows on ARM stays on the published [PC alpha.3](https://github.com/sofianbll/oort-nx/releases/tag/windows-v0.1.0-alpha.3). The five approved packages (Mac DMG and ZIP, Windows x64 installer, Linux DEB and AppImage) are from [run 46320789139](https://github.com/sofianbll/oort-nx/actions/runs/46320789139) at `b74fd379c2a7cba3ab1d0e39a4e0f1c4a75d9df8`. The ARM64 package was built and its hash verified with the other five; it is excluded from publication for this tag only.

Both Windows ARM64 installed jobs on that commit failed. The overall Checks conclusion does not show those failures because the ARM64 installed job has `continue-on-error`.

| Job | Scenario | Observation |
|---|---|---|
| [Attempt 1, job 141534038058](https://github.com/sofianbll/oort-nx/actions/runs/46320789652/job/141534038058) | [`play.js`](../../../apps/pc/tests/play.js) | Lunar Observatory reported 11 s of play against an expected 2–6 s; x64 reported 3 s. The same ARM64 scenario passed at 5 s on attempt 2. |
| [Attempt 2, job 141540124358](https://github.com/sofianbll/oort-nx/actions/runs/46320789652/job/141540124358) | [`input.js`](../../../apps/pc/tests/input.js) | The hint for a settings switch read `⏎Open` instead of `Change`. |
| [Attempt 2, job 141540124358](https://github.com/sofianbll/oort-nx/actions/runs/46320789652/job/141540124358) | [`windows.js`](../../../apps/pc/tests/windows/windows.js) | `H` did not open the menu for Hide on Coast Runner. |

The ARM64 upgrade from alpha.3, the What's New dialog and the installed companion's `0.6.0-alpha.1` version passed. For the duration failure, the host calls `session.start` after creating and resuming the process, and calls `session.end` after the process wait returns. The measurement can include initialization after resume or a delay in observing exit. Neither explains the 11 s on the available evidence.

Before publishing a new ARM64 installer, verify those three scenarios on an installed ARM64 candidate. Keep the 2–6 s assertion and the original input checks while investigating.
