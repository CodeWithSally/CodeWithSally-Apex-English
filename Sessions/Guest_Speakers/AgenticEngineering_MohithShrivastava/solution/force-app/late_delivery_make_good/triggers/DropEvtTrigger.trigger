trigger DropEvtTrigger on Drop_Evt__c(after insert, after update) {
    LateDeliveryRefundService.handleDropOffs(Trigger.new, Trigger.oldMap);
}
