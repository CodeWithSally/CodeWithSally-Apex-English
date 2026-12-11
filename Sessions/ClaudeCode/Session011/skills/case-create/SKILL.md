---
name: case-create
description: "Create a Salesforce support case and its local case note (~/cases/case-<num>/notes.md) so it shows in the open-case list; every open case needs the note. Use for \"log a case\", \"create a case\", \"file a case\", \"make sure we have a case for\", or when another skill decides a case is needed."
---

# Case Create

Create a new Salesforce case and its case note. The key invariant: any open case that
gets created immediately gets a note with frontmatter, so it shows up in the open-case
list that `/case-review-tabs` and other skills read.

> **Adapt this.** This is my real skill with my org's specifics taken out. Where it says
> "the business org", point it at your own org: a Salesforce MCP server connected to it
> (what I use), or an `sf` CLI alias. The `Type` / `Subtype__c` picklists and the
> rich-text `Case_Description__c` field are from my org; swap in your own fields.

## Usage

```
/case-create <account-name> [subject] [status] [contact] [notes]
```

Or invoked naturally: "log a case for Acme Corp about assignment exclusion"

## Paths

```bash
CASES_DIR="$HOME/cases"           # one folder per case: case-<8-digit number>/notes.md
```

## Workflow

### Step 1: Check for existing open case

Check live in the business org, not a local cache. Cases can be created by other
automation (an inbox-triage routine, a web form) that a cache won't see until its next
sync, so a cache check can miss the very duplicate you're guarding against:

```soql
SELECT CaseNumber, Subject, Status, CreatedDate
FROM Case
WHERE Account.Name LIKE '%<account_name>%' AND IsClosed = false
ORDER BY CreatedDate DESC
LIMIT 5
```

If open cases exist on the same account, surface them briefly. Only ask for
confirmation if there's an obvious overlap in topic — if the new case is clearly a
different issue, proceed.

### Step 2: Resolve account and contact

Same org, live:

```soql
SELECT Id, Name FROM Account WHERE Name LIKE '%<account_name>%' LIMIT 5
```

If a contact was specified or can be inferred from context (e.g., email recipient),
look them up:

```soql
SELECT Id, Name, Email FROM Contact WHERE AccountId = '<account_id>' LIMIT 10
```

If the requester isn't a Contact yet, create one on the account (`AccountId`,
`FirstName`, `LastName`, `Email`, `Title`/`MobilePhone` from the signature) and say so
in the confirmation.

**Org routing:** every read and write in this skill targets the business org (the
production org where support cases live). Scratch orgs are for case test environments
only; never point this skill at one.

### Step 3: Draft the case description

Every new case needs a description. This captures *why this case exists* — what the
customer reported, what triggered the case, the originating context. Without it, the
case is a subject line with no body and is useless to anyone opening it later
(including future-you).

**What goes in the description:**
- The originating context: email body, what was discussed on a call, what the user described in conversation
- The reported issue / question, in the customer's own framing where possible
- Any concrete details (record names, scenarios, examples) the customer provided

**What does NOT go in the description:**
- Your response or analysis (that goes in a note or Case Comment after the case is created)
- Status updates over time (those go in follow-up notes)
- Internal next actions (those go in the case note)

If the field is rich text, format as HTML: `<p>`, `<ul><li>`, `<b>` for structure, and
`&mdash;` for em dashes to avoid escaping issues.

If the trigger was an email, paraphrase or quote the customer's message. If it was a
conversation, write a tight summary of what they reported.

### Step 4: Classify the case (Type / Subtype)

Every case must be classified. Leaving it blank makes the case invisible to the by-type
reports. Pick the pair that matches why the case exists.

My org's pairings, as an example to replace with yours:

| Case is about… | `Type` | `Subtype__c` |
|---|---|---|
| New customer onboarding / go-live / initial license provisioning | `Subscription` | `Customer Onboarding` |
| Adding or removing seats for an existing customer | `Subscription` | `Add/Remove Licenses` |
| Invoicing / billing / payment | `Subscription` | `Billing` |
| Cancelling a subscription | `Subscription` | `Cancel Subscription` |
| A bug or unexpected behavior | `Support` | `Error/Unexpected Behavior` |
| Config / setup help, how-to | `Support` | `Configuration` |
| Permissions / sharing / visibility | `Support` | `Permissions` |
| Scoping or proposal for services | `Services` | `Scoping/Proposal` |
| Pre-sales fit / new-use-case inquiry | `Demo` | `Opportunity` |

A dependent picklist rejects combinations that aren't valid for the controlling value
(`INVALID_OR_NULL_FOR_RESTRICTED_PICKLIST`). **If no pairing fits, don't default straight
to `Other`.** Check what has actually been used historically:

```soql
SELECT Type, Subtype__c, COUNT(Id) n FROM Case WHERE Type != null GROUP BY Type, Subtype__c ORDER BY COUNT(Id) DESC
```

A dominant real-world combo is a better fit than `Other`. Only fall back to closest
`Type` + `Other` if nothing clearly fits, and flag the choice to the user either way.

### Step 5: Create the case

Create the Case record (MCP create-record tool, or `sf data create record`):

```json
{
  "AccountId": "<id>",
  "ContactId": "<contact_id>",
  "Subject": "<subject>",
  "Status": "<status>",
  "Origin": "<origin>",
  "Type": "<type>",
  "Subtype__c": "<subtype>",
  "Description": "<description>"
}
```

If the permission check denies the write, finish the rest of the prep and hand the
create back to the user; don't route around it.

**Defaults:**
- `Status`: "New" unless the user explicitly says the case is closed. **Do not file a case as `Closed`
  just because the immediate reply was already sent or the asked-for change was already made.**
  Cases track what still has to happen (billing, provisioning, a follow-up), not that an
  email went out. If it genuinely looks complete, create it open and ask — reopening costs
  a round trip, and a wrongly-closed case never surfaces in the open-case list.
- `Origin`: "Email" if triggered from email context, otherwise "Phone" or "Web"
- `Type` / `Subtype__c`: required — set per the Step 4 table
- Omit `ContactId` if no contact identified
- Description: required — never leave blank

### Step 6: Get the case number

`SELECT CaseNumber FROM Case WHERE Id = '<record_id>'`

### Step 7: Create the case note (if not closed)

If status is anything other than "Closed", write `~/cases/case-<CaseNumber>/notes.md`
(8-digit, zero-padded), creating the folder if needed. Frontmatter schema and an example
are in [`references/case-note.md`](references/case-note.md). The folder later also holds
the case's SFDX project and supporting docs, so never delete or recreate it.

**SF Status → frontmatter `status`:** New/Open → `open`, In Progress → `in-progress`,
Waiting on Customer/Pending → `waiting`.

**`waiting-on`** = who holds the next action (`me` for new support cases).

**`summary`** = one-line description of why the case was opened.

### Step 8: Confirm

```
Case <number> created.
- Account: <name>
- Subject: <subject>
- Status: <status>
- Contact: <name> (if set)
- Note + frontmatter created
```

If status is Closed, omit the last line and skip Step 7.

## Follow-up notes and case comments

The description captures the **originating** context only — it answers "why does this
case exist?" Don't append status updates or analysis to it later.

For anything that comes after the case is created (your response, investigation notes,
status updates, meeting summaries), use a separate note record or a **CaseComment** for
lighter touchpoints (a reply was sent, a quick status note).

If the conversation that triggered case creation also includes a response or follow-up
work already done, mention it after creating the case and offer to add it as a note.
Don't silently bundle it into the description.

## Pulling in Salesforce skills for the case

When a case means building something in Salesforce (a flow, objects, Apex, LWC), the
case folder gets a set of Salesforce skills from
[`forcedotcom/sf-skills`](https://github.com/forcedotcom/sf-skills), picked by case type.
In my setup that prompt runs in the companion skill that scaffolds the case's SFDX
project and scratch org (not included here). The bundles I choose from are in
[`references/skill-bundles.md`](references/skill-bundles.md): Claude suggests one from
the case topic, I confirm, and it installs into the case folder's `.claude/skills/`.
Break-fix cases usually get none.

## Edge Cases

- **Subject not specified**: Infer from context (email subject, conversation). If genuinely unclear, ask once.
- **Multiple accounts match**: Use the closest name match or ask to clarify.
- **Case creation fails**: Surface the Salesforce error directly — don't retry silently.
- **A partner refers in a new prospect that isn't in Salesforce yet**: the case may
  initially need to sit on the *referring* account just to get created, but if the real
  subject is a distinct organization, that org usually deserves its own Account. Propose
  the records first (the new Account, a Contact for its stakeholder, and an
  `AccountContactRelation` linking the partner's *existing* Contact to it) and create
  them only after the user confirms. Then re-point the Case's `AccountId`/`ContactId`.
