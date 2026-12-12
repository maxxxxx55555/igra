package com.maxsimkasky.laststreetlight.ads;

import android.app.Activity;
import android.content.Context;
import android.net.ConnectivityManager;
import android.net.NetworkCapabilities;
import android.os.Bundle;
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
    // Accessed on Android's UI thread.
    private Request pending;
    private boolean privacyFormOpen;
    private boolean consentUpdated;
    private boolean adsInitialized;

    private static final class Request {
        final String receipt;
        final String unit;
        boolean showing;
        boolean earned;

        Request(String receipt, String unit) {
            this.receipt = receipt;
            this.unit = unit;
        }
    }

    public MapRewardAds(Godot godot) {
        super(godot);
        Activity activity = getActivity();
        if (activity != null) {
            privacyRequired = activity.getSharedPreferences(PRIVACY_PREFS, Context.MODE_PRIVATE)
                    .getBoolean(PRIVACY_REQUIRED, false);
        }
    }

    @Override public String getPluginName() {
        return "MapRewardAds";
    }

    @Override public Set<SignalInfo> getPluginSignals() {
        return Set.of(COMPLETED, PRIVACY_CHANGED);
    }

    @UsedByGodot public boolean isOnline() {
        Activity activity = getActivity();
        if (activity == null) return false;
        ConnectivityManager manager =
                (ConnectivityManager) activity.getSystemService(Context.CONNECTIVITY_SERVICE);
        if (manager == null) return false;
        NetworkCapabilities capabilities = manager.getNetworkCapabilities(manager.getActiveNetwork());
        return capabilities != null
                && capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                && capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED);
    }

    @UsedByGodot public long elapsedMillis() {
        return SystemClock.elapsedRealtime();
    }

    @UsedByGodot public int bootCount() {
        Activity activity = getActivity();
        return activity == null ? -1 :
                Settings.Global.getInt(activity.getContentResolver(), Settings.Global.BOOT_COUNT, -1);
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
        Activity activity = getActivity();
        if (activity == null) {
            emitSignal(COMPLETED, receipt, false);
            return;
        }
        activity.runOnUiThread(() -> {
            if (pending != null || privacyFormOpen || !isOnline()
                    || !receipt.matches("[0-9a-f]{32}") || testMode != TEST_UNIT.equals(unit)) {
                emitSignal(COMPLETED, receipt, false);
                return;
            }
            Request request = new Request(receipt, unit);
            pending = request;
            ConsentInformation consent = UserMessagingPlatform.getConsentInformation(activity);
            if (consentUpdated) {
                startAd(activity, request, consent);
                return;
            }
            consent.requestConsentInfoUpdate(
                    activity, new ConsentRequestParameters.Builder().build(),
                    () -> {
                        updatePrivacy(activity, consent);
                        if (pending != request) return;
                        UserMessagingPlatform.loadAndShowConsentFormIfRequired(activity, error -> {
                            updatePrivacy(activity, consent);
                            consentUpdated = error == null;
                            startAd(activity, request, consent);
                        });
                    },
                    error -> {
                        updatePrivacy(activity, consent);
                        startAd(activity, request, consent);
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
            MobileAds.initialize(activity, status -> activity.runOnUiThread(() -> {
                adsInitialized = true;
                loadAd(activity, request);
            }));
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
                if (pending != request) return;
                if (!isOnline() || !activity.hasWindowFocus()) {
                    complete(request, false);
                    return;
                }
                ad.setFullScreenContentCallback(new FullScreenContentCallback() {
                    @Override public void onAdFailedToShowFullScreenContent(AdError error) {
                        complete(request, false);
                    }
                    @Override public void onAdDismissedFullScreenContent() {
                        complete(request, request.earned);
                    }
                });
                request.showing = true;
                ad.show(activity, reward -> request.earned = true);
            }

            @Override public void onAdFailedToLoad(LoadAdError error) {
                complete(request, false);
            }
        });
    }

    @UsedByGodot public void cancelUnshown(String receipt) {
        Activity activity = getActivity();
        if (activity == null) return;
        activity.runOnUiThread(() -> {
            if (pending != null && pending.receipt.equals(receipt) && !pending.showing) {
                complete(pending, false);
            }
        });
    }

    private void complete(Request request, boolean earned) {
        if (pending != request) return;
        pending = null;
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
        Activity activity = getActivity();
        if (activity == null) return;
        activity.runOnUiThread(() -> {
            if (!privacyRequired || pending != null || privacyFormOpen || !isOnline()) return;
            privacyFormOpen = true;
            ConsentInformation consent = UserMessagingPlatform.getConsentInformation(activity);
            if (consentUpdated) {
                openPrivacyForm(activity, consent);
                return;
            }
            consent.requestConsentInfoUpdate(
                    activity, new ConsentRequestParameters.Builder().build(),
                    () -> {
                        updatePrivacy(activity, consent);
                        consentUpdated = true;
                        if (privacyRequired) {
                            openPrivacyForm(activity, consent);
                        } else {
                            privacyFormOpen = false;
                        }
                    },
                    error -> privacyFormOpen = false);
        });
    }

    private void openPrivacyForm(Activity activity, ConsentInformation consent) {
        UserMessagingPlatform.showPrivacyOptionsForm(activity, error -> {
            privacyFormOpen = false;
            updatePrivacy(activity, consent);
        });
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
