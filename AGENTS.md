# Working in this repository

Modori is a chat app for the AI on your own computer: a hub in Rust (`crates/modori-hub`) and a Flutter app (`app`) with a Rust core (`crates/modori-core`). `README.md` maps the folders.

If a checkout named `modori-app-dev` lies next to this one, read its `AGENTS.md` too. It holds the maintainer's rules for this computer.

## Git

- Start every task in its own worktree on a new branch from `main`:
  `git worktree add ../modori-wt-<name> -b <type>/<name> main`.
  Never work directly in the main checkout.
- When the task is finished and needs to ship:
  1. Rebase the branch on local `main`.
  2. Squash-merge it into local `main` as one commit. The subject is a short English sentence that says what changes for the user.
  3. Remove the worktree and delete the branch.
  4. Push `main` to `origin/main`.
- Never force-push `main`.

## This repository is public

- What is pushed cannot be taken back. Keep out names, email addresses, home folder paths, server addresses, keys and real conversations. Test data is invented.
- Look at new images and test data yourself before you commit them.

## Build and test

`docs/build.md` has the tool versions (Flutter must match exactly), every build and the full list of tests. The usual checks, from the root:

```sh
cargo fmt --all --check
cargo test --locked --workspace
cargo build --locked -p modori-core      # flutter test loads this library: rebuild it after changing Rust
cd app && flutter pub get --enforce-lockfile && flutter analyze && flutter test
```

- After a change to the hub, also run `cargo build --locked -p modori-hub --features test-serve && python3 scripts/test-kit.py`.
- Do not run `dart format`: the app's code is not kept in its default style.
- `flutter test` compares pictures made on macOS. Look at each changed picture before `--update-goldens`.

## Changing code

- Keep only code that is needed now. Delete what a change makes unnecessary in the same commit: functions, options, files, dependencies, tests, scripts and docs. Do not keep it for later or turn it into a comment. Git remembers it.
- People update the app and the hub separately. Each must keep working with the released version of the other.
- Read `DESIGN.md` before changing a screen.
- Do not edit generated files. Names, ids and icons come from `branding.json` through `python3 scripts/branding.py`. `app/lib/core/generated` and `crates/modori-core/src/frb_generated.rs` come from `flutter_rust_bridge_codegen generate` (`docs/modori-core.md`).
- When behavior changes, update its page in `docs/` in the same commit.
- Workflows may only use GitHub's own actions.

## Release

A release is a `v*` tag on `main`. There is no release branch.

The hub and the apps have versions of their own. Release only the part that changed. The other one is not built and keeps its version.

1. The new version is one above the latest release, whichever part that was. Give it to what changed:
   - Hub: `version` in `crates/modori-hub/Cargo.toml`, then `cargo update -p modori-hub` for `Cargo.lock`.
   - Apps: the version and the number after `+` in `app/pubspec.yaml`, and `MAC_BUILD` in `app/macos/Runner/Configs/AppInfo.xcconfig`.
2. Write `docs/release-notes/v<version>.md` in Korean, in the form of the previous one. Say whether to update the hub, the app or both. Claim only what was tested.
3. Ship it as `Release Modori <version>`, then tag that commit `v<version>` and push the tag.
4. `.github/workflows/release.yml` builds and signs what is new, tests the update and waits. Only the owner approves publishing. Never approve it yourself.
