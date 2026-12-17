# Changelog

All notable changes to this project will be documented in this file.

## [v0.7.2-dev] - Unreleased

### Added
-

### Changed
-

### Fixed
- Daily collection snapshots and other scheduled jobs now run even if the Scryfall update fails.
- Scheduled data updates retain detailed logs and send failure summaries to cron's configured mail recipient.

### Security
-

### Infrastructure
-

## [v0.7.1] - 16/12/2026

### Fixed
- Fixed collection value history snapshots stopping after 18/11/2026. The nightly
  Scryfall bulk import aborted on a date-based collector number ("20240802") that
  overflowed the mediumint `cards_scry.number` column, the quarantine side effect
  removed the bulk file, and the source tracker then fatally errored on the missing
  file under `set -e`, so `collection_snapshots.php` never ran.
- `ScryfallCardRecordMapper` now clamps out-of-range collector numbers to the signed
  mediumint maximum instead of overflowing; the verbatim value is still preserved in
  `number_import`.
- `ScryfallBulkSourceTracker` no longer throws an uncaught exception when the local
  bulk file is missing (e.g. quarantined); it logs a warning and skips the state write.
- `setup/data_updates.sh` nightly/weekly runs now execute independent steps
  (`collection_snapshots.php`, `cleanup_tokens.php`, `weekly_exports.php`) via
  `run_step`, so one failing step can no longer starve the rest of the pipeline.
- Bulk import failures now email the admin (`ScryfallBulkCommand` failure
  emails), closing the gap where a broken nightly run failed silently for a
  month because only success/skip paths sent mail and the CLI error handler is
  not registered.
- `setup/data_updates.sh` now has an exit trap that emits a loud ALERT summary
  on non-zero exit or when `run_step` steps failed, and `/etc/cron.d/mtgc`
  (plus `setup/cron_mtgc.crond`) sets `MAILTO` so cron mails that summary.
  Previously all cron output was redirected to the log file, so cron never
  alerted on failure.

### Security
- Dependency updates resolving all `composer audit` advisories:
  phpmailer/phpmailer 7.1.1 -> 7.5.0 (header injection via unvalidated
  Priority property and related fixes), spomky-labs/otphp 11.5.0 -> 11.6.0
  (HOTP/TOTP uncaught TypeError and label validation advisories),
  guzzlehttp/guzzle 7.15.5 -> 7.19.0 with psr7 2.13.8 and promises 2.6.2
  (proxy credential disclosure, host-validation bypass, header misparsing).
- Dev tooling: phpunit/phpunit 11.5.56 -> 11.5.58 and halaxa/json-machine
  1.2.6 -> 1.2.7 (dependabot PRs #118/#119).

### Infrastructure
- Watch item: date-based collector numbers (8-digit values such as "20240802" on
  `unk`/`ounk` acorn cards, 674 rows as of 16/12/2026) are clamped to the signed
  mediumint maximum in `cards_scry.number`, so they collide at 8388607 in that
  column. Verified low impact: the main browse/sort queries and card navigation
  (`CardNavigation`) already order by a `REGEXP_REPLACE`-derived numeric key from
  `number_import`, so set browsing and prev/next navigation stay correct; only
  deck/import print-picking (`ORDER BY release_date DESC, number ASC LIMIT 1`)
  sees degenerate (but stable) order for these cards. Tracked with the migration
  path (widen to `INT`) in `local/WORK_REMAINING.md`.

## [v0.7.0] - 17/09/2026

### Added - 17/09/2026
- Added `schema_metadata` table as a dedicated singleton for database schema version
  tracking. A baseline row (`id=1, schema_version=1`) is seeded on fresh install.
- Added `tools/maintenance.php` — CLI tool to apply schema update migrations from the
  command line. Discovers `schema_v*.sql` files in `setup/`, reads the current
  schema version from `schema_metadata`, and applies migrations sequentially
  up to the latest version. Supports multi-version and suffixed migration files
  (`schema_vNNN.sql` and `schema_vNNN_<name>.sql`).
- Added `src/MTG/Bulk/MigrationRunner.php` — testable service class for migration
  execution with advisory locking, maintenance state preservation, per-migration
  version verification, and concurrent runner prevention.
- Added `tests/TestMysqli.php` — mock mysqli class for MigrationRunner tests.
- Added `tests/MigrationRunnerTest.php` — production-path tests covering migration
  directory resolution, filename parsing, version gap detection, maintenance mode
  lifecycle, partial failure handling, and final version verification.
- Added `tools/.htaccess` — denies HTTP access to the tools/ directory.
- Added `docs/SCHEMA_UPDATES.md` — documentation for schema update management,
  migration file conventions, and the maintenance script.
- Added `bulk/image_webp_migrate.php` to fetch remote WebP variants for existing
  card JPEG caches in resumable batches, with validation and an explicit
  post-success JPEG deletion option.
- Added an opt-in stale card-image cache cleanup mode to `image_webp_migrate.php`.
  It validates UUID and set-directory pairs against `cards_scry` in batches,
  excludes `deck_photos`, reports without mutation by default, and requires
  `--delete-stale` before removing files.

### Changed - 17/09/2026
- Scryfall card and face images now prefer WebP `grid` sources with `normal`
  JPEG fallback. Existing JPEG caches remain readable, while missing images,
  new cards, and explicitly refreshed cards or sets are stored as WebP.
- WebP migration summaries now separate legacy JPEG, existing WebP, downloaded
  WebP, and deleted JPEG byte totals so dry-run results are not misleading.
- WebP migration now supports bounded test runs with `--limit=N`; a later run
  with `--delete-jpeg` can clean matching JPEGs even when WebP files already
  exist.
- Successful WebP migrations now update the matching card image URI fields in
  database batches, before optional JPEG cleanup.
- Bulk card imports now replace legacy Scryfall JPEG image URI fields whenever
  the incoming record provides a WebP path, even when the existing content hash
  does not indicate a change.
- Live cache misses and explicit refreshes now map legacy Scryfall
  `normal/...jpg` URLs to the corresponding `grid/...webp` source, so new
  downloads do not create additional JPEG caches during migration.

### Fixed - 17/09/2026
- Fixed `tools/maintenance.php` migration directory path to resolve from the
  repository root (`dirname(__DIR__) . '/setup'`) instead of `tools/setup`.
- Fixed no-op path to run preflight checks before enabling maintenance mode,
  preventing the site from being left in maintenance mode when no migrations
  are needed.
- Fixed `extractVersion()` regex to support suffixed migration filenames
  (`schema_vNNN_<name>.sql`) and to require exactly three zero-padded digits.
- Fixed migration discovery to reject duplicate version numbers as fatal errors.
- Fixed migration chain validation to detect and reject version gaps (e.g.
  applying v003 without v002).
- Fixed `multi_query()` error handling to check `$db->error` after each SQL
  statement, not just whether execution started.
- Fixed final version verification to compare against the expected latest
  version and fail the run on mismatch.
- Fixed empty `schema_metadata` table handling to avoid undefined index errors.
- Fixed partial failure path to exit(1) before disabling maintenance mode,
  keeping the site protected when migrations fail.
- Fixed maintenance state preservation — original state is read and restored
  rather than always toggling on/off.
- Fixed per-migration version verification to check schema_version after each
  migration, not just at the end.
- Fixed concurrent runner prevention with MySQL advisory locking.
- Fixed WebP migration option parsing so \`--after=<UUID>\` loads validation before
  checking the resume cursor.

### Security - 17/09/2026
- Added `tools/.htaccess` to deny HTTP access to the tools/ directory,
  preventing CLI-only scripts from being executed via web SAPI.
- MigrationRunner acquires a MySQL advisory lock to prevent concurrent
  schema migration execution.

### Infrastructure - 17/09/2026
- Extracted migration logic into `src/MTG/Bulk/MigrationRunner.php` testable
  service class. The CLI script now acts as a thin wrapper.
- Updated `docs/SCHEMA_UPDATES.md` with accurate preflight/maintenance mode
  lifecycle, concurrency controls, and partial failure recovery steps.
- Apache, service-worker caching, and the container GD build now support WebP
  card images alongside legacy JPEG cache files.

## [v0.6.7] - 26/08/2026

### Changed - 26/08/2026 (2)
- Documented the Composer dependency maintenance and deployment process for
  root-owned bare-metal installations and persistent container vendor volumes.
- Admin set-image reloads now require an explicit choice between primary-language images and all-language images;
  all-language reloads also require confirmation.
- Collection CSV exports now include export provenance, rarity, card type, strict per-finish USD prices and values,
  and a row value while remaining compatible with collection re-imports.

### Security - 26/08/2026 (2)
- Updated composer dependencies for security vulnerabilities

### Infrastructure - 26/08/2026 (2)
- The container backup helper now detects whether the running database container is managed by Docker or Podman,
  with explicit environment overrides for ambiguous or non-default setups.

## [v0.6.6] - 26/08/2026

### Fix - 26/08/2026

- The data-update wrapper now resolves in-tree application paths automatically and supports an explicit
  `MTG_APP_ROOT` when installed separately, instead of embedding a deployment-specific path. Container installs use
  the image's document root automatically and ship cron configuration that works without path changes.

## [v0.6.5] - 26/08/2026

### Added - 26/08/2026

- Added Dwarven (`dw`) to selectable and displayable card languages.

### Changed - 26/08/2026

- SMTP diagnostics now accept readable debug levels and write PHPMailer protocol traces to the application DEBUG log.
- Admin configuration now selects SMTP diagnostic detail and warns when SMTP debugging is inactive because the log
  level is below DEBUG.
- Email messages are now declared as UTF-8 so names and future content with accented characters render correctly.
- Email settings now clearly distinguish the visible From/Reply-To address from an optional bounce envelope sender,
  which defaults to the visible address.
- Extracted the Scryfall bulk script workflow into `ScryfallBulkCommand`, leaving the CLI entrypoint as a bootstrap
  wrapper while preserving its card, tag, sync-state, test, notification, and error-handling modes.
- Extracted Scryfall rulings and manifest workflows into dedicated import services, leaving their CLI entrypoints as
  bootstrap wrappers.
- Centralized Scryfall import table, column, and index prerequisites in `ScryfallSchemaGuard`.
- Replaced dynamic mapped-card variable assignment in the card import runner with explicit mapped-field access.
- Moved Scryfall card inclusion and skip decisions into `ScryfallCardImportPolicy`.
- Added Scryfall bulk-source tracking so unchanged Oracle/art tag files can skip reprocessing after a successful import.

### Fixed - 26/08/2026

- Saving settings now reports an unwritable configuration file in the admin page instead of failing into the error page.
- SMTP diagnostic entries no longer include PHP's internal anonymous-function label in their caller details.
- Card detail previous/next navigation now follows the complete primary-card sequence across languages, while explicit
  non-primary printings continue through their selected language.

### Security - 26/08/2026

- Docker bootstrap now applies explicit private permissions to the persisted
  configuration directory and credentials ini; native-install documentation now
  specifies safe service-account ownership and read-only deployment options.
- Docker setup now generates unique MySQL credentials on first use and stores
  them in a private persistent secrets file instead of committed Compose values.

## [v0.6.4] - 2026-07-04

### Added - 2026-07-04

- Added Scryfall Oracle/art tag bulk ingestion and storage for future tag-based search.
- Added Scryfall illustration IDs to card bulk imports for future art-tag search joins.
- Added backend advanced-search criteria support for Scryfall Oracle and image tag searches.
- Added advanced-search controls for Scryfall Oracle and image tag searches.
- Added Scryfall Oracle and image tag summaries to card detail pages.

### Changed - 2026-07-04

- Extracted Scryfall tag bulk import logic from the main Scryfall importer into a dedicated bulk import class.
- Extracted Scryfall bulk HTTP/download/file-iteration helpers from the main Scryfall importer.
- Extracted Scryfall card record normalisation from the main Scryfall importer.
- Extracted Scryfall card import SQL and bind field ordering from the main Scryfall importer.
- Extracted Scryfall card import batching and persistence orchestration from the main Scryfall importer.
- Extracted Scryfall data sync-state update and backfill SQL from the main Scryfall importer.
- Advanced tag-search selection now disables incompatible top-level search options while preserving Name and New.
- Card-detail Scryfall tag summaries now render inside a collapsed Tags disclosure section with clickable tag searches.
- Multi-term Scryfall tag searches now match each term independently on tag boundaries instead of substrings.

### Fixed - 2026-07-04

- Changed advanced tag search predicates to avoid correlated Scryfall tag lookups on every card row.

### Infrastructure - 2026-07-04

- Aligned install, Docker, and developer documentation with the single `data_updates.sh` Scryfall data workflow.
- Docker bootstrap scripts now copy only `setup/data_updates.sh` into the persisted scripts directory.

## [v0.6.3] - 2026-07-04 (release 4)

### Added - 2026-07-04 (release 4)

- Added schema support for caching Scryfall card manifest update timestamps.
- Added a Scryfall manifest import script that caches paginated `/cards/manifest` update data for each language
  present in `cards_scry`.
- Added schema support for local Scryfall data/image sync state separate from the manifest mirror.
- Added a Scryfall sync-state data backfill entrypoint.
- Added a manual-only Scryfall data reset entrypoint for destructive full refreshes.

### Changed - 2026-07-04 (release 4)

- Scryfall sets, rulings, migrations, and manifest endpoint URLs are now defined in game rules.
- Scryfall manifest imports now commit rows in transaction batches instead of one row at a time.
- Scryfall manifest downloads now enforce a 10-second pause between API requests.
- Scryfall card bulk imports now mark data sync state for added cards and content updates, excluding price-only
  changes.
- `setup/data_updates.sh` now orchestrates Scryfall data updates for new installs, manual destructive refreshes,
  nightly runs, weekly full refreshes, collection snapshots, and trusted-device cleanup.

### Removed - 2026-07-04 (release 4)

- Removed per-job setup wrappers for Scryfall data updates in favour of `setup/data_updates.sh`.

## [v0.6.2] - 2026-07-04 (release 3)

### Changed - 2026-07-04 (release 3)

- Scryfall card and rulings bulk imports now prefer JSONL bulk files and stream `.jsonl.gz` records directly.

## [v0.6.1] - 2026-07-04 (release 2)

### Security - 2026-07-04 (release 2)

- Updated vulnerable Composer dependencies flagged by Dependabot: `spomky-labs/otphp`, `guzzlehttp/guzzle`, and
  `guzzlehttp/psr7`.

### Infrastructure - 2026-07-04 (release 2)

- Updated `phpmailer/phpmailer` to 7.1.1.

## [v0.6.0] - 2026-07-04

### Changed - 2026-07-04

- Hardened state-changing workflows to use explicit request methods, CSRF validation, and ownership checks where
  appropriate.
- Standardised stable native/PHPDoc type contracts across the main application classes and matching test doubles.

### Fixed - 2026-07-04

- Scryfall bulk import now rejects unsupported import types before using type-dependent state.
- Session FX setup now initializes its currency/rate state before optional conversion checks, preventing undefined
  currency variables when FX is configured without a user or default target currency.

### Security - 2026-07-04

- Advanced search set filters now validate set codes at the entrypoint and bind selected sets as SQL parameters,
  preventing query manipulation through `set[]` values.
- Email 2FA and password-reset code verification now increments attempts and deletes successful codes for the
  correct user, preventing stale reusable codes when code row IDs differ from user IDs.
- Profile two-factor authentication actions now require CSRF tokens, and setup cancellation is limited to unverified
  app provisioning so cross-site posts cannot disable active 2FA.
- Deck duplication now uses the authenticated session user as the destination owner and verifies ownership of the
  source deck before exporting or copying it.
- Deck text exports now validate the requested deck id and require ownership before downloading a deck list.
- Set image reload AJAX requests now require server-side admin authorization before starting the background reload job.
- Card detail deck membership output now escapes deck names and group usernames before rendering, preventing stored
  HTML/script injection through renamed decks.
- Collection value refresh now uses the authenticated user's session collection table and rejects mismatched requested
  table names before recomputing values.
- Login Turnstile verification now fails closed for login submissions that omit the
  `cf-turnstile-response` field, preventing direct POST bypass of the server-side challenge.
- Admin card deletion and image refresh actions now require POST, CSRF validation, and UUID validation.
- Admin user-management POST actions now require CSRF validation, with tokens included in the new-user and
  update-users forms.
- Collection deletion now uses POST with CSRF validation, collection import POSTs are CSRF-guarded, and deck
  create/delete actions validate CSRF before mutating state.
- Header quick-search output now validates card IDs and escapes rendered HTML attributes before inserting results.
- CSV exports now require CSRF tokens, and CSV email sends require POST instead of GET.
- AJAX referrer validation now parses URLs and compares normalized paths exactly instead of using substring matching.

### Infrastructure - 2026-07-04

- Completed a repo-wide variable declaration and typing audit across `src/MTG/Auth`, `src/MTG/Cards`,
  `src/MTG/Core`, selected admin/profile helpers, callbacks, fragments, and test stubs.
- Preserved documented PHPDoc-only `mysqli` seams where native database types would break existing test doubles or
  adapters.
- Added regression coverage for the new security gates and documented future coding standards in `AGENTS.md`.

## [v0.5.11] - 2026-04-27

### Fixed - 2026-04-27

- Login form fields now expose standard username/current-password autofill metadata to improve mobile password
  manager detection.

## [v0.5.10] - 2026-04-11

### Changed - 2026-04-11

- Advanced search set selector now submits immediately when a set option is double-clicked in `index.php`.
- Header inline JavaScript now renders as a single consolidated `<script>` block in `includes/header.php`
  without changing execution order or behavior.
- Quick header AJAX search now retries without the `primary_card` filter when a 3+ character primary-card
  search returns no matches, allowing foreign-language names to resolve.
- Quick header AJAX search now chooses the displayed matched name in SQL, so accented foreign-language
  `printed_name` and `flavor_name` matches no longer fall back to the base English name.
- Quick header AJAX search now highlights accented matches correctly and appends the row language code when
  results come from the multilingual fallback search.
- Quick search accent-insensitive display formatting is now centralized under `MTG\Core\Text\SearchTextHelper`
  with regression coverage for accented highlighting and fallback language suffix rendering.
- Quick header AJAX search now uses SQL-derived match positions for result highlighting so non-Latin matches
  follow the actual database match field and render `<strong>` correctly.
- Quick header AJAX search SQL field lists are now generated from single ordered arrays in `ajax/ajaxsearch.php`,
  reducing duplication across matched-name, match-position, and filter clauses.
- Quick header AJAX search parameter assembly now builds `WHERE` field params in forward order to match the
  generated SQL clause order more directly.
- Quick header AJAX search input parsing is now extracted to `MTG\Core\Text\QuickSearchInputParser`, reducing
  entrypoint complexity and adding focused parser regression coverage.
- Quick header AJAX search SQL building and fallback execution are now centralized in
  `MTG\Core\Text\QuickSearchService`, reducing AJAX entrypoint responsibilities and adding query contract tests.
- Quick header search now correctly parses collector numbers supplied after a closing set bracket, so shortcuts
  like `(m13) 215` behave the same as `(m13 215)`.

### Fixed - 2026-04-11

- Service worker now catches network failures for `.php` requests and returns a controlled `503 Offline` response
  instead of an unhandled rejected fetch promise in production.
- Advanced search ability fulltext queries now match the `cards_scry` combined ability index again, fixing fatal
  `Can't find FULLTEXT index matching the column list` errors.

## [v0.5.9] - 2026-03-24

### Changed - 2026-03-24

- Collection import now supports ManaBox CSV in addition to MTGC and Delver Lens formats.
- Collection batch import SQL execution now chunks large prepared statements to stay under placeholder limits.

### Fixed - 2026-03-24

- UUID-driven collection import now performs a rudimentary name sanity check (when name is provided) and
  warns/skips on name mismatches while allowing set/collector-number differences.
- Batch import now validates import mode explicitly and treats row-level finish incompatibility as full-row skips
  for consistent actioned card totals.
- Collection import now fails fast when batch SQL execution fails, rather than continuing as a successful import
  summary path.
- Header rendering now tolerates missing `$ctx` in non-bootstrap pages (such as `error.php`) instead of fataling.
- UUID-based collection import now normalizes escaped quote sequences in incoming card names before DB cross-checks
  (for example `\"` in CSV), preventing false mismatch warnings for correctly matched quoted names.
- Collection import with "Deck" enabled now skips deck creation and alerts the user when total imported card
  quantity exceeds 200.
- Deck detail random-draw preview strip images now participate in async image refresh swaps (when starting on back.jpg).
- Deck detail async image refresh now prioritizes visible random-draw strip cards ahead of bulk deck-list image checks.
- Async image refresh now forces front-image swaps for any remaining back-image DOM targets for a card ID, even when
  backend change flags are false.
- Deck detail random re-draw now re-queues refreshed strip card IDs after fragment replacement to ensure new draw
  DOM nodes receive async image swaps.
- Deck detail async image queue now clears per-card queued state after each check completes, allowing re-draws to
  trigger fresh async checks for previously seen card IDs.
- Deck detail random-draw queue handling now forwards force-swap options and applies a direct strip-image fallback
  update so cards fetched asynchronously replace any remaining back.jpg tiles in the visible random draw row.
- Deck detail now caches async-resolved front image paths by card ID and reuses them on random redraw so previously
  resolved cards can render immediately in the strip instead of briefly starting on back.jpg.
- Deck detail async image swaps no longer apply the brief brightness pulse, reducing visual noise during random-draw
  load/re-draw updates while retaining existing hover/zoom interactions.
- Random draw strip async image updates now swap immediately (no opacity fade), removing the remaining refresh flash
  while keeping the row's load/re-draw slide animation.

### Infrastructure - 2026-03-24

- Added regression coverage for `includes/header.php` include paths that do not provide `$ctx`.
- Added collection import coverage for UUID rows with escaped quotes in card names.
- Added regression coverage to confirm batch import exceptions abort flow before orphan cleanup runs.

## [v0.5.8] - 2026-03-10

### Fixed - 2026-03-10

- Reduced index image-refresh lock contention by closing the PHP session in `ajaximagecheck.php` before running
  image diff/fetch work, so concurrent async card image checks no longer serialize on a single session lock.
- Reduced grid render overhead by reusing one `ImageManager` instance per index page render instead of creating
  one instance per card row.

## [v0.5.7] - 2026-02-27

### Added - 2026-02-27

- Added Quenya to 'pretty' language name support

## [v0.5.6] - 2026-02-27

### Changed - 2026-02-27

- Card detail now renders `qya` (Quenya) header names with local Alcarin Tengwar webfonts from `/fonts/alcarin/`.
- `cards_scry` schema definition now includes printed type/text fields for core and face records, and uses
  `MEDIUMTEXT` for core `ability` to align with face ability storage.
- Scryfall bulk import now maps non-empty `printed_type_line` and `printed_text` fields for core cards and
  card faces (`f1_`/`f2_`).
- Card detail now queries printed text fields and supports Oracle/printed toggles where relevant.
- Added local Phyrexian substitution webfonts (`Phi_horizontal_gbrsh_2.woff/woff2`) and wired `ph` header
  rendering to the `font-horizontal-phyrexian` class.
- Card detail printed abilities text now forces language-specific fonts for `qya` and `ph` across core/f1/f2
  ability sections.
- Planeswalker loyalty icon replacement now handles Phyrexian printed-text loyalty prefixes (roman numeral
  forms such as `+Ⅰ`, `-Ⅱ`, `-Ⅹ`) and `-X` variable costs.
- Arena-only cards now show links section for searching printings.

### Fixed - 2026-02-27

- Index/card images now force an async refresh with a cache-busted swap after image load errors.
- Image load error handling now deduplicates in-flight async refreshes per card to avoid duplicate race requests.
- Index/card image rendering now treats unreadable local images as missing so placeholders render instead of 404s.
- Card detail manual image refresh now forces a swap to the refreshed card image instead of remaining on the placeholder.
- Set image reload now correctly counts `ImageManager::refreshImage()` failures after the return contract changed to arrays.
- Prevented duplicate-key fatal errors in `scryfalljson` during card detail/API refresh races by using an upsert for Scryfall JSON writes.
- Bulk test-mode imports now rebuild `cards_scry_test` from `cards_scry` each run to avoid stale-schema failures
  after table definition changes.
- Card detail now skips the TCGPlayer link label for non-paper cards.

### Infrastructure - 2026-02-27

- Added deterministic ImageManager test coverage for unreadable local image handling (placeholder fallback).
- Added PHPUnit coverage for `ImageManager::refreshImage()` success/failure array contract to prevent caller regressions.
- Service worker static asset precache now includes local Alcarin Tengwar font files.
- Service worker static asset precache now includes local Phyrexian webfont files.
- Added `THIRD_PARTY_LICENSES.md` with attribution/license references for Alcarin Tengwar and Andrew Gioia
  icon fonts (Keyrune and Mana).

## [v0.5.5] - 2026-02-05

### Changed [v0.5.5]

- FX refresh now runs asynchronously and shows an updating state for missing rates.

### Fixed [v0.5.5]

- Long-running FX and price refresh AJAX calls now release the session lock before external requests.
- Deck hero image now resets or advances when the current hero card is removed.

## [v0.5.4] - 2026-02-04

### Added [v0.5.4]

- Added CardUtils::colourIdentity for Mana Icons color indicator output.

### Changed [v0.5.4]

- All pages now render mana and rules symbols using Mana Icons font replacements.
- Colour identity now renders the colorless icon when no colours are present.
- Card detail now shows colour identity in the title row.
- Colour identity icons now use the displayed colour combination for aria labels.
- Card detail no longer shows the color pip logo in the header.
- Fixed missing CardUtils import in the deck detail colour identity fragment.
- Colour identity now maps four-colour combos to Mana Icons class ordering.
- Planeswalker abilities now render loyalty up/down icons for +/− values in card detail.
- Colour identity now exposes a shared meta helper and raw normalizer for deck logic.

### Fixed [v0.5.4]

- Double-sided cards not displaying mana cost on index "List" view

### Infrastructure [v0.5.4]

- Added PHPUnit coverage for Mana Icons font replacement output.
- Added PHPUnit coverage for colourIdentity.

## [v0.5.3] - 2026-02-02

### Infrastructure [v0.5.3]

- CSS assets now include the service worker version query string to ensure cache busting on deploy.

## [v0.5.2] - 2026-02-02

### Added [v0.5.2]

- Decks list edit mode now offers an Export action for selected decks (single or bulk zip).
- Decks list edit mode now supports bulk deck type changes.

### Changed [v0.5.2]

- Deck export filenames now use a `{decknumber}-{deckname}.txt` format.
- Deck import now hides the Import button until a file is selected.
- Decks edit mode can now be dismissed with the Escape key.
- Decks export/delete actions now share a single selection panel.
- Bulk deck type changes now reload the decks list after completion.

### Fixed [v0.5.2]

- Deck imports now abort and remove newly created decks when no cards are added.
- Decks list export/delete buttons no longer clip drop shadows.
- Deck type updates now treat no-change updates as success.
- Decks edit action panel now accommodates the delete button.

## [v0.5.1] - 2026-01-14

### Added [v0.5.1]

- Deck list import button now creates decks from uploaded files, using embedded Deckname headers when present.
- Deck list import now supports clipboard paste input.
- Deck list edit toggle with checkbox selection for deletions.

### Fixed [v0.5.1]

- CSS minifier now preserves custom property names inside calc expressions.
- Deck imports now accept single-slash split card names (e.g. Moxfield) by normalizing to double slashes.
- Deck imports now ignore CSV header rows with UTF-8 BOMs to avoid false warning entries.
- Bootstrap direct log writes now honor configured timezone before emitting timestamps.

### Infrastructure [v0.5.1]

- Updated PHPMailer to v7.0.2

## [v0.5.0] - 2026-01-13

This release establishes a new internal baseline for MTG Collection, introducing a centralized bootstrap and configuration system, tightening security across all request flows, and significantly expanding automated test coverage.

### Added [v0.5.0]

- AppContext and AppConfig bootstrap layer with centralized initialization and error handling.
- Secure bootstrap (bootstrap_secure.php) that attaches authenticated SessionUser context to requests.
- Typed SessionUser accessor for all secure pages.
- Unified AJAX response helpers for consistent JSON/text output.
- Centralized CSRF and referrer validation helpers.
- Optional database override support for CLI and test bootstrap.
- AppContext meta storage (e.g. service worker version, CSS version suffix).
- Extensive new PHPUnit coverage across Auth, Cards, Import/Export, Utilities, and Bootstrap.

### Changed [v0.5.0]

- Application configuration is now accessed exclusively through AppConfig (no direct INI or global config access).
- Header/footer now rely on per-page config variables for title, tier, and copyright; CSS version suffix is provided via AppContext meta.
- Database connection and settings now derive from AppConfig instead of legacy DB_* constants.
- Game rules now load via a dedicated builder and are accessed through GameRules instead of globals.
- Secure pages now consume user/session state via SessionUser instead of ambient session globals.
- Secure bootstrap now returns SessionUser directly and no longer exports legacy session globals.
- Secure bootstrap now inlines the secure session setup (secpagesetup merged).
- Bulk scripts now read config/db/logging via AppContext locals instead of ambient bootstrap variables.
- Root utility scripts now read config/db/user info via AppContext locals instead of ambient variables.
- Bulk and CLI scripts now bootstrap through bootstrap.php and no longer use legacy includes.
- Scryfall bulk helpers have been moved into MTG\Bulk\ScryfallImport.
- Card and rules helpers (symbolReplace, cardTypes, promoLookup, colour helpers) moved into MTG\Cards\CardUtils.
- Auth helpers (CSRF, password checks, login stamps, forced password changes) moved into MTG\Auth classes.
- Internal include paths now consistently resolve from APP_ROOT.
- AJAX endpoints now bootstrap via $ctx locals instead of ambient globals.
- AJAX endpoints now share a session-user helper to avoid duplicated SessionManager blocks.

### Fixed [v0.5.0]

- Collection async refresh now seeds CSRF tokens before header scripts load.
- Deck detail sideboard notes no longer render whitespace when empty.
- AJAX quantity updates accept numeric strings and reload user context correctly.
- Secure bootstrap now injects SessionUser into AppContext to avoid null session access.
- Admin IP allowlist now treats empty values consistently to prevent unintended admin lockouts.
- Login now supports skipping trusted-device auto-login via a reset flow flag.
- Password reset now consistently renders the reset form, restarts a clean session, and preserves validation messages.
- Collection view floating toggle now renders correctly in search results and updates card styling on add.
- Deck detail data include now receives the collection table name from the session user.
- Template and issues pages now pass the session user email to the menu include.
- Maintenance status is now stored in AppContext meta for header rendering (search icon now displays correctly).
- Deck detail edit panel now keeps rename and type controls in sync after type changes.
- Deck detail now refreshes hero image and auto-refreshes random draw after deck imports.
- Sets admin image reload now shows a non-blocking status toast and resets the cursor once per request.
- Profile currency updates now flash success reliably with JSON responses.
- Maintenance stub now loads jQuery before header scripts to avoid "$ is not defined" errors.
- Admin reject page now bootstraps via bootstrap.php so header/footer dependencies are available.
- Error page now handles missing/invalid ini gracefully instead of fataling.
- Forced password change now halts execution after redirecting to profile.php.
- Weekly exports accept collection.php as a valid referrer and apply any-quantity deck rules.
- Scryfall set/rulings imports correctly initialize Message after namespace imports.
- Random draw now validates URLs, allowlists classes, and validates containers.
- Deck photo upload/delete messages now render as plain text to prevent HTML injection.
- Deck rename now pre-fills existing names and resets input after failures.
- GameRules::fromDefaults() now loads the correct rules file.
- PHPUnit bootstrap no longer resets global error handlers.

### Security [v0.5.0]

- CSRF and referrer validation centralized and applied across admin, profile, collection, index, and card detail flows.
- All remaining AJAX endpoints migrated to shared CSRF/referrer validation.
- CSV exports now validate table names and restrict non-admin users to their own collections.
- Card detail notes are HTML-escaped to prevent stored XSS.
- Deck detail and deck actions now enforce unified ownership checks to prevent IDOR.
- CSV export redirects now normalize same-origin referrers and fall back to profile.php.
- Hero images and deck links are sanitized before being applied to the DOM.
- Deck names are now rendered as text in headers and AJAX responses.

### Infrastructure [v0.5.0]

- Added test coverage for:
  - SessionManager CSRF handling and login stamps
  - PasswordCheck rules
  - PasswordCheck new-user email validation
  - AppConfig normalization and redaction
  - AppContext bootstrap and ini/db overrides
  - DeckManager legality, copy limits, and actions
  - ImportExport CSV parsing and builders
  - PriceManager updates
  - ScryfallImport bulk edge cases
  - Validation, UrlHelper, TextHelper, and filesystem helpers
  - AdminSettings maintenance mode
  - UserStatus login tracking
  - AjaxResponse and ErrorHandler exit paths
- Added PHPUnit coverage to validate bulk scripts load `bulk_ini.php` via local paths.
- Added PHPUnit coverage for the Scryfall bulk test-mode import path.
- Added PHPUnit coverage for ImportExport input parsing, DeckManager import warnings, profile currency updates,
  and ScryfallImport hash-path branch counts.
- Added test coverage reports and manual-check guidance.
- Bulk scripts now use bootstrap for logging and configuration.
- Legacy includes/ini.php entrypoint has been removed.
- Password reset flow now logs key events at DEBUG/NOTICE level for easier tracing.

## [v0.4.10] - 2026-01-01

### Added (v0.4.10)

- Added `ACCESSIBILITY.md` with minimal accessibility actions and review checklist.
- Deck detail decklist now separates Planes/Phenomena and Tokens after the sideboard.
- Added flip card handling to deck detail hero image.

### Changed (v0.4.10)

- Token rows now use the standard add/remove quantity controls for quick updates.
- Commander deck token and land rows now show quantities in the card name.
- Commander deck quantity prefixes now use "x" (e.g. "4 x Island").
- Commander deck totals now include commander/partner quantities after quick updates.
- Deck export lists now break out Planes/Phenomena and Tokens into their own sections.

### Infrastructure (v0.4.10)

-

### Removed (v0.4.10)

- Admin config no longer offers loglevel 4 bulk diagnostic mode; logging now only accepts levels 1-3.

## [v0.4.9] - 2025-12-30

### Added (v0.4.9)

- Manual test stub for bulk import fixtures (`tests/manual_bulk_import_test.php`).

### Changed (v0.4.9)

- Removed bulk diagnostic logging from Scryfall bulk import.
- Added test mode for bulk import to target `cards_scry_test`, which runs two fixture passes
and reports change buckets.
- Hash lookup now re-binds result columns per execution for prepared statement reliability.
- Bulk import summary now labels no-change rows as unchanged instead of other.

### Fixed (v0.4.9)

- Deck detail touch previews now allow taps on preview images to open card detail pages.
- Card detail flip rotate now targets the visible image instead of the hidden hover image.
- Card detail hover image rotation now tracks the main image rotation for flip cards.
- Bulk diagnostic logging now buckets added vs content/price changes with per-bucket limits.

## [v0.4.8] - 2025-12-29

### Infrastructure (v0.4.8)

- Append service worker version query strings to JS asset includes to bust CDN caches on deploy.

## [v0.4.7] - 2025-12-29

### Added (v0.4.7)

- Index grid now shows a card info placeholder when images are missing.

### Changed (v0.4.7)

- Rulings import now aborts if the content_hash column or unique key are missing instead of altering schema.

### Fixed (v0.4.7)

- Sets page now loads the requested page when opened with a `page` query parameter.
- Sets page now hides initial results when loading a non-first page to avoid visible jumps.
- Card detail async image refresh more robust to avoid skipping images.
- Index async image refresh now swaps placeholders through the DOM when a local card image exists even if
unchanged, to ensure all images are updated and loaded, even if loaded async in another tab.

## [v0.4.6] - 2025-12-28

### Changed (v0.4.6)

- Async image refresh now briefly highlights refreshed images via a CSS class.
- Service worker version now loads from `VERSION` in `bootstrap.php` and is shared across pages.
- Service worker update toast now shows old/new cache versions.

### Fixed (v0.4.6)

- Index async image refresh now triggers after IAS appends new results and skips already-seen cards.
- Index async image refresh now refreshes the base card image cache entry on change (front/back).
- Async image refresh now uses a shared helper across index, carddetail, and deckdetail pages.
- Async image refresh now busts cache when updating base image cache entries.
- Async image refresh now forces a cache-busted DOM swap when a changed image is detected.
- Async refresh highlight no longer blocks greyscale collection view styling.
- Collection view greyscale now reapplies after async image swaps.
- Collection view greyscale now rechecks across grid items after async swaps.
- Top button no longer forces visible state on IAS page events without paging.

## [v0.4.5] - 2025-12-28

### Changed (v0.4.5)

- Service worker cache version now derives from the registration query string.

### Fixed (v0.4.5)

- Index async image refresh now only swaps images when the backend detects a change and restores placeholders on load errors.
- Added debug logging for async image refresh change decisions.

## [v0.4.4] - 2025-12-28

### Added (v0.4.4)

- Index.php infinite scroll now supports loading previous pages when scrolling up (IAS v3.1.0).

### Changed (v0.4.4)

- Top button now hidden when the page parameter is missing or set to 1.

### Fixed (v0.4.4)

- Infinite scroll no longer appends timestamp cache-busters to index page URLs.

### Infrastructure (v0.4.4)

- Sample Apache configs now disable caching for `index.php` to prevent CDN or proxy caching of paged results.
- Documented Cloudflare cache bypass rules for dynamic app routes.

## [v0.4.3] - 2025-12-27

### Added (v0.4.3)

- Added loglevel 4 bulk diagnostic mode to emit verbose Scryfall bulk row diagnostics.

### Fixed (v0.4.3)

- Login flow now preserves requested destinations across failed logins and trust-device prompts.
- Deck detail random draw spacing and hover behavior corrected for single-column layouts and new draws.

## [v0.4.2] - 2025-12-26

### Changed (v0.4.2)

- Service worker now shows an update toast to allow immediate refresh after new deployments.
- Service worker registration now includes a version query to force revalidation on deploy.

### Fixed (v0.4.2)

- Service worker now avoids caching HTML/fragments and uses safer asset/image caching to prevent blank renders.
- Service worker now forces PHP requests to stay network-only for safety.
- Deck detail random draw hover now detaches previews from masonry flow to restore hover behavior.

## [v0.4.1] - 2025-12-26

### Fixed (v0.4.1)

- CSS minifier now preserves media query spacing to prevent rule breakage.

## [v0.4.0] - 2025-12-26

### Changed (v0.4.0)

- Deck detail now uses a masonry-style sidebar layout with responsive stacking for notes, stats, and actions.
- Deck detail moves Random Draw below the masonry group for tall, three-column layouts.
- Deck detail adds 'hero' image section on wider screen displays (1890px+).
- Deck detail uses a scrollable deck list when the masonry is side-by-side.
- Admin panel now regenerates `css/style-min.css` before enabling minified CSS.

### Fixed (v0.4.0)

- Sets pagination now restores the correct page when navigating back in history.

## [v0.3.0] - 2025-12-25

### Changed (v0.3.0)

- Docker init now confirms the admin email will be written to the mtg_new.ini email section.
- HTTP user agent strings are now built from the app version, site URL, and admin email.
- Card detail prices now refresh via an async Scryfall call after initial render.
- Card detail and index no longer disable image caching for admin views.
- Card detail and index use placeholder images when cardimg is missing and relies on async image refresh.
- Card detail keeps the TCGPlayer link visible while async pricing loads.
- Flip buttons stay hidden until both card faces are available.
- Index image refresh now throttles async checks and yields for user input.
- Async image swaps fade in instead of snapping from the placeholder.
- Card detail JS handlers now live in `js/carddetail.js`.
- Deck detail now uses async image loading with hover/tap priority and placeholders.
- Random draw hover now prioritises async image loading.
- Deck detail functions all migrated to async updates via ajax.
- Documented deckdetail fragment dependencies and refresh flow.
- Added fragment rendering tests for deck detail and the fragment renderer.

### Fixed (v0.3.0)

- Login already-logged-in page now renders with the login-style layout instead of a blank/unstyled view.
- Trust device prompt now requires the post-login flow flag so it can’t be opened directly.
- Trust device direct access now logs an error before redirecting.
- Fixed trust device flow to log access errors after autoload setup to avoid fatal exceptions.
- Deck detail hover images now rotate split/planar/siege cards in the main list and random draw.
- Deck duplicate now retains Commander and Partner/Background status when copying decks.
- Deck export now prefixes the deck name with "Deckname:" and imports ignore that header line.
- Commander deck quantity checks now consider f1_ability/f2_ability for any-quantity rules.
- Non-Commander decks now enforce copy limits (main+side combined) with any-quantity and up-to-N overrides.
- Deck detail fragments now use a central registry and single-step mutation responses with stale-response protection
  and reload fallback.
- Deck schema now includes `deck_updated_at` (microsecond precision) for versioned deck refreshes.
- Copy-limit enforcement now uses deckwide totals; imports/quick add report capped or blocked quantities.
- CSV input parsing now avoids HTML escaping during import for accurate name matching.
- Random draw now validates inputs and escapes output to prevent client-side injection.
- Deck list sections now default to collapsed with per-section toggles and a fold/unfold-all control.
- Deck detail hover/touch and image-loading JS now lives in `js/deckdetail.js`.
- Card detail navigation now centralizes arrow key handling and adds swipe navigation.

### Security (v0.3.0)

- Deck detail ajax endpoints now require CSRF tokens; referrer checks removed from deck endpoints.
- Deck detail ajax responses and deck detail pages now disable caching to avoid CSRF token leakage.

### Infrastructure (v0.3.0)

- PHP config now suppresses display_errors and logs to mtgapp.log (container + bare metal).
- Added PHPUnit coverage for the UserAgent builder.
- Added PHPUnit coverage for async card price rendering.
- Added PHPUnit coverage for async price response payloads.
- UserAgent test now writes temp files in the workspace for CI compatibility.
- UserAgent test now stubs the expected values directly.
- DeckManager batch insert now tolerates DB stubs without execute_query for tests.

## [v0.2.2] - 2025-12-22

### Fixed (v0.2.2)

- VERSION increment only.

## [v0.2.1] - 2025-12-22

### Added (v0.2.1)

- Added: PHPUnit check to ensure `src/MTG` class names and namespaces match their file paths for PSR-4 autoloading.

### Fixed (v0.2.1)

- Resolve PasswordCheck autoloading by aligning the class filename with its namespace.

## [v0.2.0] - 2025-12-22

- Added: profile value history CSV download and weekly value history export email.
- Added: PHPUnit coverage for collection history CSV exports and core/auth/cards classes.
- Changed: weekly collection/value history/deck exports are delivered in one email, with value history attached.
- Changed: bulk card import now batches writes, logs progress, uses content/price hashes with conditional updates,
  splits update totals by hash type, and requires pre-existing hash columns (with schema updates in setup SQL).
- Changed: rulings import now uses content hashing with batched writes and cleanup of removed rulings; unique key
  uses content_hash to allow multiple same-day rulings per card/source.
- Changed: classes moved under `src/MTG` namespaces with call sites/tests updated; Composer autoload and docs aligned.
- Changed: profile currency selection is disabled when FX is globally off.
- Security: tightened escaping for GET parameters and rendered titles, and normalised `htmlspecialchars` usage.
- Fixed: bulk import mapping restored and null card faces guarded; rulings bulk JSON quarantine logging corrected.
- Fixed: email title handling corrected for HTML/plain text, CSV parsing uses explicit escapes, and error paths now throw
  exceptions for PHP 8.4 compatibility.
- Fixed: `symbolReplace` returns null on null input; TrustedDeviceManager loads Composer autoload when Message is
  unavailable.
- Infrastructure: Docker builds on PHP 8.4 with composer platform pinned to PHP 8.2.30, and entrypoint normalises
  `sets.sh` card image paths for container mounts.

## [v0.1.3] - 2025-12-16

- Maintenance release tagged 0.1.3 (no changelog was recorded at the time of release).

## [v0.1.0] - 2025-12-03

- Initial Docker/Podman packaging with bootstrap scripts (`docker-init.sh/.bat`).
- Added cron templates, backup helper, logrotate config, and systemd unit.
- Documented upgrade playbook, security hardening, and email configuration.
- Includes full Scryfall bulk workflow, composer automation, and configurable dev bind-mounts.
