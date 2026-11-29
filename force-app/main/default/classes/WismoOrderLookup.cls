/**
 * WismoOrderLookup
 * -----------------------------------------------------------------------------
 * Thin @AuraEnabled wrapper so a Lightning Web Component (LWC) can reuse the
 * EXACT same secure order lookup that the Agentforce agent and the Screen Flow
 * use. All verification (order number + email must match, no existence leak,
 * WITH USER_MODE) still happens inside GetOrderStatus — this class adds no new
 * data access and makes no security decisions of its own.
 */
public with sharing class WismoOrderLookup {

    /**
     * LWC-friendly result. GetOrderStatus.Response uses @InvocableVariable
     * (for Flow/Agent), which LWC cannot deserialize, so we expose an
     * @AuraEnabled copy here.
     */
    public class Result {
        @AuraEnabled public Boolean found;
        @AuraEnabled public String orderNumber;
        @AuraEnabled public String status;
        @AuraEnabled public Date expectedDelivery;
        @AuraEnabled public String delayReason;
        @AuraEnabled public String message;
    }

    @AuraEnabled
    public static Result lookup(String orderNumber, String customerEmail) {
        GetOrderStatus.Request req = new GetOrderStatus.Request();
        req.orderNumber = orderNumber;
        req.customerEmail = customerEmail;

        List<GetOrderStatus.Response> responses =
            GetOrderStatus.getOrderStatus(new List<GetOrderStatus.Request>{ req });

        Result r = new Result();
        if (!responses.isEmpty()) {
            GetOrderStatus.Response resp = responses[0];
            r.found = resp.found;
            r.orderNumber = resp.orderNumber;
            r.status = resp.status;
            r.expectedDelivery = resp.expectedDelivery;
            r.delayReason = resp.delayReason;
            r.message = resp.message;
        }
        return r;
    }
}
