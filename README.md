# TorrentFeed

TorrentFeed 1.0.2 is a standalone video search and streaming app for jailbroken iPads running iOS 9. It is based on [AniFeed 2.0.0](https://github.com/aloadir/AniFeed/tree/1ae5bc1df21ae40aaaec4756cbc36e0edcc607d3). Both apps can be installed together. TorrentFeed uses its own settings, history, saved searches and temporary video files.

## Stage 3

Install 1.0.2 over 1.0.1 to retain your saved searches, settings and history. Existing cached results are read as Nyaa entries. The search screen, previews, refreshes and connection test use the same provider manager.

### Choosing sources

Open Search → Sources to choose providers. All sources includes every enabled provider, including new ones added in future releases. To pin a specific list, clear All sources, check one or more names and tap Apply. Cancel or tap outside the panel to discard changes. The current search runs again when its selection changes.

Settings → Sources controls which providers are available. Disabling the last source pauses searches and refreshes. Cached results, playback and History remain available. Enabling a previously selected source restores it unless you changed the selection. The Connection section offers a separate test for each provider.

In Search → Filter, scroll to Nyaa category to choose Everything, Live action or an anime category. Clear all resets this category to Everything. Editing a saved search uses its own category.

### Provider development

Implement TFProvider and register the instance in TFProviderManager. Give it a stable identifier. Each search returns a cancellation handle and calls its completion asynchronously on the main thread. Return an empty array for a successful search with no matches or a nil array with an error for a failure. Store each original magnet in AFItem when available.

TFSearchCoordinator runs up to three requests per search. It preserves source order, reports individual errors and ignores late completions after cancellation. Nyaa is the only registered source in this build.

## Features

- **Following** stores searches, checks for new releases and shows a badge.
- **Search** uses Nyaa RSS. The initial category is Everything. Choose Live action to narrow results to live-action videos. Each result shows its source.
- **Stream** accepts magnet links, plays compatible MP4 and MKV files and offers file selection, subtitles and audio tracks.
- **History** keeps the most recent 50 torrents and remembers the playback position for each video.
- **Settings** includes three themes, automatic refresh, stream logs and Nyaa diagnostics.

Nyaa returns at most 75 recent matches. Some results may contain no video. Prefer H.264 up to 1080p on iPad 2. HEVC, AV1, 10-bit and 4K video are unsupported. Temporary videos are cleared on launch, on opening a different torrent or via Stop & delete. The engine does not support HTTPS trackers.

BitTorrent shares pieces while downloading. Only use material you have permission to download and share.

## Install and check

Open the built .deb in Filza and choose Install. Respring if the icon does not appear.

1. Check that TorrentFeed has its own teal icon and that AniFeed still opens.
2. Open each tab in both orientations. Confirm the five tabs listed above and version 1.0.2 in Settings.
3. Run the Nyaa test and copy the report. Check that changing themes keeps Settings selected.
4. Save a search, restart the app and check Following. Confirm AniFeed's saved searches are unchanged.
5. Play an authorized H.264 video and resume it from History. Confirm the Stream badge and buttons open the correct tab.

## Build on Debian 13

Install [Theos](https://theos.dev) with the Linux iOS toolchain and set THEOS. Use a project path without spaces.

```sh
sudo apt install git make curl xz-utils rsync libboost-dev fakeroot
./build-libs.sh
make package FINALPACKAGE=1
```

The package appears in packages/. Library compilation is required only on the first build or after a library change. Keep the version in control and Res/Info.plist synchronized. The target is armv7 with SDK 11.4 and deployment target 9.0.

## Test

```sh
sudo apt install clang gobjc libgnustep-base-dev libblocksruntime-dev python3
Tests/run.sh
```

These tests cover source selection, restoring preferences, and disabling all sources. They use simulated sources for queueing, cancellation, late replies and partial failures. They also cover parsing, sorting, filtering, date corrections, magnet links and history. For the binary import check, install Python LIEF and run tools/check_imports.py with the executable and the unpacked iPhoneOS9.3.sdk directory. Playback and UI checks require an iPad.

## Credits

The application retains the [MIT license](LICENSE) of AniFeed. Root certificates come from Mozilla via certifi (MPL 2.0). The build downloads libtorrent (BSD) and FFmpeg (LGPL 2.1 or later) and uses Boost (Boost Software License). TorrentFeed is independent of Nyaa.
