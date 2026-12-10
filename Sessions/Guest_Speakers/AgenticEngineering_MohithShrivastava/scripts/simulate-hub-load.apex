// Simulates one nightly Hub copy: 200 drop-offs in one transaction, like the integration's batch.
// Run with: sf apex run -o ProntoApp -f simulate-hub-load.apex
// Mix: on time, late (21-40 min), very late (> 40), repeated orders, archived, and migrated drop-offs.
List<Mrch_Site__c> sites = [SELECT Id FROM Mrch_Site__c ORDER BY Name];
List<Drop_Evt__c> drops = new List<Drop_Evt__c>();
for (Integer i = 0; i < 200; i++) {
    Integer lateMin = Math.mod(i, 4) == 0 ? 0 : (Math.mod(i, 4) == 1 ? 10 : (Math.mod(i, 4) == 2 ? 25 : 55));
    drops.add(new Drop_Evt__c(
        Ord_Ref__c = 'HUB-' + String.valueOf(1000 + (Math.mod(i, 50) == 49 ? i - 1 : i)), // every 50th repeats the previous order
        Late_Min__c = lateMin,
        Drop_At__c = System.now().addMinutes(-i),
        Site__c = sites[Math.mod(i, sites.size())].Id,
        Is_Arch__c = (i == 7),
        Migr_Btch__c = (i == 11 ? 'MIGR-2021-04' : null)
    ));
}
Database.SaveResult[] results = Database.insert(drops, false);
Integer ok = 0;
for (Database.SaveResult r : results) { if (r.isSuccess()) { ok++; } else { System.debug(LoggingLevel.ERROR, r.getErrors()); } }
System.debug(LoggingLevel.INFO, 'Hub load: ' + ok + ' of ' + drops.size() + ' drop-offs saved');
System.debug(LoggingLevel.INFO, 'Late refunds now: ' + [SELECT COUNT() FROM Refnd_Req__c WHERE Rsn__c = 'Late']);
