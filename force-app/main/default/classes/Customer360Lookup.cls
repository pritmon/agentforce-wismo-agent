/**
 * Customer360Lookup
 * -----------------------------------------------------------------------------
 * Thin @AuraEnabled wrapper so a Lightning Web Component (LWC) can reuse the
 * EXACT same governed lookup that the Agentforce agent and the Screen Flow use.
 * All resolution, user-mode querying, and 360 assembly happen inside
 * GetCustomer360 — this class adds no new data access and makes no security
 * decisions of its own.
 */
public with sharing class Customer360Lookup {

    /**
     * LWC-friendly result. GetCustomer360.Response uses @InvocableVariable (for
     * Flow / Agent), which LWC cannot deserialize, so we expose an @AuraEnabled
     * copy here.
     */
    public class Result {
        @AuraEnabled public Boolean found;
        @AuraEnabled public Boolean needsDisambiguation;
        @AuraEnabled public String accountName;
        @AuraEnabled public String accountNumber;
        @AuraEnabled public String segment;
        @AuraEnabled public String accountOwner;
        @AuraEnabled public String healthStatus;
        @AuraEnabled public Decimal lifetimeValue;
        @AuraEnabled public Date renewalDate;
        @AuraEnabled public String primaryContactName;
        @AuraEnabled public String primaryContactEmail;
        @AuraEnabled public String primaryContactPhone;
        @AuraEnabled public String primaryContactTitle;
        @AuraEnabled public Integer openCaseCount;
        @AuraEnabled public String highestCasePriority;
        @AuraEnabled public String latestCaseSubject;
        @AuraEnabled public Integer openOpportunityCount;
        @AuraEnabled public Decimal openOpportunityAmount;
        @AuraEnabled public Date nextCloseDate;
        @AuraEnabled public String nextBestAction;
        @AuraEnabled public String message;
    }

    @AuraEnabled
    public static Result lookup(String customerSearch) {
        GetCustomer360.Request req = new GetCustomer360.Request();
        req.customerSearch = customerSearch;

        List<GetCustomer360.Response> responses =
            GetCustomer360.getCustomer360(new List<GetCustomer360.Request>{ req });

        Result r = new Result();
        if (!responses.isEmpty()) {
            GetCustomer360.Response resp = responses[0];
            r.found = resp.found;
            r.needsDisambiguation = resp.needsDisambiguation;
            r.accountName = resp.accountName;
            r.accountNumber = resp.accountNumber;
            r.segment = resp.segment;
            r.accountOwner = resp.accountOwner;
            r.healthStatus = resp.healthStatus;
            r.lifetimeValue = resp.lifetimeValue;
            r.renewalDate = resp.renewalDate;
            r.primaryContactName = resp.primaryContactName;
            r.primaryContactEmail = resp.primaryContactEmail;
            r.primaryContactPhone = resp.primaryContactPhone;
            r.primaryContactTitle = resp.primaryContactTitle;
            r.openCaseCount = resp.openCaseCount;
            r.highestCasePriority = resp.highestCasePriority;
            r.latestCaseSubject = resp.latestCaseSubject;
            r.openOpportunityCount = resp.openOpportunityCount;
            r.openOpportunityAmount = resp.openOpportunityAmount;
            r.nextCloseDate = resp.nextCloseDate;
            r.nextBestAction = resp.nextBestAction;
            r.message = resp.message;
        }
        return r;
    }
}
