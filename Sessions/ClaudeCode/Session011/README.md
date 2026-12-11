# Session 011 — Claude Code Setup Revisited: Skills, Hooks & MCP

**Series:** Claude with Sally (Code With Sally)
**Recording:** [Claude Code Setup Revisited for Salesforce Devs: Skills, Hooks & MCP | Mastering Claude | Part 11](https://www.youtube.com/watch?v=-tH7MQ2etGU)
**Topic:** Ten sessions in, a lot of what I called "best practice" has moved. Between Part 1 (March 31) and Part 11 (December 8) Claude Code shipped auto mode by default, a 1M-token Opus 5.5 as the default model, background subagents, 30-day loops and a rename of routines. This session goes back through what I said in Parts 1–10, marks each claim as still true, changed or wrong, and shows the setup I actually run today: the skill I use every day, the hooks that enforce my rules, and how I share skills with a team.

---

## What's in This Folder

| Folder | What it is | Mentioned at |
|---|---|---|
| [`session-11-slides.html`](session-11-slides.html) | The deck. Open it in a browser; arrow keys move between slides. | — |
| [`.claude/skills/session-wrapup/`](.claude/skills/session-wrapup/) | **Start here.** A portable version of my most-used skill. It writes to a `notes/` folder in your project and needs no scripts. | 23m |
| [`session-wrapup-full/`](session-wrapup-full/) | The version I actually run, with its scripts, cleaned of my own paths. Writes to an `agent-hub` folder. | 27m, 30m |
| [`hooks/global/`](hooks/global/) | My three global guard hooks (`block-secrets`, `policy-guard`, `sf-org-gate`) and the hook that logs every skill run | 47m |
| [`hooks/hookify-rules/`](hooks/hookify-rules/) | All my hookify rules, and how I make hookify run them in every project | 51m |
| [`hooks/project-dev/`](hooks/project-dev/) | The two hooks in my Salesforce dev repo: Prettier/ESLint after each edit, Code Analyzer before Claude says it's done | 53m |
| [`skills/`](skills/) | Everyday and case-workflow skills from my top-ten list, cleaned of private details | 33m, 40m |
| [`prompts/guardrail-audit.md`](prompts/guardrail-audit.md) | The full audit prompt (the slide showed a summary) | 57m |
| [`business-days/`](business-days/) | The SFDX project for the "try the four-agent loop" slide: an Apex `BusinessDays` class and its tests | 63m |

> Every script here is a copy of something I run, cleaned of my own paths, names and orgs. Read it before you install it, and change the paths to fit your machine.

---

## 1. Context and Models (Parts 1–2)

**Then:** "The absolute most important skill is how you manage your context window." Sonnet was my daily driver; Opus was for planning.

**Now:** I barely think about context.
- Opus 5.5 holds **1M tokens**, and I do one task per session. 77% of my 239 sessions in the last 30 days peaked under 200k.
- Around **400–500k** I run `/session-wrapup` and `/clear`. Quality tends to drop past that point, even with a 1M window.
- **Auto-compact is off.** I don't compact by hand either; the wrap-up notes replace it. If you do compact, tell it what to keep: `/compact keep the decisions, drop the PDF transcription`.
- My status line is down to one row: account, model, effort, plan limits used, tokens in context, cache expiry.
- **Model:** Opus 5.5 at **high** effort for nearly everything (it's cheaper than earlier Opus models). Fable 5.2 for the hardest problems. Sonnet 5.5 for scheduled, low-thinking jobs like pulling case updates.

**When context still matters (17m):** if you're on a smaller plan or near your weekly limit, unused skills, MCP servers and plugins add tokens to every session. Trim what you don't use.

## 2. Permission Modes (mentioned in Parts 8–9, never taught)

I work in **auto mode** for everything: dev work, cases and running the business. Shift+Tab cycles modes in the terminal; VS Code and the desktop app have a mode picker.

- **How it works:** a second model (a classifier) reviews each risky action before it runs. Safe actions like edits in the current project, installs in the repo and reads from sites you approved go through. Risky ones like merging a PR, stopping processes the session didn't start, or production changes get blocked.
- **See what it's using:** `claude auto-mode config` prints the rules in effect.
- **Teach it:** `/auto-mode-setup` reads your CLAUDE.md, README, git remotes, allow rules and recent sessions, and drafts a config for you to accept or discard. Docs: [auto mode config](https://code.claude.com/docs/en/auto-mode-config).
- **My rules:** 68 allow, 3 ask, 0 deny. The three asks are `git push`, `gh issue create` and writes to our production Salesforce org. My hard stops depend on details (which org, which channel), so they're **hooks**, not deny rules. See section 6.

## 3. Skills (Parts 3, 5)

**Then:** Superpowers' brainstorming skill and `grill-me` were "the most useful skills I've ever created."

**Now:** a hook logs every skill run. From August 31 to December 7: 604 runs of 56 skills. `grill-me` ran **4 times**. `session-wrapup` ran **149**.

| Skill | Runs | What it does |
|---|---|---|
| session-wrapup | 149 | Ends a session: records what was done, decided and left open, commits this session's files, saves a summary |
| email loop | 43 | Sorts my inbox. Now a cloud scheduled task, not a local skill |
| ops-check | 40 | Daily, weekly and monthly business checks. Mostly moved to the cloud |
| transcription | 38 | Sends audio to a local Whisper server |
| herdr-dispatch | 29 | Hands a side task to a fresh Claude in a new Herdr tab |
| case-review-tabs | 25 | One tab and one Claude per open case |
| case-create | 18 | Creates a case record and its case note |

The lesson: **the skills that earn their place are everyday chores.** The clever ones built for a demo mostly don't. I don't write skills by hand either: "you've watched me do this five times, make it a skill called X."

### session-wrapup (23m)

The one skill I'd tell everyone to set up. At the end of any session that matters:

1. **Review:** what was done, decided and still open. The file list comes from this chat's own edits, not `git status`, because other sessions may be working in the same repo.
2. **Record:** lasting decisions become one file each, with the reason.
3. **Fix:** if I corrected Claude, it proposes a hook or a check so it can't happen again. Each fix records the model it was for, so I can drop it when a newer model doesn't need it.
4. **Commit:** only this session's files. Other changes are reported and left alone.
5. **Save:** a dated summary, plus what the session would have cost at API prices.

Then `/clear`, and in the fresh session: "where did we leave off?" Nothing lives only in my head.

The real one calls scripts instead of letting Claude write the files freehand, so every decision and summary has the same frontmatter and is easy to search later. **Two versions here:**
- [`.claude/skills/session-wrapup/`](.claude/skills/session-wrapup/): portable, no scripts, writes to `notes/` in your project.
- [`session-wrapup-full/`](session-wrapup-full/): the version I run, with the scripts.

### agent-hub (30m)

Just a folder of Markdown and JSON in git: `sessions/`, `decisions/`, `tasks/`, `costs/` and `harness/` (the fixes made after mistakes). The next session reads it back. The harness log is what I hand a new model when I audit my setup (section 6).

### Salesforce skills (38m)

My Salesforce dev repo has Salesforce's skills committed to it. Case folders don't get them by default. When a case means building something in Salesforce, my case setup asks which ones the work needs (flows, objects, metadata) and adds them to that case's folder. The bundles it picks from are listed in [`skills/case-create/references/skill-bundles.md`](skills/case-create/references/skill-bundles.md).

## 4. Plugins (Part 8)

A plugin is a folder of skills (plus MCP servers and agents) with a `plugin.json`. A `marketplace.json` in a GitHub repo is how it travels; teammates install it once and get updates as you push. Docs: [plugins](https://code.claude.com/docs/en/plugins).

Ours is one private repo with 11 skills for running our business org: license checks, revenue-share reconciliation, the recurring ops checks. It's synced to our claude.ai organization, so the same skills run in Claude Code, our cloud scheduled tasks and Claude in Slack.

## 5. Subagents (Parts 5–6)

Day to day, I still work in one thread I can watch. Claude uses subagents when it wants to; I rarely ask.

The exception is our **security test scenarios**: seven scenarios, seven subagents. Each one creates a scratch org, installs the package, sets up roles, users and sharing, seeds data, clicks through the app in a browser, and returns a short pass or fail with the reason.

## 6. Testing and Guardrails (Parts 4, 8)

**If a rule matters, enforce it.** A line in CLAUDE.md is a suggestion. A hook runs every time.

Before my permission rules see a command, three global hooks check it ([`hooks/global/`](hooks/global/)):

| Hook | Runs on | What it does |
|---|---|---|
| `block-secrets.py` | Every action | Keeps `.env` files, keys and passwords out of Claude's context |
| `policy-guard.py` | Commands and connector calls | Runs my hookify rules in every session, not just one project |
| `sf-org-gate.py` | Commands | Salesforce changes run freely on scratch orgs; anywhere else, it asks me first |

A hook is a short script: Claude's next action goes in as JSON, and allow, ask or deny comes out, with a reason Claude can read.

**Hookify** ([plugin](https://github.com/anthropics/claude-plugins-public/tree/main/plugins/hookify)) lets you write rules in plain English: "block any email send." On its own it only reads rules from the folder the session started in. `policy-guard.py` points hookify's engine at `~/.claude/policy`, so my rules follow me into every project. Details and every rule: [`hooks/hookify-rules/`](hooks/hookify-rules/).

**Dev hooks** ([`hooks/project-dev/`](hooks/project-dev/)) live in my Salesforce repo:
- **After every edit:** Prettier, and ESLint on JavaScript. Silent when it passes; a failure goes back to Claude to fix.
- **Before Claude hands control back:** Salesforce Code Analyzer. If the turn introduced a new security finding or one of severity 1–2, Claude fixes it before it can say it's done.

### Audit your setup (54m)

Do this about once a month, and whenever a new model ships:
1. `/doctor`: unused skills, MCP servers and plugins, CLAUDE.md size, slow hooks.
2. `/doctor prompt-audit`: CLAUDE.md and skill instructions that work against the current model (for example "never do X" where "do Y" works better).
3. The full prompt in [`prompts/guardrail-audit.md`](prompts/guardrail-audit.md): maps your setup, reads two weeks of transcripts for repeat mistakes, and sorts every rule into enforce, keep, load on demand or delete. My November 29 run found four holes.

## 7. Agents That Run Without Me (Parts 9–10)

Pick by two questions: **where does it run** (my machine or the cloud) and **what wakes it up** (a clock or an event)? `/loop` intervals still start at one minute, but recurring tasks now last up to **30 days**, and routines are now called **cloud scheduled tasks**.

A third place to run agents: **a machine at home that never sleeps.**
- **[Tailscale](https://tailscale.com/kb/1017/install)** puts your devices on one private network (WireGuard underneath), with no VPN setup or open ports. The free tier covers most developers.
- **[Herdr](https://herdr.dev)** keeps agent sessions alive in workspaces and tabs. Close the laptop; reconnect from anywhere. Claude can drive it: open tabs, start agents, send prompts, read results. Free and open source, with terminal and desktop versions.

### Try the four-agent loop (63m)

One Herdr workspace with four tabs: an orchestrator Claude, a builder Claude, and two reviewers from other model families (Antigravity and Codex). One prompt to tab 1:

> You run this Herdr workspace. Project: business-days. Org: cws.
> Feature: a standalone Apex class, `BusinessDays`, with `addBusinessDays(Date start, Integer days, Set<Date> holidays)` and `businessDaysBetween(Date a, Date b, Set<Date> holidays)`. Saturday and Sunday are off, plus any date in holidays.
> 1. Have dev write the class and its tests. Don't deploy yet.
> 2. Send the code to the two reviewers separately, read-only. Ask for edge cases, other users' locales, input checks, and whether the tests prove it.
> 3. Pass both reviews to dev word for word. Repeat until neither has a blocking finding, three rounds at most.
> 4. Then have dev deploy only these classes and run the tests.
> 5. Report back.

Dates make a good test because they're easy to get subtly wrong: `toStartOfWeek()` follows the user's locale, start dates can fall on a weekend, holidays can land on a Saturday. The result is in [`business-days/`](business-days/).

**When I use Codex or Antigravity (69m):** mostly as an independent reviewer of Claude's code, because a different model has different blind spots. I also try to spend a week on another tool every so often, to know what I'm missing.

## 8. CLI and MCP (Parts 1, 3, 4, 8)

**Then:** "The CLI won't charge you a token. With MCP there's a token burden."

**Now:** I'm on team MCP for business systems: Salesforce records, Microsoft 365, Slack, Zoom, Buffer, Stripe, QuickBooks. A connector set up once in claude.ai works in Claude Code, in cloud tasks and on the web, and you control which tools are allowed, asked or denied. I still use the CLI for code work: `git`, `sf`, `gh`.

**On MCP security (84m):** ask what you'd ask about any tool. Who publishes it, who runs it, what does it expose? Salesforce's MCP servers run as the signed-in user, and you can build custom ones that expose only the tools you choose.

## 9. Personal and Team Accounts (77m)

You don't have to put all your work in one subscription. I run a Team account for Resource Hero and a personal one for everything else. A small shell function picks the account by the folder I start Claude in:

```bash
claude() {
  case "$(pwd -P)/" in
    ~/work/*) CLAUDE_CONFIG_DIR=~/.claude-team command claude "$@" ;;
    *)        command claude "$@" ;;  # ~/.claude, the default
  esac
}
```

`~/.claude-team` holds only the Team login; settings, skills, hooks and CLAUDE.md are links back to `~/.claude`. Each account has its own claude.ai connectors.

---

## Five Lessons From Ten Sessions

1. **If a rule matters, enforce it.** A hook runs every time; a CLAUDE.md line is a suggestion.
2. **Measure, don't remember.** The skill I called most useful ran 4 times.
3. **One task per session, then write it down.** With notes on disk, starting fresh costs nothing.
4. **Pick the tool for the job.** Why run a loop on a laptop that sleeps when it can run in the cloud?
5. **Re-check what you know.** A release can undo a best practice. Audit your setup every so often.

## Ideas for Future Sessions

From the chat and the end of the call: Herdr and the four-agent loop live, Tailscale and a home server, building and sharing a team plugin, how I measure skill use, Gitea at home, and how Salesforce skills get pulled into a project.
