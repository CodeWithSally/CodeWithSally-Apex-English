I couldn't check your org, so I can't yet tell you which objects and fields already exist. This project has no metadata in it (no `force-app/` folder, just the template), and I can't run commands or query the org from here. Below is what I'd look for and what I'd create, marked as exists, check, or new. I'll swap the placeholder names for your real API names once I can see your org's data model.

**1. Delivery order** (check: standard `Order`, or a custom `Delivery__c` / `Order__c`)
Fields I need, reusing any that already exist:
- Promised delivery time, e.g. `Promised_Delivery_Time__c` (DateTime)
- Actual drop-off time, e.g. `Delivered_At__c` (DateTime). This change sets off the automation.
- Lookup to the restaurant, e.g. `Restaurant__c`, or `AccountId` if restaurants are Accounts
- Lookup to the customer: `AccountId`, `Contact__c`, or similar
- Order total, e.g. `TotalAmount` (standard on `Order`) or `Total__c`
- New: `Minutes_Late__c` (Number formula: drop-off time minus promised time)

**2. Restaurant** (check: `Account` with a Restaurant record type, or a custom `Restaurant__c`)
- Nothing new on the object itself, just a related list on its record page.

**3. Refund** (check, in this order: a custom `Refund__c`; the standard `Refund` object if you use Salesforce Payments or Order Management; `Case` with `Type = 'Refund'`)
I'd reuse whichever one your refund team already works in. If none exists, I'd create `Refund__c` with:
- `Order__c`: lookup to the delivery order, required
- `Restaurant__c`: a direct lookup to the restaurant, so the record page can show a related list
- `Amount__c` (Currency)
- `Reason__c` (Picklist), adding a `Late_Delivery` value
- `Status__c` (Picklist)
- A uniqueness rule (one late-delivery refund per order), so an order that's edited twice doesn't get refunded twice

**4. Configuration** (new, unless a settings custom metadata type already exists)
- `Delivery_Refund_Setting__mdt` with `Late_Threshold_Minutes__c` (set to 20) and `Refund_Percent__c`. That way the 20 minutes isn't hard-coded.

**5. Automation** (check for an existing trigger or trigger handler on the order object first)
- One after-update rule: when the drop-off time goes from empty to filled and the order is more than 20 minutes late, create the refund. I'd add it to your existing handler or flow rather than adding a second one.

**6. Restaurant record page**
- A Dynamic Related List on the restaurant page, showing Refunds where `Reason__c = Late_Delivery`. You set this up in Lightning App Builder, so the page needs no code.

**Questions only you can answer:**
- How much is the refund: the full order, a percentage, or a flat amount?
- Should refunds be created straight away, or go to someone for approval first?

**To fill in the real names**, either:
- run `sf project retrieve start -m CustomObject ApexTrigger Flow` so the metadata lands in `force-app/`, or
- paste me the output of `sf sobject list --sobject custom` plus `sf sobject describe -s <OrderObject>`.
