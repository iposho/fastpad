# Agent rules

FastPad is a small native macOS text editor (Swift, SwiftUI, AppKit). Its main property: it loses nothing. Tabs, drafts and unsaved edits survive quitting and rebooting.

Read first: `README.md` and `docs/development.md` (build, tests, how saving works).

## Branches and pull requests

- `development` is the integration branch: branch feature/fix work from `development` and open pull requests into `development`.
- `main` holds released states only: release PRs go from `development` into `main` (merge commit, not squash), followed by an annotated tag `vX.Y.Z` on `main`.
- Hotfixes branch from `main` and open a PR into `main`; after merging, back-merge `main` into `development`.
- Do not merge and do not push to `main` or `development` directly.
- CI (`.github/workflows/ci.yml`) runs the tests and the build on every pull request and push to `development`/`main`, and `main` requires it to pass. Report the local results and the PR link.
- The repository is public: no keys, tokens, email addresses or personal paths in code, tests, commits or comments.

## Build and checks

macOS with Command Line Tools:

```bash
scripts/test.sh
scripts/build.sh
```

`swift build` may not work; that is known. Tests are scenarios in `Tests/main.swift`; XCTest is not needed. `scripts/test.sh` sets its own temporary `FASTPAD_SESSION_DIR`; set one yourself for manual runs.

## Constraints

- Do not touch the real user session (`~/Library/Application Support/com.local.FastPad`). Set `FASTPAD_SESSION_DIR` for any run.
- Do not install the app into `/Applications`. Do not quit or kill a running FastPad.
- No external dependencies.
- Never write document text, file names or paths to the app log.
- Keep `docs/help.en.md` and `docs/help.ru.md` in the same section structure (a test checks it). When behavior changes, update both help files and `docs/development.md`.
- The license is MIT. Do not change it without the user's explicit request.

## Documentation

Developer docs are in English under `docs/`. The user guide is bilingual. Keep `README.md` short and avoid repeating content between README, the help files and `docs/development.md`.

## Final report

State what was done, what was checked, what could not be checked, and link the pull request.
