package com.maxsimkasky.laststreetlight.billing;

import com.maxsimkasky.laststreetlight.billing.PlayStoreBilling.Flow;

/** Pure state tests. No Android lifecycle or store connection required. */
public final class BillingFlowCheck {
    public static void main(String[] args) {
        Flow flow = new Flow();
        String small = "tls_supply_drop_small";
        String large = "tls_supply_drop_large";
        assert !flow.begin(null, 0);
        assert flow.begin(small, 1);
        assert !flow.begin(small, 2);
        assert !flow.begin(large, 3);
        assert flow.end().equals(small);
        assert flow.begin(large, 4);
        assert flow.begin(small, 4 + Flow.TIMEOUT_MS);
        assert !Flow.valid(null, small, 1, true);
        assert !Flow.valid(" ", small, 1, true);
        assert !Flow.valid("receipt", null, 1, true);
        assert !Flow.valid("receipt", large, 1, false);
        assert !Flow.valid("receipt", large, 0, true);
        assert Flow.valid("receipt", small, 1, true);
        assert Flow.known("tls_supporter_lantern") && Flow.known("tls_remove_ad_prompts");
        assert Flow.consumable(small) && !Flow.consumable("tls_supporter_lantern");
        System.out.println("PASS billing flow + purchase eligibility");
    }
}
