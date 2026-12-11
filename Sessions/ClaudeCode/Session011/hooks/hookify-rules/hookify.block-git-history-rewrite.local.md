---
name: block-git-history-rewrite
enabled: true
event: bash
pattern: \bgit\s+(?:(?:-C|-c)\s+\S+\s+|--(?:git-dir|work-tree)=\S+\s+)*(push\b[^;&|]*(\s(-f|--force|--force-with-lease|--force-if-includes|--delete|-d|--mirror|--prune)\b|\s-[a-zA-Z]*f[a-zA-Z]*\b|\s\+\S|\s:\S)|rebase\b|commit\b[^;&|]*--amend\b|reset\s+(--soft|--hard|--mixed|--keep|--merge|HEAD[~^@]|[0-9a-f]{7,40}\b|origin/)|filter-branch\b|filter-repo\b|replace\b|update-ref\b|reflog\s+(expire|delete)\b|gc\b[^;&|]*--prune|pull\b[^;&|]*(--rebase\b|\s-r\b)|tag\s+[^;&|]*(-d|--delete|-f|--force)\b)
action: block
---

**Git history rewrite blocked.**

Pushes, pulls, fetches and other remote reads are allowed, in any repo. Commands that rewrite
or delete history are not, local or remote. Ask me to run it myself.

**Blocked:** force pushes (`-f`, `--force`, `--force-with-lease`, `+refspec`), remote branch
or tag deletes (`--delete`, `-d`, `:branch`), `push --mirror` and `--prune`, `rebase`,
`pull --rebase`, `commit --amend`, `reset` to a commit (`--soft`, `--hard`, `--mixed`,
`HEAD~`, a sha, `origin/...`), `filter-branch`, `filter-repo`, `replace`, `update-ref`,
`reflog expire|delete`, `gc --prune`, `tag -d|-f`.

**Allowed:** `push`, `push -u`, `pull` (merge or `--ff-only`), `fetch`, `remote -v`, `clone`,
`ls-remote`, `commit`, plain `reset` / `reset HEAD <file>` (unstaging).

Replaced `block-git-remote` on 2026-11-16 at my request. `block-git-destructive` still
covers discarding work (`checkout .`, `clean -f`, `branch -D`, `stash drop`).
