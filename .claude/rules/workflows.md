---
paths:
  - ".github/**"
---

# GitHub workflows

- Reference each action by the full release tag of its current major version,
  such as `actions/checkout@v7.0.0`. `test/workflows_test.dart` rejects
  `@v7` and `@v7.0`.
- Run `gh actions-lock` after you change a `uses:` line. It pins every action,
  including the actions that a composite action uses, to a commit in
  `.github/workflows/actions.lock`, and the `lockfile` workflow fails when
  that file is out of date.
- A workflow holds only the steps that every run needs; one-time setup, such
  as assigning a domain, is done by hand.
- Indent a multi-line `run: |` script consistently.
- When a change adds a check to CI, add it to `tool/presubmit.dart` too.
