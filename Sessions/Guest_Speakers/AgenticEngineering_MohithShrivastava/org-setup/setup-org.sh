#!/bin/bash
# Recreate the Pronto demo org: the legacy data model, the two existing features,
# and the 8 demo storefronts. Run once, against a Developer Edition or scratch org.
#
# Usage: ./setup-org.sh <org-alias>
set -euo pipefail
ORG="${1:?org alias, for example ProntoApp}"
cd "$(dirname "$0")"

echo "== 1/4 Deploy the Pronto data model (50 objects, ~1,100 fields) and existing features"
sf project deploy start -o "$ORG" -d force-app --wait 30

echo "== 2/4 Give yourself access to the Pronto fields"
if ! out=$(sf org assign permset -o "$ORG" -n Pronto_Ops_Data 2>&1); then
  # Re-running the script is fine; any other failure stops it.
  if printf '%s' "$out" | grep -q "Duplicate PermissionSetAssignment"; then echo "   Already assigned."; else printf '%s\n' "$out" >&2; exit 1; fi
fi

echo "== 3/4 Load the 8 demo storefronts (Mrch_Site__c)"
if [ "$(sf data query -o "$ORG" -q "SELECT COUNT() FROM Mrch_Site__c" --json | python3 -c "import json,sys;print(json.load(sys.stdin)['result']['totalSize'])")" = "0" ]; then
  sf data import tree -o "$ORG" -f data/Mrch_Site__c.json
else
  echo "   Storefronts already loaded, skipping."
fi

echo "== 4/4 Save a baseline so ../scripts/check-org.sh can tell you later if the org is clean"
../scripts/check-org.sh "$ORG" --save

echo "Done. Next: README.md at the top of this folder, section 'Set up the harness'."
