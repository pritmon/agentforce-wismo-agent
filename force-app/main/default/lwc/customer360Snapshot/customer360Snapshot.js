import { LightningElement } from 'lwc';
import lookup from '@salesforce/apex/Customer360Lookup.lookup';

/**
 * Customer 360 Snapshot
 * A rep-facing UI for the same governed lookup the Agentforce agent uses.
 * All resolution and user-mode querying happen server-side in Apex — this
 * component only collects the search term and renders the returned snapshot.
 */
export default class Customer360Snapshot extends LightningElement {
    searchTerm = '';
    result;
    error;
    loading = false;

    handleSearchChange(event) {
        this.searchTerm = event.target.value;
    }

    handleKeyUp(event) {
        if (event.key === 'Enter') {
            this.handleLookup();
        }
    }

    async handleLookup() {
        this.error = undefined;
        this.result = undefined;
        this.loading = true;
        try {
            this.result = await lookup({ customerSearch: this.searchTerm });
        } catch (e) {
            this.error =
                e && e.body && e.body.message
                    ? e.body.message
                    : 'Something went wrong loading the customer 360. Please try again.';
        } finally {
            this.loading = false;
        }
    }

    get showSnapshot() {
        return this.result != null && this.result.found === true;
    }

    get showMessageOnly() {
        return this.result != null && this.result.found !== true;
    }

    get healthLabel() {
        return this.result && this.result.healthStatus
            ? this.result.healthStatus
            : 'Unknown';
    }

    get healthBadgeClass() {
        const base = 'slds-badge health-badge ';
        const status = this.result && this.result.healthStatus;
        if (status === 'Critical') {
            return base + 'health-critical';
        }
        if (status === 'At Risk') {
            return base + 'health-atrisk';
        }
        if (status === 'Healthy') {
            return base + 'health-healthy';
        }
        return base;
    }

    get lifetimeValueDisplay() {
        if (!this.result || this.result.lifetimeValue == null) {
            return undefined;
        }
        return this.formatCurrency(this.result.lifetimeValue);
    }

    get openOppAmountDisplay() {
        if (
            !this.result ||
            !this.result.openOpportunityCount ||
            this.result.openOpportunityAmount == null
        ) {
            return undefined;
        }
        return this.formatCurrency(this.result.openOpportunityAmount);
    }

    formatCurrency(value) {
        try {
            return new Intl.NumberFormat(undefined, {
                style: 'currency',
                currency: 'USD',
                maximumFractionDigits: 0
            }).format(value);
        } catch (e) {
            return '$' + value;
        }
    }
}
