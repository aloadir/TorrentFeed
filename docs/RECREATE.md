# Product and implementation blueprint

Use the shipped sources as an executable reference. For an iOS continuation, start from this tree. For a new implementation, agree on target OS, UI toolkit, migration and distribution with the owner. Keep a separate app identity until replacement is explicitly chosen. No user database or network service is needed to render the first screen.

## Component map

| Layer | Authoritative source files | Responsibilities |
|---|---|---|
| Application | App/main.m, AFUI.m, AFSettingsController.m | Tab order, lifecycle, document routing, colors, rebuild of screens after preference changes |
| Library | AFStore.m, AFSeriesController.m, AFBuilderController.m, AFResultsController.m | Saved searches, individual magnets, refresh, rank and episode actions |
| Home | TFHome.m, TFHomeController.m | Local cards, normalized names, continue and next episode selection |
| Discovery | TFProviderManager.m, TFSourcePreferences.m, TFSearchCoordinator.m, AFClient.m | Provider registry, selected versus enabled sources, bounded fan-out and retry |
| Adapters | TFNyaaProvider.m, TFNyaaFeed.m, TFJSONProvider.m, TFJSON.m | Query URLs, host-specific parsing of RSS, XML, HTML and JSON |
| Search | AFSearchController.m, TFSourcesController.m, AFItemFilterController.m, AFCore.m | Suggestions, sorting, filtering, release parsing and grouping |
| Progress | AFHistory.m, AFHistoryController.m | Torrent, per-file and cross-release episode state |
| Streaming | AFStreamController.m, AFStream.mm, Engine/StreamCore.cpp and .hpp | One active torrent, metadata, file choice, piece scheduling, loopback HTTP server |
| Media | Engine/Mkv.cpp, MkvPlayer.cpp, TsWriter.cpp, AudioConverter.cpp, Subtitles.cpp | Container indexing, transport stream generation, audio conversion, subtitle extraction, MP4 resume |
| Storage | Engine/IndexCache.cpp, PieceStore.cpp, Startup.hpp | Discovery data, index ranges, bounded video pieces and buffering policy |
| Playback | AFPlayer.mm, AFPanels.m, TFPlayerControls.m, TFPlayerLogic.h, TFSubtitles.m | AVPlayer lifecycle, gestures, controls, captions and next-file countdown |
| Appearance | TFStrings.m, Res/Interface.txt, TFAppearance.m, AFUI.m | Locale selection, 12 swatches, RGB, contrast and player tint |
| Portability | TFBackup.m, TFBackupController.m | JSON validation, merge, replace, safety copy and document picker |
| Troubleshooting | TFDiagnosticsController.m, TFProbe.h, AFLog.m, AFLogController.m | Source diagnostics and separate playback logs |

Paths without a directory in the table are relative to the first file's directory. Header files describe the module contracts. The AF names are used throughout the live app. No MyAnimeList tab, credentials or integration belong in the recreation.

## Suggested reconstruction sequence

1. **Create the offline shell.** Match the six tabs below and use synthetic records to exercise navigation. Implement storage and schema-1 import into an empty test profile first. Keep the original export unchanged. Test all themes, rotation and cold start before networking.
2. **Build discovery behind an adapter interface.** Use Tests/providers.h and Tests/test.m as offline examples. Each request returns a cancellation handle and delivers one asynchronous response. Start no more than three per search. Ignore superseded results. Publish progressively in stable source order. Distinguish empty success, partial failure and total failure. Preserve raw titles and original magnets. Collapse exact valid info hashes before grouping. Retain contributing sources and maximum seed and peer counts. Never merge two different hashes solely on title.
3. **Implement filters and grouping independently.** Apply all enabled constraints to the merged batch. Separate episodes and seasons using title markers. Keep uncertain results in All. Preserve all variants, rank the first pick by compatibility, seed availability, language and seed count. Test title normalization against years, episode numbers and release tags. Do not treat title tags as verified media properties.
4. **Integrate the library and progress.** Use the identities in DATA.md. Test a season with file indexes 7, 3 and 11 in display order. Selecting the second row must play index 3. After 90% completion and a rewind the file stays watched until explicitly cleared. Reopening a saved multi-video item shows the file list. A release may represent a single episode, an entire season or a movie.
5. **Integrate playback separately.** Use authorized fixtures. The stream moves between Idle, Metadata, ChooseFile, Buffering, Ready and Error. MP4 supports byte ranges. MKV uses indexed segments and local playlists. iOS uses AVFoundation for playback. For another OS, adapt player events, audio session, filesystem, app lifecycle, networking and signing. Audit Apple-dependent C++ code before reuse. A direct magnet URL is not a playable AVPlayer resource.
6. **Add caches and fault recovery.** Retain independent limits and clearing actions. Verify pieces before reuse, and fall back on a missing or damaged entry. Preserve the single shared playback buffer for large pieces. Test process restart, failed requests, partial refresh, low memory, seek storms and interrupted restore.
7. **Match the diagnostic workflow.** Keep automatic checks isolated from personal data. A source PASS does not assert playable video or working UI. Track discrepancies against the reference on-device checklist in VERIFICATION.md.

## Screen acceptance criteria

- **Home** launches first. Horizontal card rows for Continue watching, Next episodes, Recently added, New releases and Favorites are individually hideable and reorderable. Omit empty rows. Show one resume card per recognized episode using the most recent release. Long-press removal hides it without deleting History.
- **Following** has Movies, Series and Saved searches. List and Grid, favorites, pins, search, sorting, manual reordering and bulk selection persist where applicable. Long-press offers rename, edit search where applicable, classification, pin, favorite and delete. Multi-file packs show watched counts, per-file actions, Continue and Mark all. Followed searches support Episodes and Releases, expandable seasons, watched state and alternative releases.
- **Search** keeps 25 recent terms with local suggestions, individual removal and Clear all. Sources supports All or a nonempty subset. Disabled providers stay excluded. Filters include year, codec, resolution, content, episode/season scope, language, season and episode numbers, size, seeders and compatibility. Nyaa category applies only to Nyaa. Preserve original release names. Support flat and grouped displays. A title opens the action menu including Follow, copy magnet and search from title. Play remains separate.
- **Stream** accepts a magnet or a result. Start, Play, Videos and Stop reflect actual state. Show progress, transfer rates, storage and failure reasons. The custom player's bottom seek bar sits below transport controls. Support time preview, configurable skip on double tap, previous and next, speed, sleep timer, lock, auto-hide, brightness and volume swipes, pinch and Fit/Fill/Stretch. A ten-second next-episode countdown offers Play now and Cancel. Keep the native controls fallback.
- **History** displays normalized names, resumes each original file and handles records with incomplete metadata. Distinguish removing a Continue card from clearing playback history.
- **Settings** has seven UI languages with English fallback, three themes, accent preview and the original teal player option. Include provider toggles, refresh preferences, buffering, cache management, diagnostics, backup and version. Subtitle Track, Appearance and Sync panels support embedded tracks and external SRT/VTT, preferred and fallback language, per-series overrides, delay, style and live preview.

## Compatibility decisions

Stable provider IDs in order are nyaa, yts, eztv, knaben, tpb, tgx, tosho, neko and rutor. The registry and TFSearchURL are authoritative for transport details. EZTV can perform a TVmaze lookup. Preserve the existing fallback and failure policy. Do not treat the initially proposed provider list as the shipped list. EXT is suspended. Previously dropped provider investigations remain closed.

Use plain text for technical exports. Keep user-facing strings in English, Brazilian Portuguese, Latin American Spanish, French, Italian, German and Japanese. Do not conflate UI language, search ranking preference, audio language and subtitle language. Dark themes can still have light iOS popovers. Verify contrast with very light and very dark custom colors.
