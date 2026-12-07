# Changelog

All notable changes to Voce. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project follows [Semantic Versioning](https://semver.org/).

## [3.1.0] — 2026-12-07

### Added

- **MAI-Transcribe 2.5 as the default model** on OpenRouter (`microsoft/mai-transcribe-2.5`) and on Azure Speech (`mai-transcribe-2.5`). It is faster and more accurate than MAI-Transcribe 2, with better speaker diarization and keyword biasing up to 10,000 terms.
- **Azure Speech now gets the full hint set:** the glossary travels as `phraseList` and speaker labels are requested with `diarization`. Before, the Azure path sent neither, even though the parser already read speakers.
- **Cleanup fixes misheard names and acronyms.** The polish pass now receives the glossary and corrects obvious ASR mistakes (Yolanda → Jolanda, VG → WG) instead of punctuation only, the same job DaveAI does. It still never summarizes or adds facts: a reply is accepted only when the word count stays within ±10%, at least 85% of the words survive, and no speaker label is lost.

### Changed

- Cleanup and summary now run on `gpt-6-luna` (OpenRouter), the model DaveAI uses, with `max_completion_tokens` and `reasoning_effort`. `ChatClient` retries once without `reasoning_effort` if a gateway answers 400.
- The cleanup token budget scales with the chunk instead of a fixed 2,500: a full 12,000-character chunk used to truncate, fail the guard and be silently discarded.
- Stored Azure configs that still carry the old default `mai-transcribe-2` are upgraded once when read; a deliberately different id is left alone.
- Settings copy no longer claims the cleanup "never changes words".
- Version bumped to 3.1.0 (build 9).

## [3.0.0] — 2026-12-04

### Added

- **Custom provider support:** Use OpenRouter, any **Custom OpenAI-compatible endpoint** (OpenAI, Groq, Together, DeepInfra, local `whisper.cpp` / `mlx-whisper` with optional API key), or **Azure AI Foundry / Azure Speech** (`transcriptions:transcribe` + Foundry `/openai/v1/chat/completions`), with live **Test connection** validation in Settings and Onboarding.
- **Reasoning-model chat support:** Shared `ChatClient` supports reasoning models (such as `gpt-6-luna`, `o1`, `o3`) by omitting `temperature` / `max_tokens` and sending `max_completion_tokens` + `reasoning_effort` when temperature sampling is disabled.
- **CLI provider flags:** Added `--provider openrouter|custom|azure` and arbitrary `--model` IDs for custom/Azure backends, plus updated `Voce --doctor` provider diagnostics.
- **Public release workflow:** Added `.github/workflows/release.yml` to build, test, checksum, and publish `.zip` and `.dmg` release artifacts on tagged releases.

### Changed

- **SwiftUI UI refresh inside AppKit window shell:** Migrated the main screens (`IdleScreen`, `WorkingScreen`, `ResultScreen`), tabbed `PreferencesView`, `OnboardingView`, `SummaryView`, `HistorySearchView`, and `SpeakerRenameView` to SwiftUI hosted inside the existing `NSWindow` / `DropHostView` / menu-bar shell, keeping native `⌘F` Find Bar via `TranscriptTextView`.
- **Modular architecture:** Split `VoceController` into focused state, export, and preview modules; unified `CleanupPass` and `SummaryPass` onto `ChatClient`; generalized `Secrets` for per-provider Keychain/env/file storage.
- Version bumped to 3.0.0 (build 8).

## [2.3.2] — 2026-11-11

### Fixed

- **Fixed a launch/time-delayed crash (SIGSEGV)** reported as `EXC_BAD_ACCESS` inside the Swift main-actor executor check (`FlippedView.isFlipped`, `StatusDropView.draw`). Root cause: rebuilding the menu-bar status menu re-attached the shared "Recent" submenu while the previous menu still owned it, so AppKit raised `NSInternalInconsistencyException` ("Menu to be set as submenu is already a submenu of some menu."). Thrown inside a Swift task, that exception corrupted the concurrency runtime and the app crashed later inside unrelated AppKit callbacks. The rebuild now detaches the submenu first, and the settings/shortcut observers run on the main queue via plain dispatch so a future AppKit exception cannot unwind through task frames.

## [2.3.1] — 2026-11-11

### Fixed

- OpenRouter **429 responses are now treated as rate limits**, not opaque provider errors. Voce reads `Retry-After` (seconds or HTTP date), waits for it, and uses a longer exponential backoff with up to six attempts. A sustained rate limit gets a localized, actionable message and stops the batch instead of hammering the provider.
- Long files that trigger repeated 429s (for example a 95-minute recording) no longer fail after only three quick attempts.
- The retry path is covered by 123 tests, including `Retry-After` parsing.

### Changed

- Version bumped to 2.3.1 (build 6).

## [2.3.0] — 2026-11-10

### Added

- Summaries are persisted with the transcript when local history is enabled, reopen without another API call, and can be saved as Markdown from the summary window.
- **Retry failed files** from the result banner, without re-running successful files. Fatal key/network failures stop the batch; the banner keeps the successes accessible.
- Subtitle waveform timeline: waveform envelope, cue blocks, click/drag seek, play/pause of the original audio when available, and keyboard re-timing (`⌥←/→` moves a cue, `⌥↑/↓` trims its end, Shift for 1 s).
- Localization catalog validator runs in `scripts/test.sh` and CI: every static English string must have ES/FR/DE/PT translations with no duplicates or stale keys.
- Release tooling: `scripts/release.sh` builds zip/DMG/checksums; optional Developer ID signing, hardened runtime, `notarytool` submission and stapling. See `docs/DISTRIBUTION.md`.
- Archive search now also matches the optional meeting summary.

### Changed

- `TranscriptRecord` gained an optional `meetingSummary`; old records decode without it and remain readable.
- The subtitle editor keeps its table and timeline in sync, including selection and playback position.
- Version bumped to 2.3.0 (build 5).

### Security

- Summaries stay local in the history archive when enabled; they are not uploaded. The summary request sends the full transcript only after the user presses Summary.
- Release/notarization credentials are never stored in the repository; the scripts require them from the environment/keychain.

### Tests

- 122 tests, adding waveform extraction, summary persistence, old-record decoding and search-by-summary; the localization catalog check runs alongside the suite.

## [2.2.0] — 2026-11-10

### Added

- Optional AI meeting summary and action items in a separate window, with a prompt that forbids inventing facts, names, owners or dates. Regenerate and copy; never mixed into the verbatim transcript.
- Glossary learning from speaker renames: a checked-by-default option adds the new names to the local glossary, deduplicated and without touching headings.
- Local history search (`⌘⇧F` and the menu bar) across transcript text and speaker names, with context snippets and one-click open.
- Subtitle editor: editable cue text and start/end times, add/delete/align, and SRT/WebVTT/TXT export.
- Spanish, French, German and Portuguese for both the interface and the audio language, with translated static copy, dynamic strings, errors, status lines and AI prompts.
- Menu-bar drop target: drop an audio file on the waveform to enqueue it.

### Changed

- Archive search runs off the main thread and is case/accent-insensitive.
- The summary and subtitle editor are retained auxiliary windows and close cleanly; edits commit before leaving the result.
- Version bumped to 2.2.0 (build 4).

### Security

- Summary is strictly on demand: the full transcript is sent to the chat endpoint only when the user presses Summary, and the result is not stored automatically.
- History search is entirely local.
- No new telemetry or background network activity.

### Tests

- 118 tests, including summary request shapes, archive search, glossary merging, custom subtitle cues, language labels/status and error translations.

## [2.1.0] — 2026-11-10

### Added

- Multi-file queue: drop or choose several files, processed sequentially with a compact batch list and a per-file result picker.
- Editable transcript with an explicit Edit/Done mode. Edits apply to copied and saved text and are written back to history; subtitle segments stay untouched.
- `⌘S` remembers the last successful export format, and the File menu reflects it.
- Configurable global shortcut (`⌥⌘V`, `⌃⌥V`, or off) opens the file picker from any app.
- Cross-slice speaker re-identification when a repeated phrase at a seam is at least three words long.
- MOV/MP4 video import; video files are read as audio tracks.
- Offline guidance that keeps the file safe and retries in place; an empty-history state when history is enabled.
- Queue-aware discard prompts and unsaved-work protection for every transcript in a batch.

### Changed

- Result header can switch between completed files in a batch and surfaces batch failures without hiding the successes.
- Batch processing stops on fatal errors (missing/invalid key, exhausted credit, no network) instead of burning through the queue.
- Version bumped to 2.1.0 (build 3).

### Tests

- 103 tests, including cross-seam speaker mapping, edit persistence, shortcut settings, video formats and archive text updates.

## [2.0.0] — 2026-11-10

### Added

- First-run onboarding: create/link/paste an OpenRouter key, validate it live, choose model and audio language, opt into local history.
- Recent transcripts: optional local archive (100 records, `0600`, `index.json` for fast listing), one-click reopen, clear-all.
- Export `.srt` and `.vtt` with global timestamps, plus the existing `.txt`.
- Rename speakers; names apply to copy, save, subtitles and the archive.
- Audio language: Automatic, Italian, English.
- Bilingual interface (Italian/English), following the system by default.
- Menu bar waveform: open Voce, transcribe a file, recent transcripts, settings, quit.
- Rotating file log, `Voce --doctor`, “Show log” and “Report a problem”.
- Streaming base64 JSON bodies and one-slice-at-a-time processing: flat memory on long recordings.
- `VoceLinks`, `VoceVersion`, `VoceMaintenance`; `--format`, `--language`, `--model`, `--no-cleanup`, `--quiet`, `--verbose`, `--doctor`, `--version`, `--help` in the CLI.
- Tests for subtitles, speaker renaming, archive, settings, key parsing, output formats and streaming requests.

### Changed

- Settings redesigned into sections; key field is now a secure field.
- Progress is semantic (`TranscriptionStatus`) and localized instead of hardcoded strings.
- Cleanup pass chunks long transcripts (12,000 characters) so output is never truncated; the word/label guard applies per chunk.
- Faster and smaller: ffmpeg path resolved once, temp files cleaned at launch, lazy slice export, shared conservative `URLSession`.
- The app follows the system appearance consistently and uses a rounded display face; motion respects Reduce Motion.
- Bumped bundle version to 2.0.0 (build 2); added category and copyright metadata.

### Security

- The bundled glossary is now a neutral sample; no personal names ship in the app or the repository.
- History is off by default, stored `0600` in Application Support, and never uploaded.
- Logs contain no key, transcript, speaker names or full paths.
- `.gitignore` covers key files, environment files and audio recordings.

### Removed

- `ModelStore` (replaced by `VoceSettings`), `Glossary.initialPrompt`, the string-only `TranscriptStitcher.stitch`, stale planning documents and the UI audit file.

### Upgrade notes

- The Keychain key, model and cleanup preferences are preserved.
- A local `~/.config/voce/glossary.txt` is preserved. If it contains names you no longer want, use **Settings › Glossary › Restore sample** or edit it.
- History does not start automatically for existing installs; enable **Keep recent transcripts** in Settings.
