#!/bin/bash
# Compare the org's demo-related metadata and record counts with the snapshot taken before the run.
# Usage: check-org.sh <org-alias> [--save]   (--save writes a new baseline instead of comparing)
set -uo pipefail
ORG="${1:?org alias}"
HERE="$(cd "$(dirname "$0")" && pwd)"
BASE="$HERE/backup/before/snapshot.txt"
[ -f "$BASE" ] || [ "${2:-}" = "--save" ] || { echo "No baseline yet. Take one before the demo: $0 $ORG --save" >&2; exit 1; }
NOW="$(mktemp)"
q() { sf data query -o "$ORG" ${2:-} -q "$1" --json 2>/dev/null | python3 -c "import json,sys;d=json.load(sys.stdin);r=d.get('result',{}).get('records',[]);print(sorted(str(next(v for k,v in x.items() if k!='attributes')) for x in r))"; }
cnt() { sf data query -o "$ORG" -q "SELECT COUNT() FROM $1" --json 2>/dev/null | python3 -c "import json,sys;print(json.load(sys.stdin)['result']['totalSize'])"; }
did() { sf data query -o "$ORG" -q "SELECT DurableId FROM EntityDefinition WHERE QualifiedApiName='$1'" --json 2>/dev/null | python3 -c "import json,sys;print(json.load(sys.stdin)['result']['records'][0]['DurableId'])"; }
{
  echo "apex_classes: $(q "SELECT Name FROM ApexClass WHERE NamespacePrefix = null")"
  echo "apex_triggers: $(q "SELECT Name FROM ApexTrigger WHERE NamespacePrefix = null")"
  echo "custom_objects: $(q "SELECT DeveloperName FROM CustomObject WHERE NamespacePrefix = null" -t)"
  echo "flexipages: $(q "SELECT DeveloperName FROM FlexiPage WHERE NamespacePrefix = null" -t)"
  echo "permission_sets: $(q "SELECT Name FROM PermissionSet WHERE IsOwnedByProfile = false AND NamespacePrefix = null")"
  echo "lwc: $(q "SELECT DeveloperName FROM LightningComponentBundle WHERE NamespacePrefix = null" -t)"
  for o in Drop_Evt__c Refnd_Req__c; do echo "fields_$o: $(q "SELECT DeveloperName FROM CustomField WHERE TableEnumOrId = '$(did $o)'" -t)"; done
  for o in Drop_Evt__c Refnd_Req__c Mrch_Site__c; do echo "records_$o: $(cnt $o)"; done
} > "$NOW"
if [ "${2:-}" = "--save" ]; then mkdir -p "$(dirname "$BASE")"; cp "$NOW" "$BASE"; echo "Saved baseline to $BASE"; exit 0; fi
python3 - "$BASE" "$NOW" <<'PY'
import ast, sys
def load(f):
    d = {}
    for l in open(f):
        k, v = l.split(": ", 1); v = v.strip()
        # Deleted fields linger as <Name>_del until purged; their names are free, so skip them.
        d[k] = {x for x in ast.literal_eval(v) if not x.endswith("_del")} if v.startswith("[") else v
    return d
b, n = load(sys.argv[1]), load(sys.argv[2])
diffs = []
for k in b:
    if isinstance(b[k], set):
        add, rem = sorted(n.get(k, set()) - b[k]), sorted(b[k] - n.get(k, set()))
        if add: diffs.append(f"  {k}: added {add}")
        if rem: diffs.append(f"  {k}: missing {rem}")
    elif b[k] != n.get(k):
        diffs.append(f"  {k}: was {b[k]}, now {n.get(k)}")
print("Org matches the pre-demo snapshot." if not diffs else "Differences from the pre-demo snapshot:\n" + "\n".join(diffs))
sys.exit(1 if diffs else 0)
PY
