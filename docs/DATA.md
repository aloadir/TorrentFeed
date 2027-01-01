# Data and migration contract

The package and bundle identifier is app.torrentfeed. The app is separate from AniFeed. A new platform should import a user-authorized copy of a JSON backup into a private test data store. Do not copy a live iOS preferences domain or use private data in fixtures.

## Locations inside the app sandbox

| Location | Meaning |
|---|---|
| Library/TorrentFeed/series.plist | Ordered Following array, including favorites and manual names |
| Library/TorrentFeed/UUID.items | Regenerable result cache of a saved search |
| Library/TorrentFeed/history.plist | Recently played torrents, normally capped at 50 on opening an item |
| Library/TorrentFeed/history.plist.files | File manifest and progress by torrent hash |
| Library/TorrentFeed/history.plist.episodes | Episode-level watched decisions and dates |
| Library/TorrentFeed/Before-restore.json | One replaceable local safety copy |
| Library/TorrentFeed/Restore.pending | Rollback snapshot during restore, checked before the first UI build |
| Library/TorrentFeed/stream-log.txt and stream-log-previous.txt | Private playback diagnostics that can contain titles and tracker URLs |
| NSUserDefaults, application domain | Settings, source IDs, home rows, subtitle profiles and recent searches |
| Documents | Timestamped manual JSON exports and TorrentFeed-diagnostics.txt |
| Documents/Subtitles | User-provided subtitle files |
| Library/Caches/TorrentFeed | Temporary video, Indexes and Pieces. Disposable, excluded from migration |

## JSON schema 1

The exact reader and writer are in App/TFBackup.m. A JSON document has **eight** top-level keys. New fields require deliberate versioning. The size limit is 8 MiB. Dates use an object with the sole key "$date" containing Unix seconds, potentially fractional. Do not convert values to milliseconds or localized date strings. Empty restored sections really are empty, so do not test Replace on a personal installation with a synthetic file.

| Key | Type and use |
|---|---|
| format | Literal string TorrentFeed |
| version | Number 1, independent of the application version |
| created | Tagged date |
| following | Ordered array of AFSeries records. UUID ident is required. savedTorrent holds an AFItem dictionary when present. Preserve query, sources, seen hashes, dates, ordering, flags and user-defined names. |
| history | Array of records with hash, title, magnet, name, date, file, videos and spots |
| files | Object keyed by 40-character info hash. Each value contains files and spots. File rows contain index, name and optionally detail. |
| episodes | Object keyed by normalized episode identity. Each value contains watched and date. |
| settings | Only explicitly supported keys. See prefType and prefsOK, including TFSubProfile. and TFSubFile. prefixes. |

AFItem.dictionary uses t for title, h for hash, u for torrent URL, p for page URL, z for size text, c for category, d for date, s and l for seeders and leechers, r and k for trusted and remake, plus source, sources, language and magnet. Older Nyaa records may synthesize a magnet. Preserve the lowercase 40-character hash identity and the original magnet when available.

Spots map decimal strings of original torrent file indexes to arrays. Read [positionSeconds, durationSeconds], optional third peakFraction, and optional fourth tagged update date. A peak of at least 0.9 means watched. A manual mark can use zero position and duration with peak 1. Legacy two-number records use position divided by duration. A resume starts at ten seconds or later and is suppressed for watched files. Never substitute sorted row number, filename or release title for the file index. A saved search UUID, exact torrent hash and normalized episode identity serve different purposes.

## Restore behavior

- Decode and validate before writing. Preview the date and counts. Cancel is side-effect free. Stop a stream and finish refresh before restoring. Keep backups private. They contain search terms and magnet links in readable text.
- Merge preserves local rows by UUID and saved torrents by hash. Imported progress supplies missing file indexes. Incoming pack, incoming History, local pack and local History are applied in that order. Local settings and episode entries win matching keys. Recent searches combine local-first up to 25. A matching query alone does not prove two saved searches are identical.
- Replace restores the supported model and preferences. External subtitle contents, peer discovery, result caches and video data stay outside the JSON. Refresh saved searches if their results are absent. Subtitle references may need reattachment.
- Write a rollback snapshot and the one safety copy before installation. The current implementation writes individual plists atomically and updates whitelisted preferences, then removes the pending marker. An incomplete restore is retried as a rollback on startup. Never delete a pending file as a troubleshooting shortcut. Manual exports remain separate. There are no scheduled backups.
- For schema changes add an explicit reader for the previous version and fixtures for missing optional data, cross-version round trips, merge, replacement, interrupted restore and low storage. Keep a separate off-device export. Older binaries cannot be assumed to read a future schema.

Find synthetic examples in TFBackupReport, AFHistory.packReport and AFStore.homeReport. They are isolated from user storage. For a port, compare the resulting model, visible labels and correct file identity after a restart. Byte ordering of JSON object keys is immaterial.
