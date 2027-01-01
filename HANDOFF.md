# Engineering handoff · TorrentFeed 1.3.0

The source tree builds a native iPad app. It has no Xcode project, JS runtime, cloud backend or account service. The Linux build uses Theos, Objective-C with ARC, Objective-C++ at the streaming boundary, and C++14. The original MIT attribution in LICENSE must travel with the source. See README.md for third-party credits.

| Need | Read |
|---|---|
| Give another AI a first task | [AI_START_HERE.md](AI_START_HERE.md) |
| Recreate behavior or port a screen | [docs/RECREATE.md](docs/RECREATE.md) |
| Understand storage or plan migrations | [docs/DATA.md](docs/DATA.md) |
| Reproduce checks, review changes and test the release | [docs/VERIFICATION.md](docs/VERIFICATION.md) |
| Detailed controls, limitations and source behavior | [README.md](README.md) |

## Pick the correct starting point

The Stage 24 baseline is commit 132967100e3792c97a25d5b732fc7703d46101f2. Its owner tested the full checklist on iOS 9.3.5. Stage 25 is the stable 1.3.0 release. The owner confirmed all manual checks on iPad 2 running iOS 9.3.5. The tested binary came from b3dee99288e824d7ccf9097c8adc5c4f62c19e6f. The subsequent acceptance update changes documentation only. In an exported ZIP, SOURCE.txt identifies its exact commit. The live main branch can move. For a clean branch, use the following in a new directory. Substitute the commit from SOURCE.txt if reproducing the archive.

~~~sh
git clone https://github.com/aloadir/TorrentFeed.git
cd TorrentFeed
git status --short
git log -1 --oneline
git switch -c work/next-change
~~~

Alternatively extract the ZIP into a path without spaces. On Linux run the following from the extracted project root. Archive verification assumes the included manifest. In a Git checkout, use git status instead. Reapply executable bits if extraction lost them.

~~~sh
sha256sum -c SHA256SUMS
chmod +x build-libs.sh Tests/*.sh tools/*.sh layout/DEBIAN/postinst layout/DEBIAN/postrm
python3 tools/verify_release.py
~~~

## Offline tests on Debian 13

~~~sh
sudo apt install build-essential clang gobjc libgnustep-base-dev libblocksruntime-dev zlib1g-dev python3
Tests/run.sh
TF_SANITIZE=1 Tests/run.sh
~~~

Tests/run.sh uses a fresh temporary directory under obj. It adapts the legacy GNUstep runtime in Tests/gen.py. Saved model writes run synchronously in this adapter. The iOS app keeps serial asynchronous writes. The suite exercises actual model implementations, parser fixtures, cancellation, caches and the resume parser. UIKit, AVFoundation, torrent swarms and live provider availability are outside this suite. The probe uses local test conditions. If an isolated environment disallows process tracing for LeakSanitizer, document the limitation and run ASAN_OPTIONS=detect_leaks=0 TF_SANITIZE=1 Tests/run.sh for address and undefined-behavior checks on the C++ fixtures. The default does not disable leak detection. CLANG can select a Linux host Clang and TF_GNUSTEP_ROOT can point to unpacked Debian packages with usr/include and usr/lib.

## Rebuild the installable package

1. Install Linux [Theos](https://theos.dev) with the Linux iOS compiler toolchain. Define THEOS to point at that installation. Confirm its toolchain/linux/iphone/bin/clang++ can target armv7. The reference environment used Clang 11.1.0 and Boost 1.83. Do not substitute a modern arm64-only toolchain.
2. Use a writable project directory without spaces. The first native build needs network access to the URLs in build-libs.sh, or an equivalent locally provisioned dependency tree. Neither SDKs nor precompiled dependency archives are bundled. Build with a bounded job count on small machines.
3. Obtain the iOS 9.3 SDK separately for the optional import scan. The dependency script only retains its C++ stubs. Use an SDK you are authorized to use. SDK 11.4 supplies compile headers and framework stubs. iOS 9.0 is the minimum deployment target.

~~~sh
sudo apt install git make curl xz-utils rsync libboost-dev fakeroot dpkg-dev python3-venv
test -x "$THEOS/toolchain/linux/iphone/bin/clang++"
JOBS=3 ./build-libs.sh
Tests/pieces.sh
make package FINALPACKAGE=1 -j3
version=$(awk '/^Version:/{print $2}' control)
deb="packages/app.torrentfeed_${version}_iphoneos-arm.deb"
python3 tools/verify_release.py "$deb"
python3 -m venv ../tf-checks
../tf-checks/bin/pip install lief
../tf-checks/bin/python tools/verify_release.py "$deb" --sdk "$THEOS/sdks/iPhoneOS9.3.sdk"
~~~

The packaged app lives at Applications/TorrentFeed.app. Filza installs the .deb. Retain the package identifier app.torrentfeed for upgrades. Keep control, both version fields in Res/Info.plist, the AFClient.m user agent and README.md synchronized. Rebuild dependencies after moving directories because generated headers use absolute symlinks. Cleanly rebuild third-party sources after ABI changes. Theos, SDK release URLs and host packages are external inputs, so reproducibility means matching functionality and checks rather than byte-identical packages.

## Engineering constraints

- Target a 32-bit iPad 2 with 512 MB RAM and a 1024 × 768 display. Keep byte offsets in 64-bit types. Test portrait and landscape. The Makefile links CFNetwork before Foundation and uses iOS 9.3 C++ symbol lists. Preserve these choices and match libtorrent compile flags on both sides of the bridge.
- build-libs.sh builds libtorrent 1.2.20 and audio-only FFmpeg n6.1.2. H.264 video is handled through AVFoundation. Adding a modern video decoder would change the resource budget. Check licensing obligations before distributing rebuilt libraries.
- Keep network completions serialized on main at the provider boundary. Return failure separately from a successful empty response. Cancel old searches and reject late callbacks. UIKit work belongs on main. Never retain a discarded screen through an in-flight request.
- Use the localization catalog for visible strings. English keys and six translation columns use a pipe separator with escaped newlines. Preserve format argument order. Never translate stored identifiers, source titles, filenames or technical reports. Test the names used in menu lookup and long translations on the actual iPad.
- Do not commit the user's backups, generated package directories, playback caches or SDKs. Never use real saved data as fixtures. Keep the application sandbox independent from AniFeed. The AF class prefix is still active code.
- The owner prefers small, individually testable releases, an install-over upgrade, a brief checklist and automatic diagnostics. No further roadmap stages are authorized by this handoff. Earlier proposed provider investigations and dropped roadmap features remain out of scope.
