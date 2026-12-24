// The newest version is the highest by number: v1.10, listed first, not v1.9.
docs: {
	"cli":  {repo: "open-platform-model/cli"}
	"core": {repo: "open-platform-model/core"}
}
// The edge build (task build:edge, CI's sources-main), written by
// site/scripts/edge-config.sh in place of bundles.cue's versions: every
// docs project at its edge bundle, the cli as the anchor.
versions: "v1.10": {
	anchor: {project: "cli", tag: "edge"}
	tags: {"core": "edge"}
}
