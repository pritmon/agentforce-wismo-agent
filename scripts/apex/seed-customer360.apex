/**
 * seed-customer360.apex
 * -----------------------------------------------------------------------------
 * Loads fictional demo data for the Customer 360 Service Concierge agent:
 * 5 accounts (spanning every health / renewal / case signal), their primary
 * contacts, a spread of open cases, and open opportunities.
 *
 * Run with the Salesforce CLI after deploying the metadata:
 *   sf apex run --file scripts/apex/seed-customer360.apex --target-org <alias>
 *
 * Safe to re-run: it first deletes any demo accounts with these account numbers
 * (which cascades to their contacts, cases and opportunities) and recreates them,
 * so counts stay correct. It only touches accounts whose AccountNumber is in the
 * demo set below.
 *
 * All data below is fabricated for demonstration. No real customers.
 */

Set<String> demoNumbers = new Set<String>{
    'ACC-1001', 'ACC-1002', 'ACC-1003', 'ACC-1004', 'ACC-1005'
};

// --- Reset: delete existing demo accounts (cascades to children) --------------
List<Account> existing = [SELECT Id FROM Account WHERE AccountNumber IN :demoNumbers];
if (!existing.isEmpty()) {
    delete existing;
}

// --- Accounts ----------------------------------------------------------------
List<Account> demoAccounts = new List<Account>{
    new Account(Name = 'Acme Corporation',   AccountNumber = 'ACC-1001',
                Customer_Health__c = 'Healthy',  Segment__c = 'Enterprise',
                Lifetime_Value__c = 250000, Renewal_Date__c = Date.today().addDays(180),
                Industry = 'Manufacturing'),
    new Account(Name = 'Globex Corporation', AccountNumber = 'ACC-1002',
                Customer_Health__c = 'Critical', Segment__c = 'Mid-Market',
                Lifetime_Value__c = 90000,  Renewal_Date__c = Date.today().addDays(20),
                Industry = 'Technology'),
    new Account(Name = 'Initech',            AccountNumber = 'ACC-1003',
                Customer_Health__c = 'At Risk', Segment__c = 'SMB',
                Lifetime_Value__c = 40000,  Renewal_Date__c = null,
                Industry = 'Finance'),
    new Account(Name = 'Umbrella Corp',      AccountNumber = 'ACC-1004',
                Customer_Health__c = 'Healthy', Segment__c = 'Mid-Market',
                Lifetime_Value__c = 120000, Renewal_Date__c = Date.today().addDays(30),
                Industry = 'Healthcare'),
    new Account(Name = 'Stark Industries',   AccountNumber = 'ACC-1005',
                Customer_Health__c = 'Healthy', Segment__c = 'Enterprise',
                Lifetime_Value__c = 500000, Renewal_Date__c = Date.today().addDays(-10),
                Industry = 'Energy')
};
insert demoAccounts;

Map<String, Id> idByNumber = new Map<String, Id>();
for (Account a : demoAccounts) {
    idByNumber.put(a.AccountNumber, a.Id);
}

// --- Contacts ----------------------------------------------------------------
insert new List<Contact>{
    new Contact(FirstName = 'Jane',  LastName = 'Buyer',   Title = 'Head of IT',
                Email = 'jane.buyer@acme.example.com',    Phone = '555-0100',
                AccountId = idByNumber.get('ACC-1001')),
    new Contact(FirstName = 'Raj',   LastName = 'Menon',   Title = 'VP Operations',
                Email = 'raj.menon@globex.example.com',   Phone = '555-0102',
                AccountId = idByNumber.get('ACC-1002')),
    new Contact(FirstName = 'Dana',  LastName = 'Scott',   Title = 'Office Manager',
                Email = 'dana.scott@initech.example.com', Phone = '555-0103',
                AccountId = idByNumber.get('ACC-1003')),
    new Contact(FirstName = 'Alice', LastName = 'Wong',    Title = 'Procurement Lead',
                Email = 'alice.wong@umbrella.example.com',Phone = '555-0104',
                AccountId = idByNumber.get('ACC-1004')),
    new Contact(FirstName = 'Tony',  LastName = 'Park',    Title = 'CTO',
                Email = 'tony.park@stark.example.com',    Phone = '555-0105',
                AccountId = idByNumber.get('ACC-1005'))
};

// --- Open cases --------------------------------------------------------------
insert new List<Case>{
    new Case(AccountId = idByNumber.get('ACC-1001'), Subject = 'How do I add a user?',
             Status = 'New', Priority = 'Low'),
    new Case(AccountId = idByNumber.get('ACC-1002'), Subject = 'Production outage',
             Status = 'Working', Priority = 'High'),
    new Case(AccountId = idByNumber.get('ACC-1002'), Subject = 'Invoice discrepancy',
             Status = 'New', Priority = 'Medium'),
    new Case(AccountId = idByNumber.get('ACC-1004'), Subject = 'Feature request follow-up',
             Status = 'New', Priority = 'Low')
};

// --- Open opportunities ------------------------------------------------------
insert new List<Opportunity>{
    new Opportunity(AccountId = idByNumber.get('ACC-1001'), Name = 'Acme Platform Expansion',
                    StageName = 'Proposal/Price Quote', Amount = 75000,
                    CloseDate = Date.today().addDays(45)),
    new Opportunity(AccountId = idByNumber.get('ACC-1002'), Name = 'Globex Renewal (at risk)',
                    StageName = 'Negotiation/Review', Amount = 90000,
                    CloseDate = Date.today().addDays(15)),
    new Opportunity(AccountId = idByNumber.get('ACC-1005'), Name = 'Stark Add-on Modules',
                    StageName = 'Qualification', Amount = 150000,
                    CloseDate = Date.today().addDays(90))
};

System.debug('Customer 360 seed complete — accounts: ' + demoAccounts.size()
    + ' (ACC-1001..ACC-1005), with contacts, open cases and open opportunities.');
