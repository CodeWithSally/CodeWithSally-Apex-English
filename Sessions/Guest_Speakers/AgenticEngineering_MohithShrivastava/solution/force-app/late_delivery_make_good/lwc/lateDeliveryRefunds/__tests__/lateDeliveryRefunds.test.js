import { createElement } from "lwc";
import LateDeliveryRefunds from "c/lateDeliveryRefunds";
import { getRelatedListRecords } from "lightning/uiRelatedListApi";

const SITE_ID = "a0UWs00000EOLJNMA5";

function refund(id, name, amount) {
  return {
    id,
    fields: {
      Name: { value: name },
      Ord_Ref__c: { value: name.replace("Late delivery ", "") },
      Amt__c: { value: amount },
      Appr__c: { value: true },
      CreatedDate: { value: "2026-12-10T10:00:00.000Z" }
    }
  };
}

function mount() {
  const element = createElement("c-late-delivery-refunds", {
    is: LateDeliveryRefunds
  });
  element.recordId = SITE_ID;
  document.body.appendChild(element);
  return element;
}

describe("c-late-delivery-refunds", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
  });

  it("asks the UI API only for the storefront's Late refunds, newest first", async () => {
    mount();
    await Promise.resolve();
    expect(getRelatedListRecords.getLastConfig()).toEqual({
      parentRecordId: SITE_ID,
      relatedListId: "Refnd_Req_Site__r",
      fields: [
        "Refnd_Req__c.Name",
        "Refnd_Req__c.Ord_Ref__c",
        "Refnd_Req__c.Amt__c",
        "Refnd_Req__c.Appr__c",
        "Refnd_Req__c.CreatedDate"
      ],
      where: '{ Rsn__c: { eq: "Late" } }',
      sortBy: ["-Refnd_Req__c.CreatedDate"],
      pageSize: 10
    });
  });

  it("shows one row per refund returned", async () => {
    const element = mount();
    getRelatedListRecords.emit({
      records: [
        refund("a0F000000000001", "Late delivery A-1", 5),
        refund("a0F000000000002", "Late delivery A-2", 10)
      ]
    });
    await Promise.resolve();
    const table = element.shadowRoot.querySelector("lightning-datatable");
    expect(table.data).toEqual([
      expect.objectContaining({
        id: "a0F000000000001",
        url: "/a0F000000000001",
        orderRef: "A-1",
        amount: 5
      }),
      expect.objectContaining({ id: "a0F000000000002", amount: 10 })
    ]);
  });

  it("says so when there are no late refunds", async () => {
    const element = mount();
    getRelatedListRecords.emit({ records: [] });
    await Promise.resolve();
    expect(
      element.shadowRoot.querySelector('[data-id="empty"]')
    ).not.toBeNull();
    expect(element.shadowRoot.querySelector("lightning-datatable")).toBeNull();
  });

  it("shows the error instead of an empty list when the read fails", async () => {
    const element = mount();
    getRelatedListRecords.error([
      {
        message:
          "The related lists UI API currently does not support this related list"
      }
    ]);
    await Promise.resolve();
    const error = element.shadowRoot.querySelector('[data-id="error"]');
    expect(error.textContent).toContain("does not support this related list");
    expect(element.shadowRoot.querySelector('[data-id="empty"]')).toBeNull();
  });
});
