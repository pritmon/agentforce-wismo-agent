/**
 * Customer360LookupTest
 * -----------------------------------------------------------------------------
 * Verifies the @AuraEnabled LWC wrapper faithfully mirrors the governed
 * GetCustomer360 action: a successful snapshot, a not-found result, and a
 * disambiguation result.
 */
@IsTest
private class Customer360LookupTest {

    @TestSetup
    static void setup() {
        // The underlying action queries WITH USER_MODE (enforces FLS). Give the
        // test-running user the agent permission set so it can read the custom
        // Account fields — just like the real agent user. Wrapped in runAs to
        // avoid mixed DML with the Account inserts below.
        List<PermissionSet> ps =
            [SELECT Id FROM PermissionSet WHERE Name = 'Customer360_Agent_Access' LIMIT 1];
        if (!ps.isEmpty()) {
            Id me = UserInfo.getUserId();
            List<PermissionSetAssignment> existing = [
                SELECT Id FROM PermissionSetAssignment
                WHERE AssigneeId = :me AND PermissionSetId = :ps[0].Id
            ];
            if (existing.isEmpty()) {
                User current = new User(Id = me);
                System.runAs(current) {
                    insert new PermissionSetAssignment(
                        AssigneeId = me, PermissionSetId = ps[0].Id);
                }
            }
        }

        insert new List<Account>{
            new Account(Name = 'Acme Corporation', AccountNumber = 'ACC-1001',
                        Customer_Health__c = 'Healthy', Lifetime_Value__c = 250000,
                        Segment__c = 'Enterprise', Renewal_Date__c = Date.today().addDays(180)),
            new Account(Name = 'Duplicate Co', AccountNumber = 'ACC-1008', Customer_Health__c = 'Healthy'),
            new Account(Name = 'Duplicate Co', AccountNumber = 'ACC-1009', Customer_Health__c = 'Healthy')
        };
    }

    /**
     * System.runAs forces the @TestSetup permission-set assignment to take effect
     * so the WITH USER_MODE query can read the custom Account fields.
     */
    private static Customer360Lookup.Result lookup(String term) {
        Customer360Lookup.Result r;
        System.runAs(new User(Id = UserInfo.getUserId())) {
            r = Customer360Lookup.lookup(term);
        }
        return r;
    }

    @IsTest
    static void wrapperReturnsSnapshot() {
        Test.startTest();
        Customer360Lookup.Result r = lookup('Acme Corporation');
        Test.stopTest();

        System.assertEquals(true, r.found, 'Wrapper should surface a found snapshot');
        System.assertEquals('Acme Corporation', r.accountName);
        System.assertEquals('Healthy', r.healthStatus);
        System.assert(String.isNotBlank(r.nextBestAction), 'Next best action passed through');
        System.assert(String.isNotBlank(r.message), 'Message passed through');
    }

    @IsTest
    static void wrapperReturnsNotFound() {
        Test.startTest();
        Customer360Lookup.Result r = lookup('Nonexistent Ltd');
        Test.stopTest();

        System.assertEquals(false, r.found);
        System.assert(String.isNotBlank(r.message));
    }

    @IsTest
    static void wrapperReturnsDisambiguation() {
        Test.startTest();
        Customer360Lookup.Result r = lookup('Duplicate Co');
        Test.stopTest();

        System.assertEquals(false, r.found);
        System.assertEquals(true, r.needsDisambiguation);
    }
}
