# TorrentFeed

TorrentFeed 1.3.0 is a standalone video search and streaming app for jailbroken iPads running iOS 9. It is based on [AniFeed 2.0.0](https://github.com/aloadir/AniFeed/tree/1ae5bc1df21ae40aaaec4756cbc36e0edcc607d3). Both apps can be installed together. TorrentFeed uses its own settings, history, saved searches and temporary video files.

## Stage 25 — Stable release and developer handoff

The owner confirmed all manual checks for 1.3.0 on iPad 2 running iOS 9.3.5. All nine providers and 316 numbered local checks passed in the January 1, 2027 device report. See [device verification](docs/VERIFICATION.md) for scope and build identity.

Start with [AI_START_HERE.md](AI_START_HERE.md) for the reusable prompt or [HANDOFF.md](HANDOFF.md) for build instructions. The [recreation blueprint](docs/RECREATE.md), [storage contract](docs/DATA.md) and [verification guide](docs/VERIFICATION.md) document the reference implementation.

Version 1.3.0 keeps the six-tab layout and JSON schema 1. It checks damaged file progress records, rejects duplicate manifest indexes, indexes progress during backup merge, releases cached search results under memory pressure and cancels requests belonging to discarded Search screens. The offline suite now runs Following and Home alongside other regressions.

## Stage 24 — Manual JSON backups

Open **Settings → Backup and restore → Manage backups**. Export JSON saves a timestamped file in Documents and opens the share sheet. Cancelling sharing leaves the file on the iPad. Copy a backup off the device before uninstalling. Files are unencrypted and contain personal information, including magnet links, searches and watch history. Share only with trusted recipients. No backups run on a schedule.

Choose a local JSON file under **On this iPad**, use Import JSON or open a JSON file in TorrentFeed from Filza. Only TorrentFeed schema 1 files up to 8 MiB are accepted. Previewing and cancelling leave the library unchanged. Stop streaming and let refresh finish before restoring.

- **Merge** keeps the local version of a matching Following item or setting. It combines history by torrent hash and adds missing file positions. Local episode records win conflicts. Recent searches retain up to 25 entries, local first.
- **Replace** restores Following, history, watched status, recent searches and app preferences from the file. Preferences include Home, sources, filters, player, subtitle choices, language, theme and accent. A saved search may need a refresh to repopulate results.
- **Safety copy** holds the state before the most recent restore. Choose it and use Replace to undo that restore. Each restore replaces the previous safety copy. Manual exports are independent and are never automatically pruned.

Backups omit external subtitle contents, downloaded video, temporary search results, peer information, caches and diagnostic logs. If a subtitle is missing on another device, import the file separately. The JSON uses Unix seconds in tagged date objects. Restore validates the document before applying changes and uses a rollback file during the multi-file update.

## Stage 23 — Language and appearance

On first launch without a language preference, TorrentFeed reads the iPad’s preferred language and falls back to English. In **Settings → Language**, choose English, Brazilian Portuguese, Latin American Spanish, French, Italian, German or Japanese. The tabs refresh immediately. Search titles, filenames, user-entered names and technical logs retain their original text. System dialogs follow iOS. Some lower-level error messages remain in English.

In **Settings → Theme and accent**, preview Light, Dark gray or Black with 12 presets or custom RGB sliders. Tint and fill brightness adjust for contrast. The custom player follows your accent unless **Keep original player teal** is enabled. Apply saves the preview. Cancel discards it.

The Options popover leaves space for captions. The subtitle panel adjusts its height to the selected page. Run all includes a catalog check. Run python3 Tests/localization.py to verify translation columns, literal keys and format arguments.

## Stage 22 — Advanced player controls

Use **Options** at the bottom right of the custom player. Speed (0.5× to 2×), skip interval (5, 10, 15, 30 or 60 seconds), control timeout (3, 5, 8, 10, 15 seconds or Never), video size and gesture preferences are saved on the device. Defaults are 1×, 10 seconds, 5 seconds, Fit and gestures enabled. Speed depends on what the device and stream can play.

- Swipe vertically on the left to change brightness. Closing the player restores the previous brightness. Swipe on the right to adjust video volume within the iPad's system volume limit. This volume lasts for the app session.
- Pinch outward to Fill (crop) or inward to Fit (preserve the full frame). Stretch fills the player without preserving proportions. Turn Swipe and pinch off to disable these gestures.
- Tap **Lock** to block accidental player touches. Tap the locked surface to reveal **Unlock**. System controls remain available.
- Set the sleep timer for 1, 5, 15, 30, 45, 60 or 90 minutes. Elapsed time includes pauses and buffering. The timer continues across episode transitions and pauses playback on expiry. Done clears it. End of video skips the next episode countdown once.
- **Subtitles** has Track, Appearance and Sync pages. Captions move alongside the panel. Appearance shows sample text between cues. Reset appearance restores white bold text, transparent background, normal outline, 100% size and 8% position for the active profile. Track, language and delay settings stay unchanged.

## Stage 13 — Player controls

Tap the video to show or hide controls. The top bar shows Done, the filename, Sound and Subtitles. At the bottom, drag the seek bar below the playback buttons to preview a timestamp. Release it to seek. The times beside the bar show elapsed and remaining time. Double-tap either half of the video to skip the selected interval.

The outer buttons move to the previous or next playable file in the torrent, including watched files. They are dimmed at the list boundaries. Automatic playback at the end still offers the next unwatched file. By default controls hide after five seconds during playback. Subtitles move above the visible controls. A spinner indicates loading or buffering.

Turn on **Settings → Stream → Use native player controls** to restore the iOS layout the next time the player opens. The playback log reports the chosen mode. Run all checks seek limits, file navigation and buffering logic. Touch interactions require a device check.

## Stage 21 Subtitles

Open **Subtitles** during playback and use the Track page. Choose a preferred language and optional fallback. Last choice preserves the previous exact track title behavior. Off disables automatic selection. Named languages use embedded track labels, with full dialogue preferred over SDH and forced tracks in the same language. PT-BR requires an explicit Brazilian marker. Unlabeled tracks can still be selected manually.

Enable **Customize this series** before changing language, size, position, text color, font, background or outline to keep separate preferences across seasons. The series key comes from the recognized title. Unrecognized titles and films use a torrent-specific profile. Turning the option off removes the override and restores global preferences. Delay belongs to the individual video. Positive delay shows text later.

Open an SRT or WebVTT file in TorrentFeed, use file sharing, or copy it to Documents/Subtitles. From **Subtitles → External subtitles → Choose file**, select a file. File sharing on the Documents root copies new subtitle names into Subtitles. The selection is remembered by torrent and file index. Detach removes the link and retains the file. A manual embedded track or Off deactivates an attached file. Choose it again in the track list to reactivate it.

External text limits are 2 MiB, 15,000 cues and 4,096 characters per cue. Use UTF-8, UTF-16 with BOM or Windows-1252. Text cues are displayed in the player's style. WebVTT positioning, animations and rich styling are ignored. No subtitle service or account is required.

## Stage 19 Search and episode shortcuts

Tap the search field for recent searches. Type to filter the list locally, tap a suggestion to run it, or tap Done to return to results. Remove deletes one entry. Clear all asks for confirmation. Only submitted queries are saved. Repeating a query moves it to the front. Dots and underscores in typed titles become spaces, with exceptions for decimal points, quoted text and URLs. New search from title keeps the original release text.

Filter includes release year (1888–2100), season and episode. These filters work on provider result titles. Suggestions recognize equivalent episode markers such as S01E02, 1x02 and Season 1 Episode 2. Display cleanup applies to Home, Following and History. Original release titles in Search and manually assigned names stay intact.

Continue watching combines recognizable versions of an episode and uses the latest unfinished release with its own file and position. Uncertain matches stay separate. Long-press a card to resume or remove it from the row. Playing it again restores the shortcut. Removing a card keeps the original progress and History.

Future backup format should include the user preference TFRecentSearches as an array of up to 25 query strings, newest first. An absent key means empty history. TFHiddenContinue maps episode or file identifiers to the dismissed playback date. No queries are included in exported source diagnostics.

## Stage 18 Home

Home opens first. Swipe across a row to see more cards. Tap **Customize** to hide sections or drag them into a different order. Changes are saved immediately. Reset restores all five sections in their original order. Empty rows disappear automatically.

- **Continue watching** resumes the most recent unfinished file per torrent in History. It uses the same ten-second minimum and 90% completion rule as the player.
- **Next episodes** opens the next unwatched file of a saved season or an episode from a followed search. A saved season needs a known file list.
- **Recently added** shows up to 20 saved torrents and searches. Older entries without creation dates follow the dated entries in their existing manual order.
- **New releases** uses the unseen results of saved searches, sorted by date with duplicate hashes removed. Browsing Home leaves the Following badge intact.
- **Favorites** opens starred videos, episode lists or saved searches.

Home reads local records. Normal scheduled checks and opening a saved search can still refresh results as before. The Following view has quieter section headers, shorter generated search titles and less repeated card text. Renaming overrides automatic title cleanup and keeps the query unchanged.

## Stage 17 Following

Following opens in List mode by default. Grid uses locally generated title cards and adapts to rotation. The app remembers your layout, favorites filter and sort order. Search matches renamed entries, original titles and saved queries. Pull down to check for new releases.

Saved torrents are grouped into Movies and Series using release title markers. Unrecognized titles default to Movies. Hold a torrent and choose **Change section** to correct the classification or return to Automatic. A custom name takes priority over the shorter title shown on a card. The original title and magnet are preserved. Saved searches have their own section with new release counts. Video cards show progress from playback history. For a season, the progress bar includes partially played files and the count shows completed files.

Hold an entry to pin it within its section or add it to Favorites. Use **Select** to apply these actions to several items, or to remove them after confirmation. **Select all** applies only to the filtered view. **Reorder** temporarily shows the full list and lets you drag entries into manual order. Choose Manual in the sort menu to see that order within each section. Pins take precedence over all sort options.

## Stage 16 video piece cache

**Settings → Video piece cache** has its own usage display, clear button and 500 MB default limit. You can set it to 25–2000 MB. The separate 250 MB index cache and your selected startup strategy are unchanged. Balanced remains the default.

Only torrents saved in Following and releases currently visible in a followed search qualify, regardless of where playback starts. Adding a follow alone downloads nothing. When a refresh or removal drops the last matching entry, TorrentFeed removes those cached pieces. Save a release directly in Following if you want it to stay eligible after search results change.

For each eligible file, TorrentFeed keeps the opening pieces and attempts to retain approximately 60 seconds from the current playback position. It uses the MKV segment index or an MP4 sync sample when available. The actual coverage depends on completed pieces, bitrate, piece boundaries and disk space. The rolling range is capped at 64 MiB before rounding to whole pieces. Pieces above 32 MiB are skipped. The app avoids extra large reads and retains large pieces only when already present in the playback buffer. Older entries are evicted to stay within the limit. iOS can reclaim cache files.

On reopen, TorrentFeed verifies each reused piece against the torrent metadata. Missing or invalid data falls back to streaming. Peers are still needed for uncached portions and the underlying torrent session can download overlapping bytes. **Stop stream** removes temporary downloads and keeps eligible cached pieces. **Clear video cache** blocks further writes for the current file until it is reopened. An in-use mapping can remain readable until released. Neither clear button removes history, followed items or watched marks.

**Run all** includes 23 isolated video cache checks and 20 Following checks. To test on device, play a saved episode for a minute, stop the stream, relaunch and resume the same episode. Compare “video cache”, “verified startup pieces” and “startup total” in **Settings → Stream → Log**. The separate Linux test `Tests/pieces.sh` uses the libtorrent sources from the build to check 4 and 32 MiB pieces.

## Stage 15 intelligent buffering

Choose **Settings → Stream → Startup strategy**. Balanced starts at 10 seconds, Fast at 5 and Stable at 20. On the next video, the preset can adjust once after measuring payload over at least two seconds. Slower transfers get up to six seconds to produce a larger sample. A faster connection can shorten the target, while slow transfers or a single peer can increase it. Custom keeps a fixed target of 3–60 whole seconds. These are targets for video buffered ahead. They do not specify how long opening the video will take.

When resuming, the engine requests the opening data and the resume region together. MKV uses the opening segment and the indexed segment containing the resume time. MP4 uses a video sync sample when the index allows it, falling back to normal player requests otherwise. Overlapping pieces count once. Whole pieces, keyframe spacing, file length and a 24 MiB cap per range affect the actual amount buffered.

**Run all** includes 24 offline buffering checks. In **Settings → Stream → Log**, compare “Buffer plan”, “Buffer measured” and “startup total” across opens. A fixed target or a stream that finishes buffering before a rate sample is available can omit “Buffer measured”.

## Stage 14 streaming startup

**Settings → Storage and cache → Remember peer connections** starts enabled. TorrentFeed can try up to 12 public IPv4 peers per torrent that previously delivered data over outgoing connections. These addresses expire after six hours. It also keeps up to 64 IPv4 DHT bootstrap nodes and tokens identifying responsive trackers for up to 24 hours. Private torrents are excluded from peer and tracker snapshots. Turning this option off removes these records from disk and leaves the video indexes intact. Existing connections can continue.

Discovery still runs across all tracker tiers, with a shorter retry delay after failure and preference for previously successful trackers in the magnet. Actual startup depends on peer availability and piece size.

For a comparison, start a video, stop the stream, quit the app and reopen the same file. Compare **Settings → Log** entries for discovery, metadata, first peer, first payload, index preparation, buffering and player readiness. The startup total includes time spent choosing a file. Peer and payload times are sampled and can be absent when data is already local. Run all includes 24 offline startup checks. These checks never contact real peers.

## Faster reopening

**Settings → Storage and cache** controls torrent metadata and video indexes independently. Both start enabled with a shared 250 MB limit, adjustable from 25 to 2000 MB. Tap the usage row to refresh it. The oldest accessed entries are removed first. Turning a switch off stops reuse and writes for that category on subsequent opens. **Clear index cache** removes metadata, video indexes and connection data while keeping Following, file lists, watched marks and History. An already open file handle may remain in use until playback ends. iOS can reclaim cache files under storage pressure.

The first open retrieves metadata from peers and indexes only the video selected. Reopening the same torrent can reuse the file layout after checking the info hash. MP4 stores box headers, the movie index and up to 64 KiB of adjacent data for aligned player requests. MKV stores the byte ranges needed to parse its headers and seek table. No full video download is scheduled by caching. Playback still requires video data from peers. Files without usable indexes and damaged cache entries fall back to the ordinary read path.

For a device test, open a video, wait for playback, stop it, restart the app and open the same video again. In **Settings → Log**, look for “torrent metadata hit” and “MP4 index hit” or the hit count for MKV index ranges. Run all includes 15 isolated cache checks.

## Multi-file torrents

Open a saved torrent once to discover its playable files. Following then shows the watched count and percentage. Tap the entry to view the stored, numerically sorted file list, even before connecting to peers. Choose a file, continue the most recently interrupted video, or use Mark all. Each file has its own watched toggle. Manual changes reset the affected resume points.

Progress belongs to the torrent hash and original file index. Reaching 90% by playback or seeking marks the file watched. Replaying keeps that mark. When playback ends, **Play now** and **Cancel** appear for ten seconds if another unwatched video follows. Leaving the app cancels the countdown. Episodes, extras and samples count if playable.

Clearing History removes resume points and retains watched marks and multi-file lists. The file list contains names and sizes. Temporary downloads and persistent video pieces are managed separately. Run all includes 13 isolated multi-file tracking checks.

## Episode and season filters

Choose **Filter → Advanced filters → Separate episodes/seasons** in Search or a followed search. **All** keeps every release that matches the other filters. **Episodes** matches individual episode markers such as S01E03, 1x03 and Episode 3. **Seasons** matches titles with a season marker and no episode, plus complete season packs. Ambiguous ranges and unmarked titles remain available under All. Matching uses title text and cannot confirm every episode is present.

## Player

Double-tap the left or right half of the video to seek back or forward by the configured interval (ten seconds by default). The target stays within the video. A jump to unbuffered data may take time. For large pieces the playback cache retains one shared piece. Other active readers and the system player also use memory. The log records resident memory at player readiness, playback stalls and memory warnings.

## Saved torrents and searches

Install 1.3.0 over 1.2.7 to keep your settings, saved searches and history. Each new follow remembers the sources selected when it was saved. If you previously chose only Nyaa, switch to All sources to try the new providers.

Tap a release in Search to **Add to Following**, **Copy magnet link**, or start a **New search from title** with the full release text. Expand a group first to choose a release. **Follow this search** saves a refreshable query. Its Sources picker applies to that query only. Existing Nyaa restrictions can be cleared in the editor.

A saved torrent keeps the original magnet, title and provider details. It does not download video or refresh with saved searches. Tap a single video in Following to open the player. Availability still depends on peers. Hold a row to rename or delete it, edit a search, or copy a saved magnet. Run all includes 20 isolated checks for Following.

## Episodes in Following

Open a saved search in **Following**. Tap a season to collapse it or an episode to see ranked releases. The app remembers your choice of **Episodes** or **Releases** independently of Search. Episodes are ordered numerically within each series. Gap notices refer to numbers between episodes in the full cached feed, including hidden results. They do not establish whether an episode aired.

**Continue watching** uses the most recently opened unfinished episode in the visible groups and resumes its original torrent and file. **Next episode** selects the next visible unwatched episode after your latest activity in that series, skipping gaps. With no activity it starts at the first visible episode. Tap either shortcut to play. Title matching can miss unusual filenames or combine similarly named shows. Season packs remain available as releases.

Watched marks apply across versions of the same episode. Use **Mark watched** or **Mark unwatched** to override them. Existing completed videos are imported from History. Clearing History removes resume points and retains episode marks. Switching versions keeps each file’s own position.

## Grouped search

In Search, choose **Grouped** below the search field. Tap a group to expand or collapse it. Each release keeps its Play button, long-press magnet copy and release menu. Choose **Flat list** for the original order. Flat list is the initial default. The app remembers your view and language preference.

- Filters apply before grouping. Titles appear in the order of the first matching release. Episodes within a series sort by season and episode number. Movie years distinguish remakes. Names without clear markers and detected episode ranges stay separate.
- The group summary shows the first pick. Releases with fewer compatibility warnings rank first, followed by those with seeders, the preferred language, and the higher seeder count. Use **Prefer language** to change ranking while keeping alternatives. Use **Filter** to restrict the list.
- Recognition relies on titles, source tags and the existing iPad 2 compatibility rules. Unusual names can be grouped incorrectly. Playback and audio language are not guaranteed. Grouping runs on the device without additional network requests and leaves your saved searches intact.

| Source | Search behavior |
|---|---|
| YTS | Searches up to 25 movies by title or IMDb ID and lists each available encoding. |
| EZTV | Looks up one show via [TVmaze](https://www.tvmaze.com/) and requests its first 100 releases. Add a premiere year to distinguish remakes or enter a show ID such as tt6048596 directly. |
| Knaben | Searches the TV and movie categories of the v2 API for up to 50 results. |
| Nyaa | Keeps the existing RSS search and category filters. |
| The Pirate Bay | Searches the video category through apibay.org, up to 100 records. |
| TorrentGalaxy | Reads the first search page from torrentgalaxy.one with its search cookie. |
| AnimeTosho | Reads the search page from animetosho.org, including Base32 magnet hashes. |
| nekoBT | Reads up to 50 entries from the public Torznab RSS feed. Checks magnet hashes against the feed when provided. |
| Rutor | Reads up to 100 entries across categories. Dates are day-only and represented as midnight UTC. |

Each selected source receives the search terms needed for its lookup. EZTV title searches also send the title to TVmaze. IMDb IDs skip TVmaze. Settings → Connection tests each provider separately. Each API attempt has an 8-second timeout. A DNS or connection failure, timeout, or HTTP 502 or 504 can trigger one retry after 350 ms. EZTV uses eztv.wf first and retries on eztvx.to with the same IMDb ID and pagination. Other requests retry the original address. Certificate failures, access denials and rate limits do not trigger retries. If one provider fails, Search names it and keeps results from the others. A refresh retains the cached entries for sources that failed or were disabled.

### Automatic source tests

Open Settings → Source diagnostics → Run all. Keep the screen open during testing. Each enabled provider runs its built-in search in sequence, independent of the Search tab selection. Disabled providers are skipped. Cancel keeps partial results. Export opens the iPad share sheet. Copy puts the report on the clipboard. Each run replaces Documents/TorrentFeed-diagnostics.txt.

EXT is suspended. Run all contacts only enabled providers and their normal lookup services. It also runs 38 local checks on built-in sample records, reported as Advanced filters. Release grouping runs 13 local checks for recognition, ordering and ranking. Batch grouping checks whether all distinct results survived grouping. Episode tracking runs 15 local checks using temporary files, including an upgrade from the old History format. The checks leave user data intact.

Retry failed reruns only enabled sources whose latest result was FAIL, including after restart. It appends to the report. Each summary covers its own batch. Run all starts a new report. A source may pass after an automatic retry. Review the individual attempts for the host, elapsed time, HTTP status (0 means none) and URL error (0 means none). A timeout alone leaves the phase unknown. For transport failures the diagnostic screen separately samples DNS and TCP port 443 on the affected host. This later check can differ from the original request. The last TLS observation can come from a previous connection.

PASS means every parsed result has a title, source ID, date and a magnet matching its hash. PARTIAL means only some qualify. EMPTY means the request succeeded without results. FAIL means a request or parser failed or no returned records qualified. SKIP indicates a disabled provider. The report includes test terms, timings, HTTP and TLS details, errors and counts. It excludes saved searches, playback history and result links. This checks metadata only.


Batch merge checks the combined records from the built-in queries. Duplicate control checks four local sample rows with two distinct hashes. These checks are separate from the source totals.

### Progressive search

Search shows results after each response and counts completed sources, including failures. Records with the same valid 40-character hexadecimal info hash share one row with all source names. The first provider in registry order supplies the title and magnet. Peer counts use the maximum reported values. Equal titles with different hashes stay separate. Following stores merged rows and retains source labels during partial refreshes.

Catalogue searches use a single page, so older episodes can be missing. Availability and playback depend on the network, peers and codecs.

### Filtering results

Open Filter in Search or a followed search. Advanced filters update the current results locally as sources finish. Search remembers one set and Following shares another set across followed searches. They do not change saved queries or refresh notifications. Clear all resets the current set, sorting, seeders and upload age. In Search it also resets the Nyaa category.

- Choose one resolution (480p, 720p, 1080p or 2160p), codec (H.264, H.265 or AV1), content type (Movies, Series or Anime) and language tag, or leave each at Any.
- PT-BR looks for explicit Brazilian tags. Portuguese includes broader labels. Language tags can refer to subtitles. Dual audio only looks for explicit dual-audio labels.
- Enter whole numbers for season, episode, size in MiB or minimum seeders. The limits are inclusive. Blank clears a limit. A size filter excludes unknown sizes. A GiB is 1024 MiB.
- The iPad 2 compatibility option hides likely unsupported formats such as HEVC, AV1, VP9, 10-bit and 4K. Unmarked results can still appear. The app does not inspect media streams during search.

All active filters must match. Missing metadata can exclude relevant releases. A movie and an anime tag can describe the same release. Season and episode matching uses common title patterns such as S02E03 and 2x03.

### Choosing sources

Open Search → Sources to choose providers. All sources includes every enabled provider, including new ones added in future releases. To pin a specific list, clear All sources, check one or more names and tap Apply. Cancel or tap outside the panel to discard changes. The current search runs again when its selection changes.

Settings → Sources controls which providers are available. Disabling the last source pauses searches and refreshes. Cached results, playback and History remain available. Enabling a previously selected source restores it unless you changed the selection. The Connection section offers a separate test for each provider.

In Search → Filter, scroll to Nyaa category to choose Everything, Live action or an anime category. Clear all resets this category to Everything. Editing a saved search uses its own category.

### Provider development

Implement TFProvider and register the instance in TFProviderManager. Give it a stable identifier. Each search returns a cancellation handle and calls its completion asynchronously on the main thread. Return an empty array for a successful search with no matches or a nil array with an error for a failure. Store each original magnet in AFItem when available.

TFSearchCoordinator runs up to three requests per search. It preserves source order, reports individual errors and ignores late completions after cancellation.

## Features

- **Home** opens first and groups local playback and Following shortcuts in scrollable rows.
- **Following** stores torrents and searches, checks for new releases and shows a badge.
- **Search** uses YTS, EZTV, Knaben, Nyaa, The Pirate Bay, TorrentGalaxy, AnimeTosho, nekoBT and Rutor. Nyaa categories apply only to Nyaa. Each result shows its source.
- **Stream** accepts magnet links, plays compatible MP4 and MKV files and offers file selection, subtitles and audio tracks.
- **History** keeps the most recent 50 torrents and remembers the playback position for each video.
- **Settings** includes three themes, automatic refresh, stream logs, automatic tests and individual provider diagnostics.

Nyaa returns at most 75 recent matches. Some results may contain no video. Prefer H.264 up to 1080p on iPad 2. HEVC, AV1, 10-bit and 4K video are unsupported. Temporary videos are cleared on launch, on opening a different torrent or via Stop stream. The engine does not support HTTPS trackers.

BitTorrent shares pieces while downloading. Only use material you have permission to download and share.

## Install and check

Open the built .deb in Filza and choose Install. Respring if the icon does not appear.

1. Check that TorrentFeed has its own teal icon and that AniFeed still opens.
2. Open each tab in both orientations. Confirm the six tabs listed above and version 1.3.0 in Settings.
3. Run Source diagnostics and export the report. Check that changing themes keeps Settings selected.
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
sudo apt install build-essential clang gobjc libgnustep-base-dev libblocksruntime-dev python3 zlib1g-dev
Tests/run.sh
python3 tools/verify_release.py
```

These tests cover source selection, restoring preferences, and disabling all sources. They use simulated sources for queueing, cancellation, late replies and partial failures. They also cover parsing, sorting, filtering, date corrections, magnet links and history. For the binary import check, install Python LIEF and run tools/check_imports.py with the executable and the unpacked iPhoneOS9.3.sdk directory. Playback and UI checks require an iPad.

## Credits

The application retains the [MIT license](LICENSE) of AniFeed. Root certificates come from Mozilla via certifi (MPL 2.0). The build downloads libtorrent (BSD) and FFmpeg (LGPL 2.1 or later) and uses Boost (Boost Software License). TorrentFeed is independent of Nyaa.
