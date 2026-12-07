package com.maxsimkasky.laststreetlight.ads;

import android.app.Activity;
import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.net.ConnectivityManager;
import android.net.NetworkCapabilities;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.provider.Settings;
import android.util.Log;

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
import java.util.regex.Pattern;

public final class MapRewardAds extends GodotPlugin {
    private static final String TAG = "MapRewardAds";
    private static final String PRIVACY_PREFS = "map_ad_privacy";
    private static final String PRIVACY_REQUIRED = "privacy_options_required";
    private static final String APP_ID_META_DATA = "com.google.android.gms.ads.APPLICATION_ID";
    private static final String TEST_PUBLISHER = "ca-app-pub-3940256099942544";
    private static final String TEST_APP = TEST_PUBLISHER + "~3347511713";
    private static final String TEST_UNIT = TEST_PUBLISHER + "/5224354917";
    private static final Pattern APP_ID = Pattern.compile("ca-app-pub-[0-9]{16}~[0-9]{10}");
    private static final Pattern UNIT_ID = Pattern.compile("ca-app-pub-[0-9]{16}/[0-9]{10}");
    private static final Pattern RECEIPT = Pattern.compile("[0-9a-f]{32}");
    private static final SignalInfo COMPLETED =
            new SignalInfo("completed", String.class, Boolean.class);
    private static final SignalInfo PRIVACY_CHANGED = new SignalInfo("privacy_changed");

    private final Handler main = new Handler(Looper.getMainLooper());
    private final AtomicReference<String> earnedReceipt = new AtomicReference<>();
    private volatile boolean privacyRequired;
    private volatile boolean destroyed;
    // The remaining state belongs to Android's main thread.
    private Request pending;
    private Object consentOperation;
    private boolean consentUpdated;
    private boolean adsInitializing;
    private boolean adsInitialized;

    private static final class Request {
        final Activity activity;
        final String receipt;
        final String unit;
        boolean showingConsentForm;
        boolean showing;
        boolean earned;

        Request(Activity activity, String receipt, String unit) {
            this.activity = activity;
            this.receipt = receipt;
            this.unit = unit;
        }
    }

    public MapRewardAds(Godot godot) {
        super(godot);
        Activity activity = getActivity();
        if (activity != null) {
            try {
                privacyRequired = activity.getSharedPreferences(PRIVACY_PREFS, Context.MODE_PRIVATE)
                        .getBoolean(PRIVACY_REQUIRED, false);
            } catch (RuntimeException error) {
                logFailure("read privacy options status", error);
            }
        }
    }

    @Override public String getPluginName() {
        return TAG;
    }

    @Override public Set<SignalInfo> getPluginSignals() {
        return Set.of(COMPLETED, PRIVACY_CHANGED);
    }

    @Override public void onMainDestroy() {
        destroyed = true;
        earnedReceipt.set(null);
        onMain(() -> {
            pending = null;
            consentOperation = null;
        });
    }

    private void onMain(Runnable action) {
        if (Looper.myLooper() == main.getLooper()) {
            action.run();
        } else {
            main.post(action);
        }
    }

    private boolean isActive(Activity activity) {
        return !destroyed && activity != null && activity == getActivity()
                && !activity.isFinishing() && !activity.isDestroyed();
    }

    @UsedByGodot public boolean isOnline() {
        Activity activity = getActivity();
        if (!isActive(activity)) return false;
        try {
            ConnectivityManager manager = activity.getSystemService(ConnectivityManager.class);
            if (manager == null) return false;
            NetworkCapabilities capabilities = manager.getNetworkCapabilities(manager.getActiveNetwork());
            return capabilities != null
                    && capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                    && capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED);
        } catch (RuntimeException error) {
            logFailure("read network state", error);
            return false;
        }
    }

    @UsedByGodot public long elapsedMillis() {
        return SystemClock.elapsedRealtime();
    }

    @UsedByGodot public int bootCount() {
        Activity activity = getActivity();
        if (!isActive(activity)) return -1;
        try {
            return Math.max(-1, Settings.Global.getInt(activity.getContentResolver(),
                    Settings.Global.BOOT_COUNT, -1));
        } catch (RuntimeException error) {
            logFailure("read boot count", error);
            return -1;
        }
    }

    @UsedByGodot public boolean privacyOptionsRequired() {
        return privacyRequired;
    }

    @UsedByGodot public void requestReward(String receipt, String unit, boolean testMode) {
        onMain(() -> {
            if (destroyed || receipt == null) return;
            if (pending != null && pending.receipt.equals(receipt)) return;
            Activity activity = getActivity();
            if (!RECEIPT.matcher(receipt).matches() || !isActive(activity) || pending != null
                    || consentOperation != null || !isOnline()) {
                emitSignal(COMPLETED, receipt, false);
                return;
            }
            Request request = new Request(activity, receipt, unit);
            pending = request;
            adStep(request, () -> {
                if (!validAdUnit(activity, unit, testMode)) {
                    complete(request, false);
                    return;
                }
                ConsentInformation consent = UserMessagingPlatform.getConsentInformation(activity);
                if (consentUpdated) {
                    startAd(request, consent);
                } else {
                    requestConsent(request, consent);
                }
            });
        });
    }

    @SuppressWarnings("deprecation")
    private static boolean validAdUnit(Activity activity, String unit, boolean testMode) {
        try {
            ApplicationInfo applicationInfo = activity.getPackageManager().getApplicationInfo(
                    activity.getPackageName(), PackageManager.GET_META_DATA);
            String app = applicationInfo.metaData == null
                    ? null : applicationInfo.metaData.getString(APP_ID_META_DATA);
            return validAdIds(app, unit, testMode);
        } catch (PackageManager.NameNotFoundException error) {
            logFailure("read application configuration", error);
            return false;
        }
    }

    private static boolean validAdIds(String app, String unit, boolean testMode) {
        if (app == null || unit == null || !APP_ID.matcher(app).matches()
                || !UNIT_ID.matcher(unit).matches()) {
            return false;
        }
        if (testMode) return TEST_APP.equals(app) && TEST_UNIT.equals(unit);
        String publisher = app.substring(0, app.indexOf('~'));
        return !TEST_PUBLISHER.equals(publisher) && unit.startsWith(publisher + "/");
    }

    private void requestConsent(Request request, ConsentInformation consent) {
        Activity activity = request.activity;
        consentOperation = request;
        consent.requestConsentInfoUpdate(activity, new ConsentRequestParameters.Builder().build(),
                () -> onMain(() -> {
                    if (consentOperation != request || request.showingConsentForm) return;
                    if (pending != request) {
                        consentOperation = null;
                        return;
                    }
                    adStep(request, () -> {
                        updatePrivacy(activity, consent);
                        request.showingConsentForm = true;
                        UserMessagingPlatform.loadAndShowConsentFormIfRequired(activity, error ->
                                finishAdConsent(request, consent, error == null, true));
                    });
                }),
                error -> finishAdConsent(request, consent, false, false));
    }

    private void finishAdConsent(Request request, ConsentInformation consent,
            boolean updated, boolean formCallback) {
        onMain(() -> {
            if (consentOperation != request || request.showingConsentForm != formCallback) return;
            consentOperation = null;
            adStep(request, () -> {
                updatePrivacy(request.activity, consent);
                consentUpdated = updated;
                startAd(request, consent);
            });
        });
    }

    private void startAd(Request request, ConsentInformation consent) {
        if (!consent.canRequestAds() || !isOnline() || adsInitializing) {
            complete(request, false);
            return;
        }
        if (adsInitialized) {
            loadAd(request);
            return;
        }
        adsInitializing = true;
        try {
            MobileAds.initialize(request.activity.getApplicationContext(), status -> onMain(() -> {
                adsInitializing = false;
                adsInitialized = !destroyed;
                adStep(request, () -> loadAd(request));
            }));
        } catch (RuntimeException error) {
            adsInitializing = false;
            throw error;
        }
    }

    private void loadAd(Request request) {
        if (!isOnline()) {
            complete(request, false);
            return;
        }
        Bundle extras = new Bundle();
        extras.putString("npa", "1");
        AdRequest adRequest = new AdRequest.Builder()
                .addNetworkExtrasBundle(AdMobAdapter.class, extras).build();
        RewardedAd.load(request.activity, request.unit, adRequest, new RewardedAdLoadCallback() {
            @Override public void onAdLoaded(RewardedAd ad) {
                adStep(request, () -> showAd(request, ad));
            }

            @Override public void onAdFailedToLoad(LoadAdError error) {
                onMain(() -> complete(request, false));
            }
        });
    }

    private void showAd(Request request, RewardedAd ad) {
        if (request.showing) return;
        if (!isOnline() || !request.activity.hasWindowFocus()) {
            complete(request, false);
            return;
        }
        ad.setFullScreenContentCallback(new FullScreenContentCallback() {
            @Override public void onAdFailedToShowFullScreenContent(AdError error) {
                onMain(() -> complete(request, false));
            }

            @Override public void onAdDismissedFullScreenContent() {
                onMain(() -> complete(request, request.earned));
            }
        });
        request.showing = true;
        ad.show(request.activity, reward -> adStep(request, () -> request.earned = true));
    }

    private void adStep(Request request, Runnable action) {
        onMain(() -> {
            if (pending != request) return;
            try {
                if (isActive(request.activity)) {
                    action.run();
                    return;
                }
            } catch (RuntimeException error) {
                logFailure("handle rewarded ad", error);
            }
            if (consentOperation == request) consentOperation = null;
            complete(request, false);
        });
    }

    @UsedByGodot public void cancelUnshown(String receipt) {
        onMain(() -> {
            if (pending != null && pending.receipt.equals(receipt) && !pending.showing) {
                complete(pending, false);
            }
        });
    }

    private void complete(Request request, boolean earned) {
        if (pending != request) return;
        pending = null;
        if (destroyed) return;
        boolean granted = earned && isActive(request.activity);
        if (granted) earnedReceipt.set(request.receipt);
        emitSignal(COMPLETED, request.receipt, granted);
    }

    @UsedByGodot public boolean takeEarnedReward(String receipt) {
        String current = earnedReceipt.get();
        return !destroyed && current != null && current.equals(receipt)
                && earnedReceipt.compareAndSet(current, null);
    }

    @UsedByGodot public void showPrivacyOptions() {
        onMain(() -> {
            Activity activity = getActivity();
            if (!isActive(activity) || !privacyRequired || pending != null
                    || consentOperation != null || !isOnline()) return;
            Object operation = new Object();
            consentOperation = operation;
            privacyStep(activity, operation, () -> {
                ConsentInformation consent = UserMessagingPlatform.getConsentInformation(activity);
                if (consentUpdated) {
                    openPrivacyForm(activity, consent);
                    return;
                }
                consent.requestConsentInfoUpdate(activity, new ConsentRequestParameters.Builder().build(),
                        () -> privacyStep(activity, operation, () -> {
                            updatePrivacy(activity, consent);
                            if (privacyRequired) {
                                openPrivacyForm(activity, consent);
                            } else {
                                consentOperation = null;
                            }
                        }),
                        error -> onMain(() -> endPrivacyOperation(operation)));
            });
        });
    }

    private void openPrivacyForm(Activity activity, ConsentInformation consent) {
        Object form = new Object();
        consentOperation = form;
        privacyStep(activity, form, () -> UserMessagingPlatform.showPrivacyOptionsForm(activity,
                error -> privacyStep(activity, form, () -> {
                    consentOperation = null;
                    // Retry consent gathering on the next ad request if the form failed.
                    consentUpdated = error == null;
                    updatePrivacy(activity, consent);
                })));
    }

    private void privacyStep(Activity activity, Object operation, Runnable action) {
        onMain(() -> {
            if (consentOperation != operation) return;
            try {
                if (isActive(activity)) {
                    action.run();
                    return;
                }
            } catch (RuntimeException error) {
                logFailure("handle privacy options", error);
            }
            endPrivacyOperation(operation);
        });
    }

    private void endPrivacyOperation(Object operation) {
        if (consentOperation == operation) consentOperation = null;
    }

    private void updatePrivacy(Activity activity, ConsentInformation consent) {
        ConsentInformation.PrivacyOptionsRequirementStatus status =
                consent.getPrivacyOptionsRequirementStatus();
        if (status == ConsentInformation.PrivacyOptionsRequirementStatus.UNKNOWN) return;
        boolean required = status == ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED;
        if (privacyRequired == required) return;
        privacyRequired = required;
        try {
            activity.getSharedPreferences(PRIVACY_PREFS, Context.MODE_PRIVATE)
                    .edit().putBoolean(PRIVACY_REQUIRED, required).apply();
        } catch (RuntimeException error) {
            logFailure("persist privacy options status", error);
        }
        emitSignal(PRIVACY_CHANGED);
    }

    private static void logFailure(String operation, Exception error) {
        Log.w(TAG, "Could not " + operation + ": " + error.getClass().getSimpleName());
    }
}
