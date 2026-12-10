---
title: Install with a computer (iloader, SideStore)
system: ios
topic: install-iloader
order: 2
minutes: 20
tried: We have not tried these steps. They come from the official pages we read on 25 November 2026.
captures: missing:localdevvpn, missing:iloader, missing:iloader-install, missing:trust, missing:sidestore, missing:sidestore-ipa, empty
---

## Prepare the iPhone
<!-- step vpn elsewhere https://docs.sidestore.io/docs/installation/prerequisites -->
Follow the [SideStore prerequisites](https://docs.sidestore.io/docs/installation/prerequisites) to set a passcode, connect to Wi-Fi and connect **LocalDevVPN**. On 10 December 2026, LocalDevVPN was no longer on the App Store. Without that app, this method does not work.

<!-- missing localdevvpn: LocalDevVPN connected. -->

## Install iloader
<!-- step iloader elsewhere https://iloader.app -->
Download iloader only from [iloader.app](https://iloader.app) or its GitHub repository. On Windows, you need iTunes. On Linux, you need usbmuxd.

<!-- missing iloader: The iloader window. -->

## Install SideStore
<!-- step sidestore elsewhere https://docs.sidestore.io/docs/installation/install -->
Plug in the iPhone, open iloader and sign in with the secondary account. Choose the device, then **Install SideStore (Stable)**.

<!-- missing iloader-install: iloader, device selected. -->

## Trust it
<!-- step trust elsewhere https://docs.sidestore.io/docs/installation/install -->
On the iPhone, open **Settings › General › VPN & Device Management**, select your account and tap **Trust**. Then turn on **Developer Mode** in **Settings › Privacy & Security**. The device restarts.

<!-- missing trust: The two iOS Settings pages. -->

## Finish SideStore
<!-- step refresh elsewhere https://docs.sidestore.io/docs/installation/install -->
Connect LocalDevVPN and open SideStore with the same account. In **My Apps**, tap **7 DAYS** once.

<!-- missing sidestore: SideStore, My Apps tab. -->

## Add Oort NX
<!-- step oort elsewhere https://github.com/sofianbll/oort-nx/releases/tag/ios-v0.1.0-alpha.1 https://docs.sidestore.io/docs/faq -->
Download `Oort-NX-iOS-0.1.0-alpha.1-unsigned.ipa` from the [release page](https://github.com/sofianbll/oort-nx/releases/tag/ios-v0.1.0-alpha.1) and add it in SideStore. It uses one of the three app slots on a free account.

<!-- missing sidestore-ipa: SideStore while the IPA is added. -->

## Open Oort NX
<!-- step open checked beb81a9b:mobile/UITests/OortUITests.swift -->
The first page says **No game here yet**. That is normal.

![The app with no game](../../media/ios/empty.en.webp)
