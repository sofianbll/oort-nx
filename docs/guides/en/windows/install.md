---
title: Install
system: windows
topic: install
order: 1
version: 0.1.0-alpha.2
minutes: 5
tried: Tried on a fresh GitHub machine, with invented games, an invented Steam and invented services. A player started a game on their PC with alpha.1, not yet with this one.
captures: missing:release-page, missing:checksum, missing:smartscreen, missing:installer, setup-welcome
---

## Download
<!-- step download code 7b5fad9f:apps/pc/src-tauri/tauri.conf.json https://github.com/sofianbll/oort-nx/releases/latest -->
Take the Windows installer of the latest version from the [release page](https://github.com/sofianbll/oort-nx/releases/latest): `Oort-NX-Windows-<version>-x64-setup.exe`, or `-arm64-` on an ARM PC. You need 64-bit Windows 10 or 11; Windows 10 was not tried.

<!-- missing release-page: The release page on GitHub, files unfolded. -->

## Compare the checksum
<!-- step checksum code 7b5fad9f:apps/pc/tests/windows/prove.ps1 https://github.com/sofianbll/oort-nx/releases/latest -->
If the release page offers a checksum file, `SHA256SUMS`, run `Get-FileHash` on the installer in PowerShell: the result must match its line in that file. If it differs, delete the file.

<!-- missing checksum: The terminal with the checksum and its answer. -->

## Go past the warning
<!-- step warning code 7b5fad9f:apps/pc/tests/windows/prove.ps1 https://github.com/sofianbll/oort-nx/releases/tag/windows-v0.1.0-alpha.2 -->
The installer is not signed: Windows shows “Windows protected your PC”. Choose **More info**, then **Run anyway**, only for this checked file.

<!-- missing smartscreen: The SmartScreen window, before and after “More info”. -->

## Follow the installation
<!-- step run checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
It installs for your account, without administrator rights. If WebView2 is missing, the installer takes Microsoft’s; that case was not tried.

<!-- missing installer: The installer windows, one by one. -->

## Open Oort NX
<!-- step open checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
It is in the Start menu. **Welcome to Oort NX** opens; choose **Skip setup** to leave it.

![The guided setup, page 1](../../media/windows/setup-welcome.en.webp)
