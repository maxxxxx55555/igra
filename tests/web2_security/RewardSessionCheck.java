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
        System.out.println("PASS single-use reward session + watch window");
    }
}
