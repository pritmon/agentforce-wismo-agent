/**
 * GetOrderStatusTest
 * -----------------------------------------------------------------------------
 * Unit tests for the GetOrderStatus invocable action.
 *
 * Covers: exact match, case-insensitive match, email mismatch, unknown order,
 * blank/missing input, null & empty invocations, bulk processing, the delayed-
 * order message branch, and execution under the read-only WISMO_Agent_Access
 * permission set (verifying WITH USER_MODE behaves for a least-privilege user).
 */
@IsTest
private class GetOrderStatusTest {

    private static final String KNOWN_ORDER = 'WISMO-1001';
    private static final String KNOWN_EMAIL = 'alex.customer@example.com';

    @TestSetup
    static void setup() {
        List<Order__c> orders = new List<Order__c>{
            new Order__c(
                OrderNumber__c = KNOWN_ORDER,
                CustomerEmail__c = KNOWN_EMAIL,
                Status__c = 'In Transit',
                ExpectedDelivery__c = Date.today().addDays(3)
            ),
            new Order__c(
                OrderNumber__c = 'WISMO-1002',
                CustomerEmail__c = 'jordan.buyer@example.com',
                Status__c = 'Delayed',
                ExpectedDelivery__c = Date.today().addDays(7),
                DelayReason__c = 'Carrier weather delay in transit hub'
            ),
            new Order__c(
                OrderNumber__c = 'WISMO-1003',
                CustomerEmail__c = 'sam.shopper@example.com',
                Status__c = 'Delivered',
                ExpectedDelivery__c = Date.today().addDays(-2)
            )
        };
        insert orders;
    }

    private static GetOrderStatus.Request makeRequest(String orderNo, String email) {
        GetOrderStatus.Request req = new GetOrderStatus.Request();
        req.orderNumber = orderNo;
        req.customerEmail = email;
        return req;
    }

    // --- Happy path ----------------------------------------------------------
    @IsTest
    static void returnsDetailsWhenOrderAndEmailMatch() {
        Test.startTest();
        List<GetOrderStatus.Response> results = GetOrderStatus.getOrderStatus(
            new List<GetOrderStatus.Request>{ makeRequest(KNOWN_ORDER, KNOWN_EMAIL) });
        Test.stopTest();

        System.assertEquals(1, results.size(), 'Expected one response');
        GetOrderStatus.Response r = results[0];
        System.assertEquals(true, r.found, 'Order should be found');
        System.assertEquals(KNOWN_ORDER, r.orderNumber, 'Order number echoed');
        System.assertEquals('In Transit', r.status, 'Status returned');
        System.assertEquals(Date.today().addDays(3), r.expectedDelivery, 'ETA returned');
        System.assert(String.isNotBlank(r.message), 'Message should be populated');
        System.assert(r.message.contains('In Transit'), 'Message should mention status');
    }

    // --- Case-insensitive match ---------------------------------------------
    @IsTest
    static void matchesCaseInsensitivelyAndTrimsWhitespace() {
        Test.startTest();
        List<GetOrderStatus.Response> results = GetOrderStatus.getOrderStatus(
            new List<GetOrderStatus.Request>{
                makeRequest('  wismo-1001  ', '  ALEX.CUSTOMER@EXAMPLE.COM  ') });
        Test.stopTest();

        System.assertEquals(true, results[0].found,
            'Lookup should succeed despite case and surrounding whitespace');
    }

    // --- Email mismatch returns the same safe message as not-found -----------
    @IsTest
    static void hidesOrderWhenEmailDoesNotMatch() {
        Test.startTest();
        List<GetOrderStatus.Response> results = GetOrderStatus.getOrderStatus(
            new List<GetOrderStatus.Request>{
                makeRequest(KNOWN_ORDER, 'not.the.owner@example.com') });
        Test.stopTest();

        GetOrderStatus.Response r = results[0];
        System.assertEquals(false, r.found, 'Should not be found with wrong email');
        System.assertEquals(GetOrderStatus.NOT_FOUND_MESSAGE, r.message,
            'Email mismatch must return the generic not-found message (no info leak)');
        System.assertEquals(null, r.status, 'No status leaked');
        System.assertEquals(null, r.expectedDelivery, 'No ETA leaked');
    }

    // --- Unknown order number ------------------------------------------------
    @IsTest
    static void returnsNotFoundForUnknownOrder() {
        Test.startTest();
        List<GetOrderStatus.Response> results = GetOrderStatus.getOrderStatus(
            new List<GetOrderStatus.Request>{
                makeRequest('DOES-NOT-EXIST', KNOWN_EMAIL) });
        Test.stopTest();

        GetOrderStatus.Response r = results[0];
        System.assertEquals(false, r.found, 'Unknown order is not found');
        System.assertEquals(GetOrderStatus.NOT_FOUND_MESSAGE, r.message,
            'Unknown order returns the same generic message as an email mismatch');
    }

    // --- Missing / blank inputs ---------------------------------------------
    @IsTest
    static void returnsMissingInputMessageWhenEitherFieldBlank() {
        Test.startTest();
        List<GetOrderStatus.Response> results = GetOrderStatus.getOrderStatus(
            new List<GetOrderStatus.Request>{
                makeRequest('', KNOWN_EMAIL),
                makeRequest(KNOWN_ORDER, '   '),
                makeRequest(null, null)
            });
        Test.stopTest();

        for (GetOrderStatus.Response r : results) {
            System.assertEquals(false, r.found, 'Blank input cannot be found');
            System.assertEquals(GetOrderStatus.MISSING_INPUT_MESSAGE, r.message,
                'Blank input should prompt for both fields');
        }
    }

    // --- Null & empty invocations -------------------------------------------
    @IsTest
    static void handlesNullAndEmptyRequestLists() {
        Test.startTest();
        List<GetOrderStatus.Response> nullResult = GetOrderStatus.getOrderStatus(null);
        List<GetOrderStatus.Response> emptyResult =
            GetOrderStatus.getOrderStatus(new List<GetOrderStatus.Request>());
        Test.stopTest();

        System.assertEquals(0, nullResult.size(), 'Null list yields no responses');
        System.assertEquals(0, emptyResult.size(), 'Empty list yields no responses');
    }

    // --- Delayed order surfaces the delay reason -----------------------------
    @IsTest
    static void includesDelayReasonForDelayedOrder() {
        Test.startTest();
        List<GetOrderStatus.Response> results = GetOrderStatus.getOrderStatus(
            new List<GetOrderStatus.Request>{
                makeRequest('WISMO-1002', 'jordan.buyer@example.com') });
        Test.stopTest();

        GetOrderStatus.Response r = results[0];
        System.assertEquals(true, r.found, 'Delayed order should be found');
        System.assertEquals('Delayed', r.status, 'Status is Delayed');
        System.assertEquals('Carrier weather delay in transit hub', r.delayReason,
            'Delay reason returned');
        System.assert(r.message.contains('Carrier weather delay'),
            'Message should include the delay reason for a delayed order');
    }

    // --- Bulk: mixed valid / invalid, order preserved ------------------------
    @IsTest
    static void processesBulkRequestsInOrder() {
        List<GetOrderStatus.Request> reqs = new List<GetOrderStatus.Request>{
            makeRequest(KNOWN_ORDER, KNOWN_EMAIL),                 // found
            makeRequest('WISMO-1003', 'wrong@example.com'),        // email mismatch
            makeRequest('NOPE-9999', 'whoever@example.com'),       // unknown
            makeRequest('WISMO-1003', 'sam.shopper@example.com')   // found
        };

        Test.startTest();
        List<GetOrderStatus.Response> results = GetOrderStatus.getOrderStatus(reqs);
        Test.stopTest();

        System.assertEquals(4, results.size(), 'One response per request, in order');
        System.assertEquals(true, results[0].found);
        System.assertEquals(false, results[1].found);
        System.assertEquals(false, results[2].found);
        System.assertEquals(true, results[3].found);
        System.assertEquals('Delivered', results[3].status);
    }

    // --- Runs correctly under the least-privilege permission set -------------
    @IsTest
    static void worksUnderReadOnlyPermissionSet() {
        User agentUser = buildAgentUser();
        if (agentUser == null) {
            // Org has no spare Standard User license in the test context; skip gracefully.
            return;
        }

        System.runAs(agentUser) {
            Test.startTest();
            List<GetOrderStatus.Response> results = GetOrderStatus.getOrderStatus(
                new List<GetOrderStatus.Request>{ makeRequest(KNOWN_ORDER, KNOWN_EMAIL) });
            Test.stopTest();

            System.assertEquals(true, results[0].found,
                'Agent user with read-only perm set should read order status');
            System.assertEquals('In Transit', results[0].status);
        }
    }

    /**
     * Creates a minimal Standard User and assigns the WISMO_Agent_Access
     * permission set. Returns null if the environment cannot provide the
     * profile/perm set so the caller can skip without failing the suite.
     */
    private static User buildAgentUser() {
        List<Profile> profiles = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        List<PermissionSet> permSets =
            [SELECT Id FROM PermissionSet WHERE Name = 'WISMO_Agent_Access' LIMIT 1];
        if (profiles.isEmpty() || permSets.isEmpty()) {
            return null;
        }

        String unique = 'wismo' + DateTime.now().getTime();
        User u = new User(
            FirstName = 'WISMO',
            LastName = 'Agent',
            Email = unique + '@example.com',
            Username = unique + '@wismo-agent.test',
            Alias = 'wismo',
            TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            ProfileId = profiles[0].Id
        );
        insert u;
        insert new PermissionSetAssignment(
            AssigneeId = u.Id, PermissionSetId = permSets[0].Id);
        return u;
    }
}
