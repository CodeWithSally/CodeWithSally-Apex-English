import { LightningElement, api, wire } from "lwc";
import { getRelatedListRecords } from "lightning/uiRelatedListApi";

/**
 * Late-delivery refunds (Refnd_Req__c with Rsn__c = Late) linked to a storefront by
 * Refnd_Req__c.Site__c. Reads through the UI API as the viewing user, so field access
 * and sharing apply. Replaces the Dynamic Related List whose Rsn__c filter could not be
 * deployed (spec Section 11, finding 1).
 */
export const RELATED_LIST_ID = "Refnd_Req_Site__r";
export const LATE_FILTER = '{ Rsn__c: { eq: "Late" } }';
export const REFUND_FIELDS = [
  "Refnd_Req__c.Name",
  "Refnd_Req__c.Ord_Ref__c",
  "Refnd_Req__c.Amt__c",
  "Refnd_Req__c.Appr__c",
  "Refnd_Req__c.CreatedDate"
];
const NEWEST_FIRST = ["-Refnd_Req__c.CreatedDate"];
const PAGE_SIZE = 10;

const COLUMNS = [
  {
    label: "Refund",
    fieldName: "url",
    type: "url",
    typeAttributes: { label: { fieldName: "name" } }
  },
  { label: "Order", fieldName: "orderRef" },
  { label: "Amount", fieldName: "amount", type: "currency" },
  { label: "Approved", fieldName: "approved", type: "boolean" },
  { label: "Created", fieldName: "createdDate", type: "date" }
];

function errorMessage(error) {
  const body = Array.isArray(error?.body) ? error.body : [error?.body];
  const messages = body.map((b) => b?.message).filter(Boolean);
  return messages.length ? messages.join("; ") : "Unknown error";
}

export default class LateDeliveryRefunds extends LightningElement {
  @api recordId;
  columns = COLUMNS;
  rows = [];
  error;
  loaded = false;

  @wire(getRelatedListRecords, {
    parentRecordId: "$recordId",
    relatedListId: RELATED_LIST_ID,
    fields: REFUND_FIELDS,
    where: LATE_FILTER,
    sortBy: NEWEST_FIRST,
    pageSize: PAGE_SIZE
  })
  wiredRefunds({ data, error }) {
    if (data) {
      this.rows = data.records.map((record) => ({
        id: record.id,
        url: `/${record.id}`,
        name: record.fields.Name.value,
        orderRef: record.fields.Ord_Ref__c.value,
        amount: record.fields.Amt__c.value,
        approved: record.fields.Appr__c.value,
        createdDate: record.fields.CreatedDate.value
      }));
      this.error = undefined;
      this.loaded = true;
    } else if (error) {
      this.rows = [];
      this.error = errorMessage(error);
      this.loaded = true;
    }
  }

  get hasRows() {
    return this.rows.length > 0;
  }

  get isEmpty() {
    return this.loaded && !this.error && !this.hasRows;
  }
}
