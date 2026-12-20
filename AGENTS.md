# Working in this repository

## Git

- Start every task in its own worktree on a new branch from `main`:
  `git worktree add ../modori-wt-<name> -b <type>/<name> main`.
  Never work directly in the main checkout.
- When the task is finished and needs to ship:
  1. Rebase the branch on local `main`.
  2. Squash-merge it into local `main` as one commit.
  3. Remove the worktree and delete the branch.
  4. Push `main` to `origin/main`.
- There is no release branch. A release is a `v*` tag on `main`; pushing the tag runs `.github/workflows/release.yml`, which builds every platform and publishes only after the owner approves.
- Never force-push `main`.
