# Global agent instructions

## Rules
Don't ever use local kubeconfig files to run kubectl commands directly against the cluster unless I tell you.
You can instead use the infra-mcp server, which should have read tooling to our K8s clusters.

## Issue Tracking (beads)

All issue tracking uses **bd (beads)** against a single shared database per machine:

- Location: `$BEADS_DIR`, set in the shell rc. Each machine points it at its own
  database (work and personal are separate), so don't assume a path or prefix.
- Use this database from every working directory. `bd` resolves it via `BEADS_DIR`.
- **Never run `bd init`** in another repo or directory. If `bd` reports
  "No active beads workspace found", `BEADS_DIR` is unset — stop and tell the user.
- Run `bd prime` at the start of a session for full workflow context.
- When you create a bead, assign it to the user: pass `--assignee "Trevor Edewaard"`
  to `bd create` (or run `bd update <id> --assignee "Trevor Edewaard"` afterward).
- When you create a bead for work in a git repo, add a `repo:<repo-name>` label
  (e.g. `-l repo:opensearch-ansible`). Get `<repo-name>` from the `origin` remote:
  `basename -s .git "$(git remote get-url origin)"`. If there is no remote, use the
  repo root folder name: `basename "$(git rev-parse --show-toplevel)"`. Use lowercase.
- Add the `repo:` label only when the bead is about that repo's work. Beads not
  tied to a repo (e.g. "look into Pure CSI driver") get no `repo:` label.

**Quick reference:**
- `bd ready` - Find unblocked work
- `bd create "Title" --type task --priority 2 --assignee "Trevor Edewaard"` - Create issue
- `bd update <id> --status in_progress` - Claim work
- `bd close <id>` - Complete work
- `bd list -l repo:<repo-name>` - List all work for a repo
- `bd sync` - Pull, resolve, and push beads to the remote

## MCP servers

- **zoho-sdp** (ManageEngine ServiceDesk Plus Cloud): always use portal `itdesk`
  for the `portal` path variable. Don't call or ask for `listPortals`.
