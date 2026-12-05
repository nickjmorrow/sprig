# Sprig

This repo is public: tests, fixtures, docs and comments must be generic, with no personal data. Machine-specific details live in the gitignored `CLAUDE.local.md`.

- Before calling a change done, run `scripts/check` (ruff and SwiftFormat/SwiftLint checks, then the server's pytest suite, SprigCore's Swift tests and the iPhone and Mac app builds; CI runs the same script). `scripts/check --fast` is format and lint only; `ruff format server` and `swiftformat .` fix formatting. Rules: `server/ruff.toml`, `.swiftformat`, `.swiftlint.yml`.
- Before writing or changing SwiftUI, read SharedUI's `AGENTS.md` (the `shared-ui` package the apps depend on): colors, type, spacing, radii and motion come from its tokens and the `.sprig` theme, never literals. `scripts/check` runs its lint over every UI folder (`ios/App`, `ios/Mac`, `ios/Share`, `ios/Widget`); permitted exceptions are listed with a reason in `lint/suppressions.allow`, and `lint/shared-ui/` is a synced copy, never edited here.
