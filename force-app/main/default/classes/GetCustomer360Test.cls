/**
 * GetCustomer360Test
 * -----------------------------------------------------------------------------
 * Unit tests for the GetCustomer360 invocable action.
 *
 * Covers: resolution by account name, account number, and contact email;
 * disambiguation when several accounts match; not-found and missing-input;
 * null / empty invocations; every next-best-action branch (Critical, renewal
 * past, High case, renewal soon, open cases, At Risk, Healthy); bulk processing
 * with order preserved; and execution under the read-only
 * Customer360_Agent_Access permission set (verifying WITH USER_MODE behaves for
 * a least-privilege user).
 *
 * All data is fabricated for tests. No real customers.
 */
@IsTest
private class GetCustomer360Test {

    @TestSetup
    static void setup() {
        // The action queries WITH USER_MODE, which enforces field-level security.
        // Custom fields deployed via metadata grant no FLS by default, so the
        // test-running user needs the agent permission set to read them — exactly
        // how the real agent user runs. (Wrapped in runAs to avoid mixed DML
        // between the setup object PermissionSetAssignment and the data below.)
        assignAgentPermSetToCurrentUser();

        List<Account> accounts = new List<Account>{
            acc('Acme Corporation', 'ACC-1001', 'Healthy',  250000, 'Enterprise',  Date.today().addDays(180)),
            acc('Globex Corporation', 'ACC-1002', 'Critical', 90000, 'Mid-Market', Date.today().addDays(20)),
            acc('Initech', 'ACC-1003', 'At Risk', 40000, 'SMB', null),
            acc('Umbrella Corp', 'ACC-1004', 'Healthy', 120000, 'Mid-Market', Date.today().addDays(30)),
            acc('Stark Industries', 'ACC-1005', 'Healthy', 500000, 'Enterprise', Date.today().addDays(-10)),
            acc('Soylent Corp', 'ACC-1006', 'Healthy', 60000, 'SMB', null),
            acc('Healthy Co', 'ACC-1007', 'Healthy', 75000, 'Mid-Market', null),
            acc('Duplicate Co', 'ACC-1008', 'Healthy', 10000, 'SMB', null),
            acc('Duplicate Co', 'ACC-1009', 'Healthy', 20000, 'SMB', null)
        };
        insert accounts;

        Map<String, Id> idByNumber = new Map<String, Id>();
        for (Account a : accounts) {
            idByNumber.put(a.AccountNumber, a.Id);
        }

        insert new List<Contact>{
            new Contact(
                LastName = 'Buyer', FirstName = 'Jane',
                Email = 'jane.buyer@acme.example.com', Phone = '555-0100',
                Title = 'Head of IT', AccountId = idByNumber.get('ACC-1001'))
        };

        insert new List<Case>{
            new Case(AccountId = idByNumber.get('ACC-1001'), Subject = 'Login question',
                     Status = 'New', Priority = 'Low'),
            new Case(AccountId = idByNumber.get('ACC-1002'), Subject = 'Outage',
                     Status = 'New', Priority = 'High'),
            new Case(AccountId = idByNumber.get('ACC-1002'), Subject = 'Billing query',
                     Status = 'New', Priority = 'Medium'),
            new Case(AccountId = idByNumber.get('ACC-1006'), Subject = 'Data import failing',
                     Status = 'New', Priority = 'High')
        };

        insert new List<Opportunity>{
            new Opportunity(AccountId = idByNumber.get('ACC-1001'), Name = 'Acme Expansion',
                            StageName = 'Prospecting', Amount = 50000, CloseDate = Date.today().addDays(45)),
            new Opportunity(AccountId = idByNumber.get('ACC-1002'), Name = 'Globex Renewal',
                            StageName = 'Negotiation/Review', Amount = 90000, CloseDate = Date.today().addDays(15))
        };
    }

    private static void assignAgentPermSetToCurrentUser() {
        List<PermissionSet> ps =
            [SELECT Id FROM PermissionSet WHERE Name = 'Customer360_Agent_Access' LIMIT 1];
        if (ps.isEmpty()) {
            return;
        }
        Id me = UserInfo.getUserId();
        List<PermissionSetAssignment> existing = [
            SELECT Id FROM PermissionSetAssignment
            WHERE AssigneeId = :me AND PermissionSetId = :ps[0].Id
        ];
        if (!existing.isEmpty()) {
            return;
        }
        User current = new User(Id = me);
        System.runAs(current) {
            insert new PermissionSetAssignment(AssigneeId = me, PermissionSetId = ps[0].Id);
        }
    }

    private static Account acc(String name, String acctNum, String health,
                               Decimal ltv, String segment, Date renewal) {
        return new Account(
            Name = name,
            AccountNumber = acctNum,
            Customer_Health__c = health,
            Lifetime_Value__c = ltv,
            Segment__c = segment,
            Renewal_Date__c = renewal
        );
    }

    private static GetCustomer360.Request req(String term) {
        GetCustomer360.Request r = new GetCustomer360.Request();
        r.customerSearch = term;
        return r;
    }

    /**
     * Runs the action as the current user inside System.runAs. A permission set
     * assigned in @TestSetup does not refresh the running user's cached
     * permissions within a test method; System.runAs forces that refresh so the
     * WITH USER_MODE field-level security grants take effect.
     */
    private static List<GetCustomer360.Response> runAsAgent(List<GetCustomer360.Request> reqs) {
        List<GetCustomer360.Response> out;
        System.runAs(new User(Id = UserInfo.getUserId())) {
            out = GetCustomer360.getCustomer360(reqs);
        }
        return out;
    }

    private static GetCustomer360.Response lookupOne(String term) {
        return runAsAgent(new List<GetCustomer360.Request>{ req(term) })[0];
    }

    // --- Resolution by account name -----------------------------------------
    @IsTest
    static void resolvesByAccountName() {
        Test.startTest();
        GetCustomer360.Response r = lookupOne('Acme Corporation');
        Test.stopTest();

        System.assertEquals(true, r.found, 'Account should be found by name');
        System.assertEquals('Acme Corporation', r.accountName);
        System.assertEquals('ACC-1001', r.accountNumber);
        System.assertEquals('Healthy', r.healthStatus);
        System.assertEquals('Enterprise', r.segment);
        System.assertEquals(1, r.openCaseCount, 'One open case expected');
        System.assertEquals(1, r.openOpportunityCount, 'One open opportunity expected');
        System.assertEquals('Jane Buyer', r.primaryContactName, 'Primary contact resolved');
        System.assert(String.isNotBlank(r.message), 'Message populated');
        System.assert(r.message.contains('Customer 360'), 'Message is a 360 summary');
    }

    // --- Resolution by account number (case-insensitive) --------------------
    @IsTest
    static void resolvesByAccountNumberIgnoringCase() {
        Test.startTest();
        GetCustomer360.Response r = lookupOne('  acc-1002  ');
        Test.stopTest();

        System.assertEquals(true, r.found, 'Found by account number despite case/space');
        System.assertEquals('Globex Corporation', r.accountName);
    }

    // --- Resolution by contact email ----------------------------------------
    @IsTest
    static void resolvesByContactEmail() {
        Test.startTest();
        GetCustomer360.Response r = lookupOne('JANE.BUYER@ACME.EXAMPLE.COM');
        Test.stopTest();

        System.assertEquals(true, r.found, 'Found via contact email, case-insensitive');
        System.assertEquals('Acme Corporation', r.accountName);
    }

    // --- Disambiguation when more than one account matches -------------------
    @IsTest
    static void returnsDisambiguationForMultipleMatches() {
        Test.startTest();
        GetCustomer360.Response r = lookupOne('Duplicate Co');
        Test.stopTest();

        System.assertEquals(false, r.found, 'Ambiguous match is not "found"');
        System.assertEquals(true, r.needsDisambiguation, 'Should flag disambiguation');
        System.assert(r.message.contains('ACC-1008'), 'Candidate listed');
        System.assert(r.message.contains('ACC-1009'), 'Candidate listed');
        System.assertEquals(null, r.healthStatus, 'No single account detail leaked');
    }

    // --- Not found -----------------------------------------------------------
    @IsTest
    static void returnsNotFoundForUnknownCustomer() {
        Test.startTest();
        GetCustomer360.Response r = lookupOne('Nonexistent Ltd');
        Test.stopTest();

        System.assertEquals(false, r.found);
        System.assertEquals(false, r.needsDisambiguation);
        System.assertEquals(GetCustomer360.NOT_FOUND_MESSAGE, r.message);
    }

    // --- Missing / blank input ----------------------------------------------
    @IsTest
    static void returnsMissingInputForBlank() {
        Test.startTest();
        List<GetCustomer360.Response> results = GetCustomer360.getCustomer360(
            new List<GetCustomer360.Request>{ req('   '), req(null) });
        Test.stopTest();

        for (GetCustomer360.Response r : results) {
            System.assertEquals(false, r.found);
            System.assertEquals(GetCustomer360.MISSING_INPUT_MESSAGE, r.message);
        }
    }

    // --- Null & empty invocations -------------------------------------------
    @IsTest
    static void handlesNullAndEmptyRequestLists() {
        Test.startTest();
        System.assertEquals(0, GetCustomer360.getCustomer360(null).size());
        System.assertEquals(0,
            GetCustomer360.getCustomer360(new List<GetCustomer360.Request>()).size());
        Test.stopTest();
    }

    // --- Next best action: Critical health wins ------------------------------
    @IsTest
    static void nbaCriticalHealth() {
        GetCustomer360.Response r = lookupOne('Globex Corporation');
        System.assertEquals('High', r.highestCasePriority, 'Highest open-case priority is High');
        System.assert(r.nextBestAction.contains('Critical'),
            'Critical health should drive the next best action');
    }

    // --- Next best action: renewal already passed ----------------------------
    @IsTest
    static void nbaRenewalPast() {
        GetCustomer360.Response r = lookupOne('Stark Industries');
        System.assert(r.nextBestAction.contains('passed'),
            'Past renewal should drive the next best action');
    }

    // --- Next best action: High-priority open case (healthy account) ---------
    @IsTest
    static void nbaHighPriorityCase() {
        GetCustomer360.Response r = lookupOne('Soylent Corp');
        System.assertEquals('High', r.highestCasePriority);
        System.assert(r.nextBestAction.contains('High-priority'),
            'High-priority case should drive the next best action');
    }

    // --- Next best action: renewal due soon ----------------------------------
    @IsTest
    static void nbaRenewalSoon() {
        GetCustomer360.Response r = lookupOne('Umbrella Corp');
        System.assert(r.nextBestAction.contains('Renewal is due'),
            'Upcoming renewal should drive the next best action');
    }

    // --- Next best action: open cases follow-up ------------------------------
    @IsTest
    static void nbaOpenCasesFollowUp() {
        GetCustomer360.Response r = lookupOne('Acme Corporation');
        System.assert(r.nextBestAction.contains('open case'),
            'Open cases (no higher signal) should drive the next best action');
    }

    // --- Next best action: At Risk -------------------------------------------
    @IsTest
    static void nbaAtRisk() {
        GetCustomer360.Response r = lookupOne('Initech');
        System.assert(r.nextBestAction.contains('At Risk'),
            'At Risk (no higher signal) should drive the next best action');
    }

    // --- Next best action: healthy, nothing pending --------------------------
    @IsTest
    static void nbaHealthyNoAction() {
        GetCustomer360.Response r = lookupOne('Healthy Co');
        System.assert(r.nextBestAction.contains('healthy'),
            'Healthy account with nothing pending needs no action');
    }

    // --- Bulk: mixed inputs, order preserved ---------------------------------
    @IsTest
    static void processesBulkRequestsInOrder() {
        List<GetCustomer360.Request> reqs = new List<GetCustomer360.Request>{
            req('Acme Corporation'),   // found
            req('Nonexistent Ltd'),    // not found
            req('Duplicate Co'),       // disambiguation
            req('ACC-1003')            // found by number
        };

        Test.startTest();
        List<GetCustomer360.Response> results = runAsAgent(reqs);
        Test.stopTest();

        System.assertEquals(4, results.size(), 'One response per request, in order');
        System.assertEquals(true, results[0].found);
        System.assertEquals(false, results[1].found);
        System.assertEquals(true, results[2].needsDisambiguation);
        System.assertEquals('Initech', results[3].accountName);
    }

    // --- Runs correctly under the least-privilege permission set -------------
    @IsTest
    static void worksUnderReadOnlyPermissionSet() {
        User agentUser = buildAgentUser();
        if (agentUser == null) {
            return; // No spare license / perm set in this context; skip gracefully.
        }

        System.runAs(agentUser) {
            Test.startTest();
            GetCustomer360.Response r = lookupOne('ACC-1001');
            Test.stopTest();

            System.assertEquals(true, r.found,
                'Agent user with read-only perm set should read the 360 snapshot');
            System.assertEquals('Acme Corporation', r.accountName);
            System.assertEquals('Healthy', r.healthStatus,
                'Custom field readable via the permission set FLS grant');
        }
    }

    private static User buildAgentUser() {
        List<Profile> profiles = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        List<PermissionSet> permSets =
            [SELECT Id FROM PermissionSet WHERE Name = 'Customer360_Agent_Access' LIMIT 1];
        if (profiles.isEmpty() || permSets.isEmpty()) {
            return null;
        }

        String unique = 'c360' + DateTime.now().getTime();
        User u = new User(
            FirstName = 'Customer360',
            LastName = 'Agent',
            Email = unique + '@example.com',
            Username = unique + '@c360-agent.test',
            Alias = 'c360',
            TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            ProfileId = profiles[0].Id
        );
        insert u;
        insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = permSets[0].Id);
        return u;
    }
}
