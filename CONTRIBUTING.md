# Contributing

Build with `./scripts/bootstrap.sh --build-only`, then follow the checks in [README](README.md).

Keep changes focused. Describe the user-visible problem, resulting behavior and actual validation. Include real UI captures for visual changes and synthetic inputs for document regressions. Never upload a user's file or document content without their permission.

The editor integration lives in `Editor/`; the native host and file boundary live in `Apple/`. The review panel uses the public v2 controllers; document mutations belong to SuperDoc. Read [the architecture](docs/architecture.md) and [qualification checks](docs/ux-qualification.md).

Contributions to this repository are under AGPL-3.0-only. Dependency terms remain separate. No contribution grants rights to proprietary dependencies beyond their own licenses.
