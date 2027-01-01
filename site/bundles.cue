// The Catalogs tab's docs bundles and their trust policy (docs-kit contract
// C7, schema/pull.cue; the policy is C9). task bundles:pull resolves every
// minor tag at or above `from`, and edge, in `registry`, and accepts a bundle
// only when its Sigstore certificate was issued by `signer.issuer` to
// docs-kit's `signer.workflow` at a ref matching a `signer.refs` glob (a
// docs-kit release tag), for the tab's `repo` at refs/heads/main. It unpacks
// them into site/.bundles/ with lock.json. The policy is written out here
// although it equals the schema's defaults, so a change to it is a reviewed
// change to this file. The tab starts at the first opm release after the
// catalog adopted docs-kit (no backfill; docs-kit DESIGN decision 8,
// 2026-10-03). run-in-image.sh reads the tab names from their quoted keys
// ("catalog-opm": {...}); keep every tab key quoted.
//
// docs (docs-kit C16) names the projects that may be placed in a site
// version's /docs/, each with the only repository allowed to sign it, and
// versions is the list of site versions: each version's pages are the docs
// bundles of the projects it names (the lock's "docs" entries), and nothing
// else is read from any repository. site/versions.conf gives each version
// only its label, weight and default, and must name the same versions.
// run-in-image.sh reads these keys the same way: keep every docs key and
// every site-version key quoted.
registry: "ghcr.io/open-platform-model/docs"
signer: {
	issuer:   "https://token.actions.githubusercontent.com"
	workflow: "https://github.com/open-platform-model/docs-kit/.github/workflows/publish.yml"
	refs: ["refs/tags/v[0-9]*"]
}
tabs: {
	"catalog-opm": {repo: "open-platform-model/catalog_opm", root: "/catalogs/opm/", from: "4.5"}
}
// The Enhancements section (docs-kit C21): the enhancements repository's
// section bundle, pulled at its edge tag only, unpacked to
// site/.bundles/enhancements/edge/ and built at /enhancements/, outside every
// site version.
sections: {
	"enhancements": {repo: "open-platform-model/enhancements", root: "/enhancements/"}
}
docs: {
	"cli":            {repo: "open-platform-model/cli"}
	"core":           {repo: "open-platform-model/core"}
	"library":        {repo: "open-platform-model/library"}
	"opm-controller": {repo: "open-platform-model/opm-controller"}
	"opm":            {repo: "open-platform-model/opm"}
	// catalog_opm's docs/site, a second project beside its Catalogs tab
	// (docs-kit C1 naming rule, C15), published from the same opm-v* tags.
	"catalog-opm-docs": {repo: "open-platform-model/catalog_opm"}
}
// Each version follows one cli line through its docs bundle: the anchor is the
// newest cli release in that minor, and library, core and opm-controller are
// exactly what that release pins (docs-kit C16, DESIGN decisions 9 and 10).
// opm, which the cli does not pin, has a line of its own (docs-kit DESIGN
// decision 21): its 1.0 pages start with catalog 4, as the cli did before 1.6,
// its 1.1 pages with catalog 5, and its 1.2 and 1.3 pages describe what opm 1.7
// and 1.8 added. Nothing requires its minor to equal the site version's, and
// opm-docs resolves the tag as written. catalog_opm's docs follow one major of
// the catalog: its newest opm-v5.* release from v1.5 on, its newest opm-v4.*
// release in the versions before. The first version here is the newest only by
// its number: versions.conf picks the default and the order.
versions: "v1.8": {
	anchor: {project: "cli", tag: "1.8"}
	pinned: ["library", "core", "opm-controller"]
	tags: {"opm": "1.3", "catalog-opm-docs": "5"}
}
versions: "v1.7": {
	anchor: {project: "cli", tag: "1.7"}
	pinned: ["library", "core", "opm-controller"]
	tags: {"opm": "1.2", "catalog-opm-docs": "5"}
}
versions: "v1.6": {
	anchor: {project: "cli", tag: "1.6"}
	pinned: ["library", "core", "opm-controller"]
	tags: {"opm": "1.1", "catalog-opm-docs": "5"}
}
versions: "v1.5": {
	anchor: {project: "cli", tag: "1.5"}
	pinned: ["library", "core", "opm-controller"]
	tags: {"opm": "1.0", "catalog-opm-docs": "5"}
}
versions: "v1.4": {
	anchor: {project: "cli", tag: "1.4"}
	pinned: ["library", "core", "opm-controller"]
	tags: {"opm": "1.0", "catalog-opm-docs": "4"}
}
versions: "v1.3": {
	anchor: {project: "cli", tag: "1.3"}
	pinned: ["library", "core", "opm-controller"]
	tags: {"opm": "1.0", "catalog-opm-docs": "4"}
}
versions: "v1.2": {
	anchor: {project: "cli", tag: "1.2"}
	pinned: ["library", "core", "opm-controller"]
	tags: {"opm": "1.0", "catalog-opm-docs": "4"}
}
versions: "v1.1": {
	anchor: {project: "cli", tag: "1.1"}
	pinned: ["library", "core", "opm-controller"]
	tags: {"opm": "1.0", "catalog-opm-docs": "4"}
}
versions: "v1.0": {
	anchor: {project: "cli", tag: "1.0"}
	pinned: ["library", "core", "opm-controller"]
	tags: {"opm": "1.0", "catalog-opm-docs": "4"}
}
