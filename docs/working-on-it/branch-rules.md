# Branch and release rules

GitHub protection for the exact-candidate workflow is **not active** at this stage. Apply it only after the staged validation below.

## Branches

| Branch | Use | Rule |
|---|---|---|
| `main` | The product, as released or about to be | Exact-candidate procedure below |
| `alpha/windows`, `alpha/android`, `alpha/ios` | Alpha work for one system | Not merged through a pull request until it lands on `main`. No force-push, no deletion |
| `feat/*`, `fix/*`, `chore/*`, `docs/*` | Short work branches | Named by topic, never after an agent or a tool. Deleted after merge |
| `release/*` | A release line when two versions must be kept | No force-push |
| `ci/candidate/<SHA>` | Complete CI for a single commit | Name the full commit SHA; never move a candidate ref |

Name branches after the work, not after the tool that made them.

## `main`

1. Review the change and wait for its targeted checks to pass.
2. Prepare the merge commit with the current `main` as first parent and the approved branch head as second parent. Push that commit once to `ci/candidate/<SHA>`. If either parent changes, prepare and test a new candidate.
3. Wait for the explicit **`Oort CI / Complete`** success on that SHA in [complete CI](../../.github/workflows/ci-complete.yml). A skipped, missing or stale result does not count.
4. Advance `main` to that commit without recreating it. Run the normal post-push confirmation.

The planned protection requires that GitHub Actions check, includes administrators, and bars force-push and deletion. It must permit a fast-forward of the tested merge commit rather than requiring a new merge through GitHub.

## Tags and releases

- Protect tags matching `v*` and `*-v*`, for example `v0.5.0` and `windows-v0.1.0-alpha.1`. Only the maintainer creates them.
- A release is created by `scripts/release.sh`, run by the maintainer. CI checks the code and does not publish anything. See the release section of [development](development.md#release-packaging).
- A release tag never moves. A fix is a new version.

## Commits and identity

- Commits are made with the project identity. Keep the authors of imported commits unchanged, as [CONTRIBUTING](../../CONTRIBUTING.md) explains.
- Signed commits are **not** required now. Requiring them is a later choice, once the maintainer's signing key is set up outside the repository.

## Verification before applying

Compare the old and new check inventory on the same source checkout, confirm that a Windows-only change runs only Windows, and show that an absent or stale candidate cannot advance `main`. After applying protection, read it back through the API and verify that it rejects untested commits without rejecting the exact green candidate.
