/**
 * GetCustomer360
 * -----------------------------------------------------------------------------
 * Invocable action for the Agentforce "Customer 360 Service Concierge" agent.
 *
 * Given a single search term (account name, account number, or a contact email),
 * it resolves ONE customer account and returns a governed, read-only 360 snapshot
 * unified across clouds:
 *   - Account: health, lifetime value, segment, renewal date, owner
 *   - Primary contact
 *   - Open cases (count, highest priority, latest subject)      [Service]
 *   - Open opportunities (count, value, next close date)        [Sales]
 *   - A deterministic, advisory "next best action"
 *
 * Design notes
 *  - `with sharing` + `WITH USER_MODE` so every query runs under the running
 *    agent user's own object/field/record permissions (the read-only
 *    Customer360_Agent_Access permission set), never in system context.
 *  - Bulk-safe: at most a handful of SOQL queries regardless of batch size, and
 *    one aggregate Account query with child sub-queries.
 *  - No DML, no callouts. The next best action is advisory only — it is never
 *    executed and never promises a customer outcome.
 *  - When a term matches MORE than one account, it does not guess: it returns a
 *    disambiguation message listing the candidates so the rep can refine.
 */
public with sharing class GetCustomer360 {

    @TestVisible
    private static final String NOT_FOUND_MESSAGE =
        'No customer account matched that search. Try the exact account name, the ' +
        'account number, or a contact email that is on the account.';

    @TestVisible
    private static final String MISSING_INPUT_MESSAGE =
        'Please tell me which customer to look up — an account name, an account ' +
        'number, or a contact email.';

    // -------------------------------------------------------------------------
    // Invocable entry point
    // -------------------------------------------------------------------------
    @InvocableMethod(
        label='Get Customer 360'
        description='Resolves one customer account from a name, account number, or contact email and returns a read-only 360 snapshot (health, value, open cases, open opportunities, renewal) plus an advisory next best action. Returns a disambiguation prompt when more than one account matches.'
        category='Customer 360')
    public static List<Response> getCustomer360(List<Request> requests) {
        List<Response> responses = new List<Response>();
        if (requests == null || requests.isEmpty()) {
            return responses;
        }

        // --- Pass 1: normalize + classify each term ---------------------------
        List<String> terms = new List<String>();
        List<Boolean> valid = new List<Boolean>();
        Set<String> emailTerms = new Set<String>();
        Set<String> nameOrNumberTerms = new Set<String>();

        for (Request req : requests) {
            String term = (req == null) ? null : safeTrim(req.customerSearch);
            Boolean ok = String.isNotBlank(term);
            terms.add(term);
            valid.add(ok);
            if (ok) {
                if (term.contains('@')) {
                    emailTerms.add(term.toLowerCase());
                } else {
                    nameOrNumberTerms.add(term.toLowerCase());
                }
            }
        }

        // --- Resolve terms -> candidate Account Ids (bulk, user-mode) --------
        Map<String, Set<Id>> emailToAccounts = new Map<String, Set<Id>>();
        if (!emailTerms.isEmpty()) {
            for (Contact c : [
                SELECT AccountId, Email
                FROM Contact
                WHERE Email IN :emailTerms AND AccountId != null
                WITH USER_MODE
            ]) {
                addTo(emailToAccounts, c.Email.toLowerCase(), c.AccountId);
            }
        }

        Map<String, Set<Id>> nameToAccounts = new Map<String, Set<Id>>();
        Map<String, Set<Id>> numberToAccounts = new Map<String, Set<Id>>();
        if (!nameOrNumberTerms.isEmpty()) {
            for (Account a : [
                SELECT Id, Name, AccountNumber
                FROM Account
                WHERE Name IN :nameOrNumberTerms OR AccountNumber IN :nameOrNumberTerms
                WITH USER_MODE
            ]) {
                if (a.Name != null) {
                    addTo(nameToAccounts, a.Name.toLowerCase(), a.Id);
                }
                if (a.AccountNumber != null) {
                    addTo(numberToAccounts, a.AccountNumber.toLowerCase(), a.Id);
                }
            }
        }

        // Per-request candidate sets + one collected set for the detail query.
        List<Set<Id>> perRequestCandidates = new List<Set<Id>>();
        Set<Id> allCandidateIds = new Set<Id>();
        for (Integer i = 0; i < requests.size(); i++) {
            Set<Id> cand = new Set<Id>();
            if (valid[i]) {
                String key = terms[i].toLowerCase();
                if (terms[i].contains('@')) {
                    if (emailToAccounts.containsKey(key)) {
                        cand.addAll(emailToAccounts.get(key));
                    }
                } else {
                    if (nameToAccounts.containsKey(key)) {
                        cand.addAll(nameToAccounts.get(key));
                    }
                    if (numberToAccounts.containsKey(key)) {
                        cand.addAll(numberToAccounts.get(key));
                    }
                }
            }
            perRequestCandidates.add(cand);
            allCandidateIds.addAll(cand);
        }

        // --- One aggregate detail query for every candidate account ----------
        Map<Id, Account> accountsById = new Map<Id, Account>();
        if (!allCandidateIds.isEmpty()) {
            accountsById = new Map<Id, Account>([
                SELECT Id, Name, AccountNumber, Type, Industry,
                       Customer_Health__c, Lifetime_Value__c, Renewal_Date__c, Segment__c,
                       Owner.Name,
                       (SELECT Id, Subject, Status, Priority, CreatedDate
                          FROM Cases
                          WHERE IsClosed = false
                          ORDER BY CreatedDate DESC),
                       (SELECT Id, Name, Amount, StageName, CloseDate
                          FROM Opportunities
                          WHERE IsClosed = false
                          ORDER BY CloseDate ASC NULLS LAST),
                       (SELECT Id, Name, Email, Phone, Title
                          FROM Contacts
                          ORDER BY CreatedDate ASC)
                FROM Account
                WHERE Id IN :allCandidateIds
                WITH USER_MODE
            ]);
        }

        // --- Build one response per request ----------------------------------
        for (Integer i = 0; i < requests.size(); i++) {
            Response res = new Response();

            if (!valid[i]) {
                res.found = false;
                res.message = MISSING_INPUT_MESSAGE;
                responses.add(res);
                continue;
            }

            Set<Id> cand = perRequestCandidates[i];
            if (cand.isEmpty()) {
                res.found = false;
                res.message = NOT_FOUND_MESSAGE;
                responses.add(res);
                continue;
            }

            if (cand.size() > 1) {
                res.found = false;
                res.needsDisambiguation = true;
                res.message = buildDisambiguationMessage(cand, accountsById);
                responses.add(res);
                continue;
            }

            Account a = accountsById.get(new List<Id>(cand)[0]);
            if (a == null) {
                // Candidate was resolved but no longer readable in the detail query.
                res.found = false;
                res.message = NOT_FOUND_MESSAGE;
                responses.add(res);
                continue;
            }

            populateSnapshot(res, a);
            responses.add(res);
        }

        return responses;
    }

    // -------------------------------------------------------------------------
    // Snapshot assembly
    // -------------------------------------------------------------------------
    private static void populateSnapshot(Response res, Account a) {
        res.found = true;
        res.accountName = a.Name;
        res.accountNumber = a.AccountNumber;
        res.segment = a.Segment__c;
        res.industry = a.Industry;
        res.accountType = a.Type;
        res.accountOwner = (a.Owner != null) ? a.Owner.Name : null;
        res.healthStatus = a.Customer_Health__c;
        res.lifetimeValue = a.Lifetime_Value__c;
        res.renewalDate = a.Renewal_Date__c;

        // Primary contact = earliest-created contact on the account.
        if (a.Contacts != null && !a.Contacts.isEmpty()) {
            Contact pc = a.Contacts[0];
            res.primaryContactName = pc.Name;
            res.primaryContactEmail = pc.Email;
            res.primaryContactPhone = pc.Phone;
            res.primaryContactTitle = pc.Title;
        }

        // Open cases (Service Cloud dimension).
        List<Case> cases = (a.Cases == null) ? new List<Case>() : a.Cases;
        res.openCaseCount = cases.size();
        Integer topRank = 0;
        String topPriority = null;
        String latestSubject = null;
        for (Case c : cases) {
            if (latestSubject == null) {
                latestSubject = c.Subject; // first row = most recently created
            }
            Integer rank = priorityRank(c.Priority);
            if (rank > topRank) {
                topRank = rank;
                topPriority = c.Priority;
            }
        }
        res.highestCasePriority = topPriority;
        res.latestCaseSubject = latestSubject;

        // Open opportunities (Sales Cloud dimension).
        List<Opportunity> opps = (a.Opportunities == null) ? new List<Opportunity>() : a.Opportunities;
        res.openOpportunityCount = opps.size();
        Decimal openAmount = 0;
        Date nextClose = null;
        for (Opportunity o : opps) {
            if (o.Amount != null) {
                openAmount += o.Amount;
            }
            if (o.CloseDate != null && (nextClose == null || o.CloseDate < nextClose)) {
                nextClose = o.CloseDate;
            }
        }
        res.openOpportunityAmount = openAmount;
        res.nextCloseDate = nextClose;

        res.nextBestAction = determineNextBestAction(a, topPriority, cases.size());
        res.message = buildSnapshotMessage(res);
    }

    /**
     * Deterministic, advisory next best action. Priority order matters: the most
     * urgent retention / service signal wins. This never promises a customer
     * outcome and is never executed automatically.
     */
    @TestVisible
    private static String determineNextBestAction(Account a, String topCasePriority, Integer openCaseCount) {
        Boolean critical = 'Critical'.equalsIgnoreCase(a.Customer_Health__c);
        Boolean atRisk   = 'At Risk'.equalsIgnoreCase(a.Customer_Health__c);
        Boolean highCase = 'High'.equalsIgnoreCase(topCasePriority);
        Date today = Date.today();
        Boolean renewalPast = a.Renewal_Date__c != null && a.Renewal_Date__c < today;
        Boolean renewalSoon = a.Renewal_Date__c != null
            && a.Renewal_Date__c >= today
            && a.Renewal_Date__c <= today.addDays(60);

        if (critical) {
            return 'Account health is Critical — involve the account team and schedule a retention call before the next renewal.';
        }
        if (renewalPast) {
            return 'Renewal date has already passed (' + a.Renewal_Date__c.format()
                + ') — confirm the renewal status urgently.';
        }
        if (highCase) {
            return 'Resolve the High-priority open case promptly, then confirm the customer is satisfied.';
        }
        if (renewalSoon) {
            return 'Renewal is due on ' + a.Renewal_Date__c.format()
                + ' — start the renewal conversation now.';
        }
        if (openCaseCount > 0) {
            return 'Follow up on the ' + openCaseCount + ' open case(s) and keep the customer updated.';
        }
        if (atRisk) {
            return 'Account is At Risk — make a proactive check-in call this week.';
        }
        return 'Account is healthy — no immediate action needed.';
    }

    /**
     * A concise, rep-ready 360 summary the agent can read back verbatim.
     */
    @TestVisible
    private static String buildSnapshotMessage(Response res) {
        String nl = '\n';
        String m = 'Customer 360 — ' + res.accountName;
        if (String.isNotBlank(res.accountNumber)) {
            m += ' (' + res.accountNumber + ')';
        }
        m += nl;

        m += 'Health: ' + def(res.healthStatus, 'Unknown');
        if (res.lifetimeValue != null) {
            m += '  |  Lifetime value: $' + res.lifetimeValue.format();
        }
        if (String.isNotBlank(res.segment)) {
            m += '  |  Segment: ' + res.segment;
        }
        m += nl;

        if (String.isNotBlank(res.primaryContactName)) {
            m += 'Primary contact: ' + res.primaryContactName;
            if (String.isNotBlank(res.primaryContactEmail)) {
                m += ' <' + res.primaryContactEmail + '>';
            }
            m += nl;
        }

        m += 'Open cases: ' + res.openCaseCount;
        if (res.openCaseCount > 0 && String.isNotBlank(res.highestCasePriority)) {
            m += ' (highest priority: ' + res.highestCasePriority
                + '; latest: "' + res.latestCaseSubject + '")';
        }
        m += nl;

        m += 'Open opportunities: ' + res.openOpportunityCount;
        if (res.openOpportunityCount > 0) {
            Decimal amt = (res.openOpportunityAmount == null) ? 0 : res.openOpportunityAmount;
            m += ' worth $' + amt.format();
            if (res.nextCloseDate != null) {
                m += ', next close ' + res.nextCloseDate.format();
            }
        }
        m += nl;

        if (res.renewalDate != null) {
            m += 'Renewal date: ' + res.renewalDate.format() + nl;
        }

        m += 'Suggested next step: ' + res.nextBestAction;
        return m;
    }

    /**
     * When several accounts match a term, list them so the rep can refine the
     * search rather than having the agent pick one arbitrarily.
     */
    @TestVisible
    private static String buildDisambiguationMessage(Set<Id> candidateIds, Map<Id, Account> accountsById) {
        List<String> lines = new List<String>();
        Integer shown = 0;
        for (Id cid : candidateIds) {
            if (shown >= 5) {
                break;
            }
            Account a = accountsById.get(cid);
            if (a == null) {
                continue;
            }
            String line = '• ' + a.Name;
            if (String.isNotBlank(a.AccountNumber)) {
                line += ' (' + a.AccountNumber + ')';
            }
            lines.add(line);
            shown++;
        }
        String msg = 'More than one account matches that search. Which one do you mean?\n'
            + String.join(lines, '\n')
            + '\nPlease re-run the lookup using the exact account name or account number.';
        return msg;
    }

    // -------------------------------------------------------------------------
    // Helpers
    // -------------------------------------------------------------------------
    private static String safeTrim(String value) {
        return (value == null) ? null : value.trim();
    }

    private static void addTo(Map<String, Set<Id>> target, String key, Id value) {
        if (!target.containsKey(key)) {
            target.put(key, new Set<Id>());
        }
        target.get(key).add(value);
    }

    private static Integer priorityRank(String priority) {
        if ('High'.equalsIgnoreCase(priority)) { return 3; }
        if ('Medium'.equalsIgnoreCase(priority)) { return 2; }
        if ('Low'.equalsIgnoreCase(priority)) { return 1; }
        return 0;
    }

    private static String def(String value, String fallback) {
        return String.isBlank(value) ? fallback : value;
    }

    // -------------------------------------------------------------------------
    // Invocable input / output
    // -------------------------------------------------------------------------
    public class Request {
        @InvocableVariable(
            label='Customer Search'
            description='Account name, account number, or a contact email that identifies the customer to look up.'
            required=true)
        public String customerSearch;
    }

    public class Response {
        @InvocableVariable(label='Found' description='True when exactly one account matched and a snapshot was returned.')
        public Boolean found = false;

        @InvocableVariable(label='Needs Disambiguation' description='True when more than one account matched; the message lists the candidates.')
        public Boolean needsDisambiguation = false;

        @InvocableVariable(label='Account Name' description='Matched account name, when found.')
        public String accountName;

        @InvocableVariable(label='Account Number' description='Matched account number, when found.')
        public String accountNumber;

        @InvocableVariable(label='Segment' description='Account commercial segment, when found.')
        public String segment;

        @InvocableVariable(label='Industry' description='Account industry, when found.')
        public String industry;

        @InvocableVariable(label='Account Type' description='Account type, when found.')
        public String accountType;

        @InvocableVariable(label='Account Owner' description='Name of the account owner, when found.')
        public String accountOwner;

        @InvocableVariable(label='Health Status' description='Customer health (Healthy / At Risk / Critical), when found.')
        public String healthStatus;

        @InvocableVariable(label='Lifetime Value' description='Customer lifetime value, when found.')
        public Decimal lifetimeValue;

        @InvocableVariable(label='Renewal Date' description='Next renewal date, when found.')
        public Date renewalDate;

        @InvocableVariable(label='Primary Contact Name' description='Primary contact name, when found.')
        public String primaryContactName;

        @InvocableVariable(label='Primary Contact Email' description='Primary contact email, when found.')
        public String primaryContactEmail;

        @InvocableVariable(label='Primary Contact Phone' description='Primary contact phone, when found.')
        public String primaryContactPhone;

        @InvocableVariable(label='Primary Contact Title' description='Primary contact title, when found.')
        public String primaryContactTitle;

        @InvocableVariable(label='Open Case Count' description='Number of open cases on the account.')
        public Integer openCaseCount = 0;

        @InvocableVariable(label='Highest Case Priority' description='Highest priority among open cases, when any.')
        public String highestCasePriority;

        @InvocableVariable(label='Latest Case Subject' description='Subject of the most recently created open case, when any.')
        public String latestCaseSubject;

        @InvocableVariable(label='Open Opportunity Count' description='Number of open opportunities on the account.')
        public Integer openOpportunityCount = 0;

        @InvocableVariable(label='Open Opportunity Amount' description='Total value of open opportunities.')
        public Decimal openOpportunityAmount;

        @InvocableVariable(label='Next Close Date' description='Earliest close date among open opportunities, when any.')
        public Date nextCloseDate;

        @InvocableVariable(label='Next Best Action' description='Advisory recommended next step. Never executed automatically.')
        public String nextBestAction;

        @InvocableVariable(label='Message' description='A ready-to-read 360 summary for the agent to relay.')
        public String message;
    }
}
