/**
 * seed-orders.apex
 * -----------------------------------------------------------------------------
 * Loads 8 fictional demo orders for the WISMO agent.
 *
 * Run with the Salesforce CLI after deploying the metadata:
 *   sf apex run --file scripts/apex/seed-orders.apex --target-org <alias>
 *
 * Safe to re-run: it upserts on the OrderNumber__c external ID, so existing
 * demo rows are updated in place rather than duplicated.
 *
 * All data below is fabricated for demonstration. No real customers.
 */
List<Order__c> demoOrders = new List<Order__c>{
    new Order__c(
        OrderNumber__c   = 'WISMO-1001',
        CustomerEmail__c = 'alex.customer@example.com',
        Status__c        = 'In Transit',
        ExpectedDelivery__c = Date.today().addDays(2)
    ),
    new Order__c(
        OrderNumber__c   = 'WISMO-1002',
        CustomerEmail__c = 'jordan.buyer@example.com',
        Status__c        = 'Delayed',
        ExpectedDelivery__c = Date.today().addDays(6),
        DelayReason__c   = 'Severe weather at the regional carrier hub'
    ),
    new Order__c(
        OrderNumber__c   = 'WISMO-1003',
        CustomerEmail__c = 'sam.shopper@example.com',
        Status__c        = 'Delivered',
        ExpectedDelivery__c = Date.today().addDays(-1)
    ),
    new Order__c(
        OrderNumber__c   = 'WISMO-1004',
        CustomerEmail__c = 'priya.patel@example.com',
        Status__c        = 'Processing',
        ExpectedDelivery__c = Date.today().addDays(5)
    ),
    new Order__c(
        OrderNumber__c   = 'WISMO-1005',
        CustomerEmail__c = 'liam.nguyen@example.com',
        Status__c        = 'Shipped',
        ExpectedDelivery__c = Date.today().addDays(4)
    ),
    new Order__c(
        OrderNumber__c   = 'WISMO-1006',
        CustomerEmail__c = 'maria.garcia@example.com',
        Status__c        = 'Delayed',
        ExpectedDelivery__c = Date.today().addDays(9),
        DelayReason__c   = 'Supplier backorder on one line item'
    ),
    new Order__c(
        OrderNumber__c   = 'WISMO-1007',
        CustomerEmail__c = 'chen.wei@example.com',
        Status__c        = 'Out for Delivery',
        ExpectedDelivery__c = Date.today()
    ),
    new Order__c(
        OrderNumber__c   = 'WISMO-1008',
        CustomerEmail__c = 'olivia.brown@example.com',
        Status__c        = 'Cancelled',
        ExpectedDelivery__c = null
    )
};

Schema.SObjectField externalId = Order__c.Fields.OrderNumber__c;
Database.UpsertResult[] results = Database.upsert(demoOrders, externalId, true);

Integer inserted = 0, updated = 0;
for (Database.UpsertResult r : results) {
    if (r.isSuccess()) {
        if (r.isCreated()) { inserted++; } else { updated++; }
    }
}
System.debug('WISMO seed complete — inserted: ' + inserted + ', updated: ' + updated
    + ', total: ' + demoOrders.size());
