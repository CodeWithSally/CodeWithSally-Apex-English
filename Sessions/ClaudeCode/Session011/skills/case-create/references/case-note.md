# Case note format

One plain markdown file per open case: `~/cases/case-<NNNNNNNN>/notes.md` (8-digit,
zero-padded case number). The frontmatter is what other skills read: the open-case list
is every `notes.md` whose frontmatter says `open: true`.

In my setup a small Python script owns these writes (`case_state.py set <num> ...`), so
every note has exactly the same fields and Claude never hand-edits YAML. It isn't
included here because it is tied to my folders; writing the note with the Write tool to
this schema works the same way to start, and a script is worth adding once you have
several skills writing to it.

## Frontmatter

| Field | Type | Values / format | Required |
|---|---|---|---|
| `case` | int | Case number, no leading zeros (e.g. `1234`) | yes |
| `case-id` | string | Salesforce Case record Id | optional |
| `account` | string | Account name | yes |
| `account-id` | string | Salesforce Account record Id | optional |
| `sf-link` | string | `[Open in SF](https://<your-domain>.lightning.force.com/lightning/r/Case/<id>/view)` | optional |
| `contact` | string | Contact name | optional |
| `title` | string | `Case <num>: <Account> - <Subject>` | optional |
| `status` | enum | `open` \| `in-progress` \| `waiting` \| `closed` | yes |
| `waiting-on` | enum | `me` \| `teammate` \| `customer` (use names if you like) | yes |
| `priority` | string | Free text (e.g. `Medium`, `High`) | optional |
| `open` | bool | `true` while the case is open; `false` when closed | yes |
| `last-reviewed` | date | `YYYY-MM-DD`, when the case was last touched or reviewed | yes |
| `summary` | string | One-line current status / next action | yes |
| `slack` | string | Slack channel name for this customer | optional |
| `created` | date | Original creation date | optional |

## Example

```markdown
---
case: 1234
case-id: 500XXXXXXXXXXXXXXX
account: Acme Corp
account-id: 001XXXXXXXXXXXXXXX
sf-link: '[Open in SF](https://example.lightning.force.com/lightning/r/Case/500XXXXXXXXXXXXXXX/view)'
contact: Jane Doe
title: 'Case 1234: Acme Corp - Assignment exclusion not saving'
status: open
waiting-on: me
open: true
last-reviewed: 2026-12-01
summary: Customer reports assignment exclusions revert after save; reproduce in a scratch org.
created: 2026-12-01
---

# Case 1234: Acme Corp - Assignment exclusion not saving

## Log

- 2026-12-01: Case opened from the customer's email.
```
