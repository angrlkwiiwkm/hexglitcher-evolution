# Repository publication decisions

This source snapshot did not include Git metadata. The copy has not been initialized as a Git repository, and no username, repository URL, release URL, or Flatpak namespace has been assumed. Complete the items below after maintainers choose those identities.

## GitHub location

Replace the clearly marked `OWNER/REPOSITORY` placeholders in [`index.html`](index.html) with the final GitHub location. The GitHub Actions test workflow runs on pushes to any branch and on pull requests, so it does not depend on the fork's default branch name. The Windows build workflow remains tag/manual-dispatch driven; review its release tag input when planning the first fork release.

The upstream copy had no `.git` directory, so no branches, remotes, or commit history were available to preserve. To publish as a GitHub fork with upstream ancestry, create/attach the GitHub fork and choose an appropriate history/import process before pushing. This preparation copy does not create or publish a repository.

## Flatpak application identity

The Flatpak package files currently use `io.github.willbearfruits.HexGlitcher`. This remains unchanged because the fork's owner namespace is not known and Flatpak compatibility has not been tested. If the fork will have a separate Flatpak identity, choose its reverse-DNS app ID first, then update these identity-coupled fields together:

- `APP` in `packaging/flatpak/build.sh` and `app-id` in the `.yml` manifest.
- The `.desktop` and `.metainfo.xml` filenames, plus their installation paths in the manifest.
- The AppStream `<id>` and `<launchable>` desktop ID.
- The desktop entry `Icon` value and the installed icon path.
- Any output bundle name or run command that should distinguish the fork.

Keep the AppStream developer name and developer ID for **willbearfruits** as original-author attribution. Keep the upstream project link as an explicitly labeled credit, or add a new fork homepage/issue tracker once its URL exists; do not direct fork bug reports to the upstream tracker. The current display name and description identify this as HexGlitcher Evolution, while the application ID stays provisional.

Do not advertise a Flatpak build as verified until the manifest has been built and installed in a suitable Flatpak environment. Its current build commands, permissions, runtime, and dependencies have not been tested as part of this preparation.

## Python distribution metadata

`pyproject.toml` keeps the upstream author attribution, `GPL-3.0-or-later`, the existing `hexglitcher` distribution name, import path, and version. Choosing a GitHub namespace alone does not require changing this metadata. The current package metadata version is `3.0.0`, while `src/hexglitcher/__init__.py` reports `3.0.0a0`; reconcile that pre-existing mismatch before making a release. If publishing a Python package to an index, separately check whether the distribution name is available and decide on versioning; do not rename the Python import package as part of that decision.
