package com.maxsimkasky.laststreetlight.ads;

import android.app.Activity;
import android.content.Context;
import android.net.ConnectivityManager;
import android.net.NetworkCapabilities;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.content.pm.ApplicationInfo;
import android.os.SystemClock;
import android.provider.Settings;

import com.google.ads.mediation.admob.AdMobAdapter;
import com.google.android.gms.ads.AdError;
import com.google.android.gms.ads.AdRequest;
import com.google.android.gms.ads.FullScreenContentCallback;
import com.google.android.gms.ads.LoadAdError;
import com.google.android.gms.ads.MobileAds;
import com.google.android.gms.ads.rewarded.RewardedAd;
import com.google.android.gms.ads.rewarded.RewardedAdLoadCallback;
import com.google.android.ump.ConsentInformation;
import com.google.android.ump.ConsentRequestParameters;
import com.google.android.ump.UserMessagingPlatform;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;

import java.util.Set;
import java.util.concurrent.atomic.AtomicReference;

public final class MapRewardAds extends GodotPlugin {
    private static final String PRIVACY_PREFS = "map_ad_privacy";
    private static final String PRIVACY_REQUIRED = "privacy_options_required";
    private static final String TEST_UNIT = "ca-app-pub-3940256099942544/5224354917";
    private static final SignalInfo COMPLETED =
            new SignalInfo("completed", String.class, Boolean.class);
    private static final SignalInfo PRIVACY_CHANGED = new SignalInfo("privacy_changed");

    private final AtomicReference<String> earnedReceipt = new AtomicReference<>();
    private volatile boolean privacyRequired;
    private volatile boolean destroyed;
    private final Handler ui = new Handler(Looper.getMainLooper());
    // Accessed on Android's UI thread.
    private Request pending;
    private boolean privacyFormOpen;
    private boolean consentUpdated;
    private boolean adsInitialized;

    static final class Request {
        static final long MIN_WATCH_MS = 1_000;
        static final long MAX_SESSION_MS = 180_000;
        final String receipt;
        final String unit;
        boolean showing;
        boolean earned;
        long shownAt = -1;
        boolean finished;

        void reward(long now) {
            if (finished || !showing || shownAt < 0 || now < shownAt) return;
            long elapsed = now - shownAt;
            if (elapsed >= MIN_WATCH_MS && elapsed <= MAX_SESSION_MS) earned = true;
        }

        boolean finish(boolean dismissed) {
            if (finished) return false;
            finished = true;
            return dismissed && showing && earned;
        }

        Request(String receipt, String unit) {
            this.receipt = receipt;
            this.unit = unit;
        }
    }

    public MapRewardAds(Godot godot) {
        super(godot);
        try {
            Activity activity = liveActivity();
            if (activity != null) {
                privacyRequired = activity.getSharedPreferences(PRIVACY_PREFS, Context.MODE_PRIVATE)
                        .getBoolean(PRIVACY_REQUIRED, false);
            }
        } catch (RuntimeException unavailable) {
            privacyRequired = false;
        }
    }

    private Activity liveActivity() {
        Activity activity = getActivity();
        return !destroyed && activity != null && !activity.isDestroyed() && !activity.isFinishing()
                ? activity : null;
    }

    @Override public void onMainDestroy() {
        destroyed = true;
        ui.removeCallbacksAndMessages(null);
        earnedReceipt.set(null);
        pending = null;
        privacyFormOpen = false;
        super.onMainDestroy();
    }

    // Consent, loading and display can complete after rotation or a cancelled request.
    private void step(Activity activity, Request request, Runnable action) {
        if (destroyed || pending != request) return;
        try {
            if (activity == null || liveActivity() != activity) {
                if (request != null) complete(request, false);
                else privacyFormOpen = false;
                return;
            }
            action.run();
        } catch (RuntimeException | LinkageError unavailable) {
            if (request != null) complete(request, false);
            else privacyFormOpen = false;
        }
    }

    @Override public String getPluginName() {
        return "MapRewardAds";
    }

    @Override public Set<SignalInfo> getPluginSignals() {
        return Set.of(COMPLETED, PRIVACY_CHANGED);
    }

    @UsedByGodot public boolean isOnline() {
        try {
            Activity activity = liveActivity();
            if (activity == null) return false;
            ConnectivityManager manager =
                    (ConnectivityManager) activity.getSystemService(Context.CONNECTIVITY_SERVICE);
            if (manager == null || manager.getActiveNetwork() == null) return false;
            NetworkCapabilities capabilities = manager.getNetworkCapabilities(manager.getActiveNetwork());
            return capabilities != null
                    && capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                    && capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED);
        } catch (RuntimeException unavailable) {
            return false;
        }
    }

    @UsedByGodot public long elapsedMillis() {
        return SystemClock.elapsedRealtime();
    }

    @UsedByGodot public int bootCount() {
        try {
            Activity activity = liveActivity();
            return activity == null ? -1 :
                    Settings.Global.getInt(activity.getContentResolver(), Settings.Global.BOOT_COUNT, -1);
        } catch (RuntimeException unavailable) {
            return -1;
        }
    }

    @UsedByGodot public boolean privacyOptionsRequired() {
        return privacyRequired;
    }

    /** Contract UMP alias used by the map bonus panel. */
    @UsedByGodot public boolean isPrivacyOptionsRequired() {
        return privacyRequired;
    }

    /** Contract name; test mode is derived from the Google demo unit ID. */
    @UsedByGodot public void showRewarded(String receipt, String unitId) {
        requestReward(receipt, unitId, TEST_UNIT.equals(unitId));
    }

    @UsedByGodot public void requestReward(String receipt, String unit, boolean testMode) {
        if (destroyed || receipt == null || !receipt.matches("[0-9a-f]{32}")) return;
        ui.post(() -> {
            if (destroyed) return;
            if (pending != null && pending.receipt.equals(receipt)) return;
            if (pending != null || privacyFormOpen || !isOnline() || unit == null
                    || !unit.matches("ca-app-pub-[0-9]{16}/[0-9]{10}") || testMode != TEST_UNIT.equals(unit)) {
                emitSignal(COMPLETED, receipt, false);
                return;
            }
            Request request = new Request(receipt, unit);
            pending = request;
            earnedReceipt.set(null);
            ui.postDelayed(() -> complete(request, false), Request.MAX_SESSION_MS);
            Activity activity = liveActivity();
            step(activity, request, () -> {
                ApplicationInfo info = activity.getApplicationInfo();
                if (testMode && (info == null || (info.flags & ApplicationInfo.FLAG_DEBUGGABLE) == 0)) {
                    complete(request, false);
                    return;
                }
                ConsentInformation consent = UserMessagingPlatform.getConsentInformation(activity);
                if (consentUpdated) {
                    startAd(activity, request, consent);
                    return;
                }
                consent.requestConsentInfoUpdate(
                        activity, new ConsentRequestParameters.Builder().build(),
                        () -> step(activity, request, () -> {
                            updatePrivacy(activity, consent);
                            UserMessagingPlatform.loadAndShowConsentFormIfRequired(activity, error ->
                                    step(activity, request, () -> {
                                        updatePrivacy(activity, consent);
                                        consentUpdated = error == null;
                                        startAd(activity, request, consent);
                                    }));
                        }),
                        error -> step(activity, request, () -> {
                            updatePrivacy(activity, consent);
                            startAd(activity, request, consent);
                        }));
            });
        });
    }

    private void startAd(Activity activity, Request request, ConsentInformation consent) {
        if (pending != request) return;
        if (!consent.canRequestAds() || !isOnline()) {
            complete(request, false);
            return;
        }
        if (adsInitialized) {
            loadAd(activity, request);
        } else {
            MobileAds.initialize(activity, status -> ui.post(() -> step(activity, request, () -> {
                adsInitialized = status != null;
                if (adsInitialized) loadAd(activity, request);
                else complete(request, false);
            })));
        }
    }

    private void loadAd(Activity activity, Request request) {
        if (pending != request) return;
        if (!isOnline()) {
            complete(request, false);
            return;
        }
        Bundle extras = new Bundle();
        extras.putString("npa", "1");
        AdRequest adRequest = new AdRequest.Builder()
                .addNetworkExtrasBundle(AdMobAdapter.class, extras).build();
        RewardedAd.load(activity, request.unit, adRequest, new RewardedAdLoadCallback() {
            @Override public void onAdLoaded(RewardedAd ad) {
                step(activity, request, () -> {
                    if (request.showing) return;
                    if (ad == null || !isOnline() || !activity.hasWindowFocus()) {
                        complete(request, false);
                        return;
                    }
                    ad.setFullScreenContentCallback(new FullScreenContentCallback() {
                        @Override public void onAdShowedFullScreenContent() {
                            if (pending == request && request.shownAt < 0) {
                                request.shownAt = SystemClock.elapsedRealtime();
                            }
                        }
                        @Override public void onAdFailedToShowFullScreenContent(AdError error) {
                            complete(request, false);
                        }
                        @Override public void onAdDismissedFullScreenContent() {
                            step(activity, request, () -> complete(request, true));
                        }
                    });
                    request.showing = true;
                    ad.show(activity, reward -> step(activity, request, () -> {
                        if (reward != null && reward.getAmount() > 0) {
                            request.reward(SystemClock.elapsedRealtime());
                        }
                    }));
                });
            }

            @Override public void onAdFailedToLoad(LoadAdError error) {
                complete(request, false);
            }
        });
    }

    @UsedByGodot public void cancelUnshown(String receipt) {
        if (destroyed || receipt == null) return;
        ui.post(() -> {
            if (pending != null && pending.receipt.equals(receipt) && !pending.showing) {
                complete(pending, false);
            }
        });
    }

    private void complete(Request request, boolean dismissed) {
        if (destroyed || request == null || pending != request) return;
        pending = null;
        boolean earned = request.finish(dismissed);
        if (earned) earnedReceipt.set(request.receipt);
        emitSignal(COMPLETED, request.receipt, earned);
    }

    @UsedByGodot public boolean takeEarnedReward(String receipt) {
        String current = earnedReceipt.get();
        return current != null && current.equals(receipt) && earnedReceipt.compareAndSet(current, null);
    }

    /** Contract name used by MapBonuses.open_privacy_options(). */
    @UsedByGodot public void showPrivacyOptionsForm() {
        showPrivacyOptions();
    }

    @UsedByGodot public void showPrivacyOptions() {
        if (destroyed) return;
        ui.post(() -> {
            if (!privacyRequired || pending != null || privacyFormOpen || !isOnline()) return;
            Activity activity = liveActivity();
            step(activity, null, () -> {
                privacyFormOpen = true;
                ConsentInformation consent = UserMessagingPlatform.getConsentInformation(activity);
                if (consentUpdated) {
                    openPrivacyForm(activity, consent);
                    return;
                }
                consent.requestConsentInfoUpdate(
                        activity, new ConsentRequestParameters.Builder().build(),
                        () -> step(activity, null, () -> {
                            updatePrivacy(activity, consent);
                            consentUpdated = true;
                            if (privacyRequired) openPrivacyForm(activity, consent);
                            else privacyFormOpen = false;
                        }),
                        error -> privacyFormOpen = false);
            });
        });
    }

    private void openPrivacyForm(Activity activity, ConsentInformation consent) {
        UserMessagingPlatform.showPrivacyOptionsForm(activity, error -> step(activity, null, () -> {
            privacyFormOpen = false;
            updatePrivacy(activity, consent);
        }));
    }

    private void updatePrivacy(Activity activity, ConsentInformation consent) {
        ConsentInformation.PrivacyOptionsRequirementStatus status =
                consent.getPrivacyOptionsRequirementStatus();
        if (status == ConsentInformation.PrivacyOptionsRequirementStatus.UNKNOWN) return;
        privacyRequired = status == ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED;
        activity.getSharedPreferences(PRIVACY_PREFS, Context.MODE_PRIVATE)
                .edit().putBoolean(PRIVACY_REQUIRED, privacyRequired).apply();
        emitSignal(PRIVACY_CHANGED);
    }
}
