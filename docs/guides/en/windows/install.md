---
title: Install
system: windows
topic: install
order: 1
minutes: 5
tried: Tested on a fresh GitHub machine with invented games, a simulated Steam client and simulated services. A player launched a game on their PC with alpha.1 but hasn’t done so with this version.
captures: missing:release-page, missing:checksum, missing:smartscreen, missing:installer, setup-welcome
---

## Download
<!-- step download code 7b5fad9f:apps/pc/src-tauri/tauri.conf.json https://github.com/sofianbll/oort-nx/releases/latest -->
Download the latest installer from the [release page](https://github.com/sofianbll/oort-nx/releases/latest). Choose `Oort-NX-Windows-<version>-x64-setup.exe` for an x64 PC or `Oort-NX-Windows-<version>-arm64-setup.exe` for an ARM64 PC. We have not tested Windows 10.

<!-- missing release-page: The release page on GitHub, files unfolded. -->

## Compare the checksum
<!-- step checksum code 7b5fad9f:apps/pc/tests/windows/prove.ps1 https://github.com/sofianbll/oort-nx/releases/latest -->
In the release’s list of files, find the `sha256:` checksum for your installer. In PowerShell, run `Get-FileHash` on that file. If the result doesn’t match the checksum, delete the installer.

<!-- missing checksum: The terminal with the checksum and its answer. -->

## Go past the warning
<!-- step warning code 7b5fad9f:apps/pc/tests/windows/prove.ps1 https://github.com/sofianbll/oort-nx/releases/tag/windows-v0.1.0-alpha.2 -->
If Windows shows “Windows protected your PC”, proceed only after verifying the installer’s checksum. Then choose **More info**, followed by **Run anyway**.

<!-- missing smartscreen: The SmartScreen window, before and after “More info”. -->

## Follow the installation
<!-- step run checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
Run the installer for your account, without administrator rights. If WebView2 is missing, the installer tries to download it from Microsoft. This case was not tested.

<!-- missing installer: The installer windows, one by one. -->

## Open Oort NX
<!-- step open checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
Open Oort NX from the **Start** menu. On first launch, **Welcome to Oort NX** appears. Choose **Skip setup** to close the guided setup.

![The guided setup, page 1](../../media/windows/setup-welcome.en.webp)
