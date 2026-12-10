# Harness log

Every time the agent gets something wrong, we change the harness so it can't
happen the same way again. One row per change. Newest at the bottom.

Rungs, weakest to strongest: instruction → skill → clean example → test →
Code Analyzer rule → hook/gate.

| # | Stage | What the agent got wrong | What we added | Rung |
|---|---|---|---|---|
| 1 | Ground | With no org context it invented `Refund__c`, `Delivery__c`, `Minutes_Late__c`. The org already has `Refnd_Req__c`, `Drop_Evt__c`, and `Drop_Evt__c.Late_Min__c`. | `.mcp.json` (Metadata Grounding MCP), plugins in `.claude/settings.json`, "Ground before you build" in `AGENTS.md` | Tool + instruction |
