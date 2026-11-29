import { LightningElement } from 'lwc';
import lookup from '@salesforce/apex/WismoOrderLookup.lookup';

/**
 * WISMO Order Tracker
 * A self-service UI for the same secure lookup the Agentforce agent uses.
 * All verification (order + email must match, no data leak) happens server-side
 * in Apex — this component only collects input and renders the safe result.
 */
export default class WismoOrderTracker extends LightningElement {
    orderNumber = '';
    email = '';
    result;
    error;
    loading = false;

    handleOrderChange(event) {
        this.orderNumber = event.target.value;
    }

    handleEmailChange(event) {
        this.email = event.target.value;
    }

    async handleLookup() {
        this.error = undefined;
        this.result = undefined;
        this.loading = true;
        try {
            this.result = await lookup({
                orderNumber: this.orderNumber,
                customerEmail: this.email
            });
        } catch (e) {
            this.error =
                e && e.body && e.body.message
                    ? e.body.message
                    : 'Something went wrong looking up your order. Please try again.';
        } finally {
            this.loading = false;
        }
    }

    get hasResult() {
        return this.result != null;
    }

    get isBusy() {
        return this.loading;
    }
}
