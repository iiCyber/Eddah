# عدّة (Eddah)

Personal iPhone workout tracker for one user, Nawaf. Arabic only, RTL, offline.

**Read `docs/SPEC.md` before any work.** It is the source of truth. If a request conflicts with it, say so, then update the spec in the same change.

## Working with Nawaf

- Reply in Saudi colloquial Arabic, with English technical terms where useful. Be direct and short.
- He is technical but not a professional developer. Explain what you built and why, step by step.
- Never say something was tested if it was not. Separate what CI proved from what only his phone can prove.
- He wants one complete release, not many small ones. The only early build is the 3D and signing trial at the end of stage 1.

## Rules that must not break

1. History belongs to the exercise ID, never to the plan or the day.
2. The bundle ID `com.iicyber.eddah` never changes.
3. Every set is saved to the database the moment it is logged.
4. Every schema change is a new numbered migration with an upgrade test.
5. Backup failures are always visible to the user.
6. No network code, analytics, accounts, food tracking or AI coach.
7. The repository is public: no personal data, backups or real weights.
8. The coral colour `#EE6A54` is only for target muscles.
9. An exercise is marked reviewed only if `content/reviews.json` lists its sources.
10. Keep the MIT licence texts of the 3D project and gym3d inside the app.

## Layout

- `docs/SPEC.md`: full specification
- `content/plans.json`: weekly plans with exercise IDs, sets, ranges and rest
- `content/core-exercises.json`: 85 exercises to review, and substitutes
- `content/warmup.json`, `content/muscles-ar.json`
- `design/screens-1.png`, `design/screens-2.png`: approved look. `design/source/`: HTML of each screen, with exact sizes and colours
- `assets/AppIcon-1024.png`
- `project.yml`: XcodeGen project. `Sources/App`, `Sources/Player3D` (vendored player, its README lists our changes), `Tests`
- `Kit/`: Swift package without UI. `EddahCore` (weight rules), `EddahData` (GRDB store, backups). `swift test --package-path Kit` also works on Linux
- `content/load-types.json`: dumbbell, plates, stack and so on for the 85 core exercises
- `content/exercises-ar.json`: Arabic names and texts, for now only the names of the 85
- `Pictures/`: still picture of every exercise, made by `tools/pictures/make.mjs`
- `Data3D/`: male 3D data. Never edit by hand, use `tools/import-data`
- `.github/workflows/build.yml`: all checks. `[release]` in the commit message publishes the IPA, bump `VERSION` and `project.yml` first

## Progress

Stages are in section 15 of the spec. Stage 1 is done: Nawaf signed and ran the trial 0.1.0 on his phone. Stages 2 (`Kit/`) and 3 (start screen, warm-up, sets, rest, summary) are done. Next is stage 4. The other tabs and the cardio card are placeholders. Until 1.0 ships, migration `v1` may still be edited: then write its fixtures again (see `UpgradeTests`). After that, never.
