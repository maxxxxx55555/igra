package com.maxsimkasky.laststreetlight.ads;

import com.maxsimkasky.laststreetlight.ads.MapRewardAds.Request;

/** Time is synthetic; the state is the production session, without a live ad. */
public final class RewardSessionCheck {
    public static void main(String[] args) {
        Request session = new Request("session", "unit");
        session.reward(1000);
        assert !session.earned;
        session.showing = true;
        session.shownAt = 1000;
        session.reward(999);
        session.reward(1000 + Request.MIN_WATCH_MS - 1);
        assert !session.earned;
        session.reward(1000 + Request.MIN_WATCH_MS);
        assert session.finish(true);
        assert !session.finish(true);
        Request cancelled = new Request("cancelled", "unit");
        cancelled.showing = true;
        cancelled.shownAt = 0;
        assert !cancelled.finish(false);
        cancelled.reward(2000);
        assert !cancelled.earned && !cancelled.finish(true);
        Request preload = new Request(null, "unit");
        preload.showing = true;
        preload.shownAt = 0;
        preload.reward(2_000);
        assert !preload.earned && !preload.finish(true);
        Request reversed = new Request("delayed", "unit");
        reversed.showing = true;
        reversed.shownAt = 0;
        reversed.dismissedAt = 2_000;
        reversed.reward(2_100);
        assert reversed.finish(true) && !reversed.finish(true);
        Request early = new Request("early", "unit");
        early.showing = true;
        early.shownAt = 0;
        early.dismissedAt = 900;
        early.reward(1_100);
        assert !early.finish(true); // callback latency is not watch time
        Request stale = new Request("stale", "unit");
        stale.showing = true;
        stale.shownAt = 0;
        stale.dismissedAt = 2_000;
        stale.reward(2_001 + Request.CALLBACK_GRACE_MS);
        assert !stale.finish(true);
        MapRewardAds.Backoff retry = new MapRewardAds.Backoff();
        assert retry.nextDelay() == 5_000;
        assert retry.nextDelay() == 15_000;
        assert retry.nextDelay() == 45_000;
        assert retry.nextDelay() == 45_000;
        assert retry.nextDelay() == 0;
        retry.reset();
        assert retry.nextDelay() == 5_000;
        System.out.println("PASS single-use reward session + callback order + preload backoff");
    }
}
