/**
 * GetOrderStatus
 * -----------------------------------------------------------------------------
 * Invocable action for the Agentforce WISMO ("Where Is My Order?") agent.
 *
 * Given an order number AND the email on the order, it returns the order's
 * status, ETA and (if any) delay reason — but ONLY when BOTH values match the
 * same record. If they do not match, or the order does not exist, it returns a
 * single safe "not found" message that is identical in both cases, so the action
 * never reveals whether a given order number exists for someone else.
 *
 * Design notes
 *  - `with sharing` + `WITH USER_MODE` so the action runs under the agent
 *    user's own object/field permissions (the read-only WISMO_Agent_Access
 *    permission set), not in system context.
 *  - Bulk-safe: one SOQL query handles every request in the invocation.
 *  - No DML, no callouts, no PII echoed back beyond what the verified caller
 *    already supplied.
 */
public with sharing class GetOrderStatus {

    @TestVisible
    private static final String NOT_FOUND_MESSAGE =
        'We couldn\'t find an order matching those details. ' +
        'Please double-check the order number and the email address used to place the order.';

    @TestVisible
    private static final String MISSING_INPUT_MESSAGE =
        'Please provide both your order number and the email address on the order so I can look it up.';

    // -------------------------------------------------------------------------
    // Invocable entry point
    // -------------------------------------------------------------------------
    @InvocableMethod(
        label='Get Order Status'
        description='Returns order status, ETA and delay reason only when the supplied order number and email both match the same order. Otherwise returns a safe not-found message.'
        category='WISMO')
    public static List<Response> getOrderStatus(List<Request> requests) {
        List<Response> responses = new List<Response>();
        if (requests == null || requests.isEmpty()) {
            return responses;
        }

        // Normalize inputs and collect the order numbers we actually need to query.
        List<String> normalizedOrderNumbers = new List<String>();
        List<String> normalizedEmails = new List<String>();
        List<Boolean> inputValid = new List<Boolean>();
        Set<String> orderNumbersToQuery = new Set<String>();

        for (Request req : requests) {
            String orderNo = req == null ? null : safeTrim(req.orderNumber);
            String email   = req == null ? null : safeTrim(req.customerEmail);
            Boolean valid  = String.isNotBlank(orderNo) && String.isNotBlank(email);

            normalizedOrderNumbers.add(orderNo);
            normalizedEmails.add(email);
            inputValid.add(valid);

            if (valid) {
                orderNumbersToQuery.add(orderNo);
            }
        }

        // One query for the whole batch, under the running user's permissions.
        Map<String, Order__c> ordersByNumber = new Map<String, Order__c>();
        if (!orderNumbersToQuery.isEmpty()) {
            for (Order__c o : [
                SELECT OrderNumber__c, CustomerEmail__c, Status__c,
                       ExpectedDelivery__c, DelayReason__c
                FROM Order__c
                WHERE OrderNumber__c IN :orderNumbersToQuery
                WITH USER_MODE
            ]) {
                // Keyed on a case-insensitive order number so lookup matches SOQL semantics.
                ordersByNumber.put(o.OrderNumber__c.toLowerCase(), o);
            }
        }

        // Build one response per request.
        for (Integer i = 0; i < requests.size(); i++) {
            Response res = new Response();

            if (!inputValid[i]) {
                res.found = false;
                res.message = MISSING_INPUT_MESSAGE;
                responses.add(res);
                continue;
            }

            Order__c match = ordersByNumber.get(normalizedOrderNumbers[i].toLowerCase());

            // The order must exist AND the email must match (case-insensitive).
            if (match != null
                && String.isNotBlank(match.CustomerEmail__c)
                && match.CustomerEmail__c.equalsIgnoreCase(normalizedEmails[i])) {

                res.found = true;
                res.orderNumber = match.OrderNumber__c;
                res.status = match.Status__c;
                res.expectedDelivery = match.ExpectedDelivery__c;
                res.delayReason = match.DelayReason__c;
                res.message = buildCustomerMessage(match);
            } else {
                // Same response whether the order is missing or the email mismatches.
                res.found = false;
                res.message = NOT_FOUND_MESSAGE;
            }

            responses.add(res);
        }

        return responses;
    }

    // -------------------------------------------------------------------------
    // Helpers
    // -------------------------------------------------------------------------
    private static String safeTrim(String value) {
        return value == null ? null : value.trim();
    }

    /**
     * Builds a concise, customer-safe status sentence the agent can read back.
     * Deliberately makes no promises about compensation or refunds.
     */
    @TestVisible
    private static String buildCustomerMessage(Order__c o) {
        String status = String.isBlank(o.Status__c) ? 'being processed' : o.Status__c;
        String msg = 'Order ' + o.OrderNumber__c + ' is currently: ' + status + '.';

        if (o.ExpectedDelivery__c != null) {
            msg += ' Estimated delivery: ' + o.ExpectedDelivery__c.format() + '.';
        }
        if ('Delayed'.equalsIgnoreCase(o.Status__c) && String.isNotBlank(o.DelayReason__c)) {
            msg += ' Reason for the delay: ' + o.DelayReason__c + '.';
        }
        return msg;
    }

    // -------------------------------------------------------------------------
    // Invocable input / output
    // -------------------------------------------------------------------------
    public class Request {
        @InvocableVariable(
            label='Order Number'
            description='The customer-facing order number to look up.'
            required=true)
        public String orderNumber;

        @InvocableVariable(
            label='Customer Email'
            description='The email address the caller claims is on the order. Must match for details to be returned.'
            required=true)
        public String customerEmail;
    }

    public class Response {
        @InvocableVariable(
            label='Found'
            description='True only when the order number and email matched the same order.')
        public Boolean found = false;

        @InvocableVariable(
            label='Order Number'
            description='Echoed order number when found; blank otherwise.')
        public String orderNumber;

        @InvocableVariable(
            label='Status'
            description='Order status when found; blank otherwise.')
        public String status;

        @InvocableVariable(
            label='Expected Delivery'
            description='Estimated delivery date when found; blank otherwise.')
        public Date expectedDelivery;

        @InvocableVariable(
            label='Delay Reason'
            description='Reason for delay when the order is delayed; blank otherwise.')
        public String delayReason;

        @InvocableVariable(
            label='Message'
            description='A ready-to-read, customer-safe summary for the agent to relay.')
        public String message;
    }
}
