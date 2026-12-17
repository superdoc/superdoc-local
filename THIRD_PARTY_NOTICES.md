# Licensing and dependencies

SuperDoc Local's application source is copyright Harbour Enterprises, Inc. and licensed under **GNU Affero General Public License version 3 only**, SPDX `AGPL-3.0-only`. See [LICENSE](LICENSE).

This does not relicense dependencies. The lockfile records the resolved dependency graph. Keep applicable package notices when distributing builds.

| Component | Pinned version | License / source |
| --- | --- | --- |
| SuperDoc editor | Pinned in package-lock.json | AGPLv3 or separate commercial terms. [Licensing](https://docs.superdoc.dev/resources/license/) |
| DOCX Engine | Resolved by package-lock.json | Proprietary, separately licensed. [Canonical Engine terms](https://docs.superdoc.dev/resources/docx-engine-license/) |
| fflate | 0.8.2 | MIT, notice included in installed package |
| TanStack Virtual Core | 3.22.1 | MIT, notice included in installed package and compiled app |
| esbuild (build tool) | 0.27.7 | MIT, notice included in installed package |
| Sparkle | 2.11.0 | [Sparkle license and third-party notices](https://github.com/sparkle-project/Sparkle/blob/2.11.0/LICENSE) |

The source checkout omits compiled editor/engine bundles, downloaded frameworks, build artifacts and credentials. Bootstrap downloads dependencies from their official distribution sources. Authorized use of the DOCX Engine as a SuperDoc dependency remains subject to its own terms. Publishing this application under AGPLv3 does not make that Engine open source or grant additional redistribution rights.

Review the applicable component terms before distributing a compiled application. This source preview includes no downloadable notarized binary.
