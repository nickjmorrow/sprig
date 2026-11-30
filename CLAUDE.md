# Sprig

This repo is public: tests, fixtures, docs and comments must be generic, with no personal data. Machine-specific details live in the gitignored `CLAUDE.local.md`.

- Before calling a change done, run `scripts/check` (ruff and SwiftFormat/SwiftLint checks, then the server's pytest suite and SprigCore's Swift tests; CI runs the same script). `scripts/check --fast` is format and lint only; `ruff format server` and `swiftformat .` fix formatting. Rules: `server/ruff.toml`, `.swiftformat`, `.swiftlint.yml`.
