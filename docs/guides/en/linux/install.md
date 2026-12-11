---
title: Install
system: linux
topic: install
order: 1
minutes: 5
tried: Tested on a fresh GitHub machine running Ubuntu 24.04, with invented games and a simulated Steam client. Never tested on a player’s computer.
captures: missing:release-page, missing:checksum, missing:apt-install, setup-welcome
---

## Download
<!-- step download code 7b5fad9f:apps/pc/src-tauri/tauri.conf.json https://github.com/sofianbll/oort-nx/releases/latest -->
Download `Oort-NX-Linux-<version>-x64.deb` from the [release page](https://github.com/sofianbll/oort-nx/releases/latest). You need x86-64 Linux with support for `.deb` packages. The project tests use Ubuntu 24.04.

<!-- missing release-page: The release page on GitHub, files unfolded. -->

## Compare the checksum
<!-- step checksum code 7b5fad9f:apps/pc/tests/linux/prove.sh https://github.com/sofianbll/oort-nx/releases/latest -->
In the release’s list of files, find the `sha256:` checksum for the `.deb`. In the download folder, run `sha256sum Oort-NX-Linux-<version>-x64.deb`, replacing `<version>` with the version number. If the 64 characters before the filename don’t match the checksum after `sha256:`, delete the package.

<!-- missing checksum: The terminal with the checksum and its answer. -->

## Install the package
<!-- step run checked 7b5fad9f:apps/pc/tests/linux/prove.sh -->
In the download folder, run `sudo apt install ./Oort-NX-Linux-<version>-x64.deb`, replacing `<version>` with the version number. APT also installs the required dependencies.

<!-- missing apt-install: The terminal while the .deb installs. -->

## Open Oort NX
<!-- step open checked 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Open Oort NX from the applications menu. On first launch, **Welcome to Oort NX** appears. Choose **Skip setup** to close the guided setup.

![The guided setup, page 1 (captured on Windows)](../../media/windows/setup-welcome.en.webp)
