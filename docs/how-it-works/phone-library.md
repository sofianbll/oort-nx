# The Android phone library

The Android launcher has no network or storage permission. `CloudClient` reads a separate Oort Cloud app signed with the same key; Android supplies the caller identity and the companion rejects other callers. The launcher draws the states and leaves the local library, its settings and the games' private data in place.

| Module | Responsibility |
|---|---|
| [`android/shelf`](../../android/shelf) | `ShelfSource` exposes a root, its children and bounded ranged reads. `ShelfCatalog` checks manifests and `ShelfStore` stages and verifies a download before making it visible. No network or Android API. |
| [`android/drive`](../../android/drive) | Implements that read-only contract for Drive. The caller chooses the folder, the sign-in goes through the browser, and only the companion has network permission. |
| [`android/cloud`](../../android/cloud) | Owns consent, credentials, the queue, and Android's installer and folder chooser. Only the `check` build is enabled here. It has its own package and data directory and talks to a local stand-in. |

The [Mac publisher](../../engines/nxnative/NxnativeAdapter/Library/CloudGameArchive.swift) publishes only the v2 app/cache archive. It does not produce a phone code or publish `oort-target` builds. The phone codes and mobile targets used here are test fixtures. A Mac-only archive can supply display metadata; it cannot be installed on a phone.

The test targets use `<Name> [TITLEID]/targets/android/`, with a timestamped JSON manifest, its detached signature and an inventory folder. The signature covers the manifest bytes, prefixed with `oort-target-1` and a line feed. Android checks the target platform, capabilities, paths, package identity, version and signer. On an interrupted transfer the reader requests only the missing verified data, and the Android queue keeps the job in its own storage.

The stand-in covers consent, sign-in cancellation, a read-only listing, interruption, a resumed download and Android's install confirmation. Its package and authority do not open the earlier cloud alpha's data. Nothing here publishes a companion APK or changes the Mac library format.

Before asking Android to install, the check build verifies the existing destination or the download that's about to be used. Matching bytes confirm a file that a previous attempt placed; a same-size mismatch, unreadable file or unknown type stops the operation. For a missing destination, the build writes a fresh `.oort-part` document, reads it back and verifies the final name and contents after rename. Earlier staging files and downloads remain in place, including the APK. The check build does not reclaim a completed build's download or abandoned parts.

A receipt is published only once all required data is verified. An update that would drop paths from an older receipt is refused. Cleanup after uninstall keeps the old receipt and its shared files: a legacy receipt contains relative names, not a way to prove their ownership or to restore them. Unrelated files and directories are never traversed for removal. Real companion variants remain disabled. The Android document provider offers no atomic no-replace guarantee against an unrelated concurrent writer; the check build's preflight and final verification are not such a guarantee.

## Checks

- `python3 scripts/tests/PhoneLibrary/check.py` checks the connector boundaries and inventories the shared synthetic cases. The `mac/` file is the inventory of a synthetic archive made with the Mac publisher.
- `gradle -p android :app:testDebugUnitTest :drive:testDebugUnitTest :cloud:testCheckUnitTest :cloud:assembleCheck` checks launcher state, fake Drive, and the separate companion when an Android toolchain is available.
- `CloudFilePlacementChecks` also runs on a plain JDK. Compile `CloudFilePlacement.java` and its test under `android/cloud/src/{main,test}/java/io/github/sofianbll/oortnx/cloud/`, then run `io.github.sofianbll.oortnx.cloud.CloudFilePlacementChecks` with those classes on the classpath. It uses only memory doubles for interruption, mismatched contents, and unconfirmed rename.
- `android/tools/cloud_check.py` drives the signed synthetic pair in a disposable emulator with the local `fake_drive.py`. The probe covers the device/cloud chooser and the Android installer with synthetic packages only.
