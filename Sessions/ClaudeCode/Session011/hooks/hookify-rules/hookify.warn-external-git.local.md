---
name: warn-external-git
enabled: true
event: bash
conditions:
  - field: command
    operator: regex_match
    pattern: \bgit\s+
  - field: command
    operator: regex_match
    pattern: (-C\s+|--git-dir|--work-tree|cd\s+)
action: warn
---

**Git operation targeting another repository detected.**

You are running a git command that references a directory outside the current project. Git operations in other repos require explicit user approval. Ask before proceeding.
