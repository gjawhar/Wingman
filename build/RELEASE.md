# Release SOP (build role)

The one way an app is released from its repo (each repo carries a copy). Status: proposal, 2026-12-21. Build owns
this SOP and the tools; QA signs off before step 4; copywriting signs off the notes;
Gihad publishes. Rehearsed in PM's drill 2 with the 3.1.0 ZIP (no push, tag or publish).

Releases go through **Gihad's Chrome**: from the cloud container, tag pushes are refused
and `gh api` returns 403 when creating a release.

## Who does what

| Step | Who | Evidence left on the PR or thread |
| --- | --- | --- |
| 1. Scope frozen | Product management | release scope doc, use case ids |
| 2. Notes written | Copywriting (template: `copy/templates/release-notes-template.md`) | sign-off comment |
| 3. Build and checks | Build | `build.py --release` output, ZIP name and size |
| 4. QA sign-off | QA | checklist, simulator screenshots, acceptance criteria |
| 5. Merge | Gihad (squash) | merged PR |
| 6. Tag and publish | Gihad's Chrome, driven by Claude | release URL |
| 7. Install and field test | Gihad | diag.csv read first; FEEDBACK.md row |

## Names and versions

| | Flight Count | Wingman |
| --- | --- | --- |
| Repo | `gjawhar/FlightCount` | `gjawhar/Wingman` (private until Gihad makes it public, before its first release) |
| app.json | `apps/flightcount/app.json` | `apps/wingman/app.json` in its repo |
| Folder, key | `FlightCount4`, `flcnt40` | `Wingman`, `flcnt20` |
| Tag | `flightcount-v4.0.0` | `wingman-v4.0.0` |
| ZIP | `FlightCount-v4.0.0.zip` (app.json `zipName`) | `Wingman-v4.0.0.zip` |
| Release title | `Flight Count 4.0.0` | `Wingman 4.0.0` |

Each repo releases its own app only. Tags keep the app prefix in both repos, so they
never collide with the old `v3.x` Wingman tags that stay in `gjawhar/FlightCount`.
Before a release, the other repo's pinned copy of this app's previous release must be
green in its contract check, and after it QA pins the new release there (section 4 of
QA's contract plan). A release that needs a new spec version waits until the matching
spec PR is merged in both repos.
Versions: X.Y.Z; Z for fixes, Y for features, X for a new storage or identity rule.
3.1.0 and earlier used tags `v3.1.0`; those stay as they are.

**One version, five places (BEST_PRACTICES 10b).** `tools/build.py --release <tag>` refuses
unless all agree:

1. `app.json` `version` (the only place a person types it)
2. `app.lua` in the built folder (written from app.json; main.lua shows it on the Version row through the app)
3. `ethos_lua_manifest.json` in the ZIP (written from app.json)
4. the first heading of `apps/<app>/RELEASE_NOTES.md`
5. the tag, `<tagPrefix><version>`

## Steps

### 1-2. Scope and notes

- Product management freezes the scope; nothing else goes in.
- Copywriting writes the notes from its template into `apps/<app>/RELEASE_NOTES.md`:
  first heading `# <App> <version>`, then the body exactly as it will be pasted on GitHub
  (headline sentence, bold-titled bullets, "Your flight counts ... are kept", install line).

### 3. Build (cloud)

```
bash tools/setup_dev.sh                                   # fresh container only
python3 tools/build.py <app> --release <tagPrefix><version>
```

This assembles `dist/<Folder>/`, lints it, load-checks it under Lua 5.4 (power-up loads
nothing, create under 3k, nil-widget safe), runs the version checks above, and writes
`dist/<ZipName>-v<version>.zip` validated against FrSky Suite 2.0.1's installer rules
(manifest at the ZIP root, folder at the root, main.lua listed, no data file).
Post the output and the ZIP's size on the PR. Any problem stops the release.

Legacy (3.1.0 and fixes to it, until 4.0.0 ships): `python3 tools/make_zip.py v3.1.0`
builds `Wingman-v3.1.0.zip` from the tag with the same installer rules.

### 4. QA sign-off

QA runs CI, the simulator and the checklist on the exact commit the ZIP came from, and
signs off on the PR. A change after sign-off means a new build and a new sign-off.

**Simulator rule (Gihad, 2026-12-22).** Every release gets one full simulator run on the
final head: the release commit's message carries `[release]` (or the PR has the
`release` label), which makes CI's `sim-gate` job (`qa/sim/needs_sim.py`) run it, and
QA's sign-off links that run. Between releases the simulator runs only when settings,
saved data or flight recording change (`DATA_PATHS` in `needs_sim.py`), on `[sim]` or a
`sim` label, or by hand; small wording or layout changes get the quick checks, then the
radio. A new file that reads or writes storage or settings is added to `DATA_PATHS` in
the same PR.

### 5. Merge

Gihad squash-merges the PR to main. The ZIP is then rebuilt from the merge commit
(`git checkout <merge sha>`, then `python3 tools/build.py <app> --release <tag>`; build.py
builds from the working tree) so it matches what the tag will point at.

### 6. Tag and publish (Gihad's Chrome, Claude in Chrome)

The release is published from the GitHub web page in Gihad's own Chrome, where he is
signed in. Claude drives it; Gihad watches and can stop it.

1. **Stage the ZIP where the page can fetch it.** Commit the ZIP alone to the thread's
   `claude/...` branch (never main) at `release-staging/<ZipName>-v<version>.zip`, push,
   and note the commit hash `<sha>`.
2. Open `https://github.com/gjawhar/FlightCount/releases/new` in Chrome.
3. **Tag:** type `<tagPrefix><version>`, choose "Create new tag on publish", target `main`.
4. **Title:** `<App> <version>`. **Body:** paste `RELEASE_NOTES.md` without its first heading.
5. **Attach the ZIP:** in the page, fetch
   `https://raw.githubusercontent.com/gjawhar/<Repo>/<sha>/release-staging/<ZipName>-v<version>.zip`
   as a file and set it on the `#releases-upload` input; wait until the asset shows
   with the right name and size.
6. Leave "Set as a pre-release" off; set "latest" only for Plane health releases
   (it is the app most pilots open the page for; Flight Count releases are not "latest").
7. Gihad says "publish"; click **Publish release**. Copy the release URL to the thread.
8. **Reset the branch:** `git reset --hard HEAD~1 && git push --force-with-lease` on the
   `claude/...` branch, so the ZIP never stays in the repo history of a live branch.
9. Check the release page: the tag points at main's merge commit, the asset downloads,
   its size matches step 3.

### 7. Install (Gihad)

1. **Back up the old folder first:** on the Mac, copy `/Volumes/RADIO/scripts/<Folder>`
   to `/Volumes/RADIO/<Folder>-<old version>-backup` (as with 3.0.1). Never touch
   `scripts/FlightCountData`.
2. Install with FrSky Suite 2.0+ ("Install Lua scripts", pick the ZIP), or unzip and copy
   `<Folder>/` into `scripts/` as a merge.
3. Restart the radio. Open the widget; check the Version row shows the new version.
4. After the first flight session, send `scripts/FlightCountData/diag.csv` first.

## Rollback

| Situation | What to do |
| --- | --- |
| The new version misbehaves on the radio | Delete `scripts/<Folder>`, copy the backup folder back as `scripts/<Folder>`, restart. Flight data is untouched (it lives in FlightCountData and every format is append-only, so the old version reads the new rows; checked by the upgrade test 9e). |
| No backup was made | Install the previous release's ZIP from the releases page with FrSky Suite; then delete any module file the old version doesn't list (Suite deletes nothing). |
| The release itself is wrong (bad ZIP, wrong notes) | Gihad edits or deletes the GitHub release in Chrome and deletes the tag on the tags page; fix, rebuild, re-publish with the same version only if nobody downloaded it, else the next fix version. |

## What never happens

- No push to main, no tag or release from the cloud.
- No ZIP lists a file from FlightCountData; no install step deletes it.
- No release without QA's sign-off on the same commit.
