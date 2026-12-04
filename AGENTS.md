# AGENTS.md

Guidance for anyone (human or agent) changing this repo. The project is a small macOS menu bar app; see
[README.md](README.md) for what it does and [docs/specs/](docs/specs/) for requirements and design.

## Build and test

```bash
./test.sh    # guards Sources/Core, compiles it with Tests/*.swift and runs the checks in three time zones
./build.sh   # builds "build/Claude Usage Bar.app" (needs the Xcode command line tools)
```

Run `./test.sh` before every commit. `Sources/Core` imports only Foundation; AppKit and SwiftUI code goes in
`Sources/App`. `./test.sh --update-baseline` records new checks in `Tests/checks.baseline`; never remove a check from it
without the maintainer's approval.

## Commits

- Message format: `<type>: <summary>`. No ticket ID, no scope.
- Types are the [Conventional Commits](https://www.conventionalcommits.org/) ones: `feat`, `fix`, `docs`, `test`,
  `refactor`, `perf`, `build`, `chore`, `style`. The existing history uses mostly `feat`, `docs`, `test` and `fix`.
- The summary is lower-case and imperative, and says what the change does, e.g.
  `feat: color the menu bar pie's whole fill by the month's pace`.
- Keep commits small: one logical change each. Tests (`test:`), behavior (`feat:` or `fix:`), refactors and docs
  (`docs:`) go in separate commits, and every commit builds and passes `./test.sh`.
