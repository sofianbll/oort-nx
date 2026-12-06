# Branch and release rules

GitHub enforces the exact-candidate check on `main`.

## Branches

| Branch | Use | Rule |
|---|---|---|
| `main` | The product, as released or about to be | Exact-candidate procedure below |
| `alpha/android`, `alpha/ios` | Alpha work for one system | Not merged through a pull request until it lands on `main`. No force-push, no deletion |
| `feat/*`, `fix/*`, `chore/*`, `docs/*` | Short work branches | Named by topic, never after an agent or a tool. Deleted after merge |
| `release/*` | A release line when two versions must be kept | No force-push |
| `ci/candidate/<SHA>` | Complete CI for a single commit | Name the full commit SHA; never move a candidate ref |

Name branches after the work, not after the tool that made them.

## `main`

1. Review the change and wait for its targeted checks to pass.
2. Bring the pull request branch up to date with the current `main`.
3. Push the head commit of that pull request once to `ci/candidate/<SHA>`, where `<SHA>` is the full SHA of the pull request head. If `main` or the head changes, the candidate is stale: update the branch and push a new one.
4. Wait for the explicit **`Oort CI / Complete`** success on that SHA in [complete CI](../../.github/workflows/ci-complete.yml). A skipped, missing or stale result does not count.
5. Merge with the GitHub button. The protection reads the status on the pull request head, so the green candidate is the exact commit that merges.

Only when `main` is advanced by a direct push (not the usual path) is the older form used: prepare a merge commit with the current `main` as first parent and the approved branch head as second parent, push that commit once to `ci/candidate/<SHA>`, and advance `main` to it without recreating it.

Protection requires that GitHub Actions check, includes administrators, and bars force-push and deletion. It permits the merge of a pull request whose head is the tested candidate, and a fast-forward of a tested merge commit.

## Tags and releases

- Protect tags matching `v*` and `*-v*`, for example `v0.5.0` and `windows-v0.1.0-alpha.1`. Only the maintainer creates them.
- `scripts/release` only builds local packages. CI builds and verifies the packages; the maintainer promotes the verified artifacts. See [development](development.md#release-packaging).
- A release tag never moves. A fix is a new version.

## Commits and identity

- Commits are made with the project identity. Keep the authors of imported commits unchanged, as [CONTRIBUTING](../../CONTRIBUTING.md) explains.
- Signed commits are **not** required now. Requiring them is a later choice, once the maintainer's signing key is set up outside the repository.

## Verification before applying

Compare the old and new check inventory on the same source checkout, confirm that a Windows-only change runs only Windows, and show that an absent or stale candidate cannot advance `main`. After applying protection, read it back through the API and verify that it rejects untested commits without rejecting the exact green candidate.
