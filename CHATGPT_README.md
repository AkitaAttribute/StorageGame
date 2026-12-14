# StorageGame — ChatGPT instructions

Last updated: 2026-12-13.

Read this document first in every development conversation. Then read the relevant sections of [WORKING_HISTORY.md](WORKING_HISTORY.md), inspect the current main branch and CI, and act on the user's request. This file contains standing instructions and operational guidance only; record build history, technical investigations, feedback, and implementation notes in WORKING_HISTORY.md. Do not append chronological development notes here.

## Standing user instructions — mandatory for every development conversation (2026-11-28)

1. **Act on every prompt by default.** Unless the user explicitly requests discussion, research only, analysis only, or no changes, treat their prompts, screenshots, bug reports, corrections, and feedback as instructions to implement the applicable work in this repository. Do not respond with only a plan, diagnosis, recommendation, handoff, or an offer to implement it later. Inspect the current source, make the relevant changes, commit and push them, and verify the result. Preserve functionality the user has approved. A question about the work does not cancel an outstanding implementation request.
2. **Follow each build through to completion.** After pushing a change that triggers GitHub Actions, identify the workflow for the exact commit and monitor it until it reaches a terminal state. Do not end the task merely because a commit was pushed, a build started, compilation passed, or packaging is in progress. Verify all required tests, Windows and Android exports, and in-game update publication, where applicable.
3. **Correct failed builds and repeat verification.** If a build fails, inspect the actual failed job and logs, resolve the underlying problem, push the correction, and follow the replacement build to completion. Repeat as necessary. Do not weaken meaningful regression tests to force a pass, and do not publish a known defective candidate simply to produce a successful build. If a genuine tool/access/time limitation prevents completion, explicitly state what was done, what remains, and the exact blocker; never claim completion that was not verified.
4. **Validate the requested behavior, not merely compilation.** Where feasible, inspect actual rendered results and relevant regression tests before reporting a visual or behavioral fix. Distinguish a successful build from a verified fix. Keep progress updates concise and continue the implementation rather than treating a textual status update as completion.

These standing instructions supersede older workflow notes or handoff language that suggests stopping after analysis or leaving a requested implementation for a later conversation.

## Local-first, low-output development (mandatory)

- Prefer one shallow clone or existing local checkout of the current target branch. Fetch once, inspect relevant files together, make the complete requested change set locally, review the diff, run available tests, then commit and push once. Do not re-clone or re-read files unnecessarily.
- If network/authentication prevents cloning, use the connected GitHub API as a fallback. Pin the current commit SHA, batch the required reads and transformations, use one tree/commit/ref update with an expected SHA, and emit only compact results. Do not claim the fallback is a local checkout.
- Keep full source files, large logs, binary data and intermediate diffs out of chat output wherever possible. Filter locally or in the tool call; output only relevant excerpts, errors, counts and commit/build links. Do not repeatedly dump the same source or poll CI in tight loops. Inspect the failed job's relevant diagnostic lines rather than the entire log.
- Minimize progress narration; give concise useful milestones and a short final report covering changes, exact verification status, commit/build links and any blocker. No repeated plans, speculative explanations or restatements. Do not stop at planning or at a partial change when the remaining work is feasible.
- For visual fixes, compare the candidate with the original outfit at equivalent poses and camera angles, including the user's reported angle. Validate real continuous animation, not only isolated poses. Do not hide a failed silhouette behind a coverage patch, enlarge the skirt to fit the hoodie, or report the issue resolved solely on a passing numerical gate.
- Read only the relevant latest entries of WORKING_HISTORY.md after these instructions; record technical history and test results there instead of in chat.

## 1. Workflow and user preferences

- Repository: https://github.com/AkitaAttribute/StorageGame ; branch main. User expects actual code changes committed to main, not only plans or code snippets. Use the connected GitHub tools when available.
- Read the current main SHA/tree and relevant source before modifying. Create a tree based on current main, commit with current SHA as parent, update main with expected SHA to avoid overwriting concurrent changes.
- Inspect GitHub Actions before claiming success. If user says "Build failed", get actual failed job logs first, fix the root cause, retain meaningful regression tests, then check the new workflow. Do not simply lower an assertion to get a green build. Be explicit when queued/in progress versus successful.
- CI is the usual executable test environment. Do not claim local Godot execution or visual verification unless actually performed. Headless pass does not prove an animation looks human.
- User tests Android builds frequently using the in-game updater. Preserve existing working features and movement feel, especially when a narrowly scoped animation issue is reported.
- User prefers concise, professional responses, no emojis, no needless follow-up questions, clean links. Avoid repeatedly adjusting arbitrary angles without measuring the real mesh or investigating animation/retargeting issues.
- Research requests mean inspect credible online technical sources, actual open-source implementations and available game animation resources. Separate verified facts from architectural inspiration; do not imply we inspected unavailable proprietary files.

## 2. Build / updater / testing

- .github/workflows/build.yml runs on main push/manual. Official Godot 4.7.1 Linux editor + templates, Python + Node 22, Android Java 17. Import, startup, updater transaction and gameplay smoke before exports. Windows EXE, Android APK, both platform PCKs, public preview release. Build number = GitHub Actions run_number + 1, version 0.1.<build>. Do not change project.godot config/version baseline 0.1.0; CI stamps it. Android signing identity cached; full installer required for engine/project settings changes.
- scripts/update_manager.gd stable first autoload mounts selected PCK, scripts/update_bridge.gd supports legacy full install, scripts/update_runtime.gd patchable UI/updater. New binary ignores older installed pack. Verified size, magic, SHA-256; atomically activate metadata, retain previous pack. One click download/install, success countdown 3s then Windows restarts/Android exits. Failures stay open. Publish immutable build/run/attempt PCK names, verify anonymously downloaded bytes, manifest last. No extra APK needed for ordinary code/PCK updates; user confirmed one-click working.
- https://github.com/AkitaAttribute/StorageGame/actions ; https://github.com/AkitaAttribute/StorageGame/releases/tag/preview .
- Local commands if available:
```sh
python3 tools/fetch_assets.py
godot --headless --path . --import
godot --headless --path . --script res://tools/updater_smoke.gd
godot --headless --path . -- --storage-smoke
```
- CI timeouts updater 30s/game 45s. Logs grep for errors even when exit code 0. _smoke in main.gd tests retarget, clips, arm swing, wrist stability, shoulder/torso, skirt, carry hysteresis, prop placement/physics, doors, storage, saves and camera. Beware duplicate variable names in same GDScript function and Variant type inference errors. Use explicit typed locals where needed. Do not remove tests. When changing pose pipeline, update regression to simulate same runtime operations, not incompatible pre-deformation geometry.

## 3. GitHub connector operational notes

Use actual available tools; names/schema may change across chats. Previous working pattern (JavaScript orchestration, not shell):
```js
const repo = "AkitaAttribute/StorageGame";
const b = JSON.parse((await tools.mcp__GitHub__fetch({
  url: "https://api.github.com/repos/" + repo + "/branches/main"
})).result.content);
const path = "scripts/main.gd";
const content = (await tools.mcp__GitHub__fetch_file({
  repository_full_name: repo, path, ref: b.commit.sha
})).result.content;
// Make guarded replacements; fail if expected old text is missing.
const t = await tools.mcp__GitHub__create_tree({
  repository_full_name: repo, base_tree_sha: b.commit.commit.tree.sha,
  tree_elements: [{path, mode:"100644", type:"blob", content: revisedContent}]
});
const c = await tools.mcp__GitHub__create_commit({
  repository_full_name:repo, tree_sha:t.result.sha,
  parent_sha:b.commit.sha, message:"Describe actual change"
});
text(await tools.mcp__GitHub__update_ref({
  repository_full_name:repo, branch_name:"main",
  sha:c.result.sha, expected_sha:b.commit.sha
}));
```
- Workflow status: fetch https://api.github.com/repos/AkitaAttribute/StorageGame/actions/runs?per_page=5 , inspect workflow_runs head_sha, run_number, conclusion, html_url. Jobs: /actions/runs/<run_id>/jobs . Failure log: mcp__GitHub__fetch_workflow_job_logs({repo_full_name:repo,job_id:job.id}).result.content . Filter for SCRIPT ERROR, Parse Error, Compile Error, ERROR, FK_IDLE, ARM_SWING, ARM_CLIP, SECONDARY_COLLISION, HINGE_FACE_DOWN, STORAGE_SMOKE_PASS. Use full surrounding context where needed.

## 4. Maintaining these documents

- **Mandatory update on every push:** Before each repository push, update `WORKING_HISTORY.md` in the same commit (including documentation-only changes, fixes to failed builds, and follow-up revisions). This is a required part of the push, not an optional end-of-session task. Record what changed, why, relevant user feedback, tests already performed, and any remaining work. Record the previous build's actual outcome and link when known; mark the new build as unverified until CI finishes. Never invent results. On subsequent pushes, reconcile pending results with actual CI and carry unresolved issues forward. At the start of every new development task, read the latest history and use it to guide implementation.

- Keep this file limited to durable user directives, development workflow, and operational guidance. Only update it when those instructions change or need correction.
- Record changes, commit and workflow references, failures, test results, user feedback, approved baselines, and remaining issues in WORKING_HISTORY.md. Keep chronological entries and distinguish verified results from proposed work.
- Historical notes are not current instructions. Confirm the current source, build and release before making changes.

### Context budget and repeat feedback
- User reports repeated maximum-length errors after only a few prompts. Keep tool-result excerpts narrowly targeted, preferably under 2,000 characters per file unless a larger section is essential; never repeat full source or logs in chat. Use one pinned snapshot and a single batched change set. Do not dump intermediate reasoning, patches, or repeated status reports. Retain concise technical handoff in WORKING_HISTORY.md. Chat context limits themselves cannot be disabled by repository instructions.
- Preserve Build 93's improved arm motion; the remaining hoodie defect is the oversized exterior silhouette, not just torso coverage. Do not treat a zero-intersection test as visual acceptance. Keep the original skirt and existing coverage unless there is a demonstrated reason to change them.

### CI log size
Never print encoded images, binary payloads or full render files in workflow logs or chat. Keep visual verification images as artifacts. When retrieving logs, exclude render payload lines and cap individual line length before matching errors or printing excerpts.
