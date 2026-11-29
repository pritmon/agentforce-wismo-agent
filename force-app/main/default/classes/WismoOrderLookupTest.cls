/**
 * WismoOrderLookupTest
 * -----------------------------------------------------------------------------
 * Unit tests for the LWC-facing wrapper. The deep security behaviour is already
 * covered by GetOrderStatusTest; here we confirm the wrapper maps results
 * correctly and still hides data on a mismatch (no info leak via the UI path).
 */
@IsTest
private class WismoOrderLookupTest {

    private static final String KNOWN_ORDER = 'WISMO-1001';
    private static final String KNOWN_EMAIL = 'alex.customer@example.com';

    @TestSetup
    static void setup() {
        insert new Order__c(
            OrderNumber__c = KNOWN_ORDER,
            CustomerEmail__c = KNOWN_EMAIL,
            Status__c = 'In Transit',
            ExpectedDelivery__c = Date.today().addDays(3)
        );
    }

    @IsTest
    static void returnsDetailsWhenOrderAndEmailMatch() {
        Test.startTest();
        WismoOrderLookup.Result r = WismoOrderLookup.lookup(KNOWN_ORDER, KNOWN_EMAIL);
        Test.stopTest();

        System.assertEquals(true, r.found, 'Order should be found');
        System.assertEquals(KNOWN_ORDER, r.orderNumber, 'Order number echoed');
        System.assertEquals('In Transit', r.status, 'Status returned');
        System.assert(String.isNotBlank(r.message), 'Message should be populated');
    }

    @IsTest
    static void hidesOrderWhenEmailDoesNotMatch() {
        Test.startTest();
        WismoOrderLookup.Result r =
            WismoOrderLookup.lookup(KNOWN_ORDER, 'not.the.owner@example.com');
        Test.stopTest();

        System.assertEquals(false, r.found, 'Wrong email must not be found');
        System.assertEquals(null, r.status, 'No status leaked through the wrapper');
        System.assert(String.isNotBlank(r.message), 'A safe message is still returned');
    }

    @IsTest
    static void returnsMissingInputMessageWhenBlank() {
        Test.startTest();
        WismoOrderLookup.Result r = WismoOrderLookup.lookup('', '');
        Test.stopTest();

        System.assertEquals(false, r.found, 'Blank input cannot be found');
    }
}
