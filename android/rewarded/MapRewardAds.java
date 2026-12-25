package com.maxsimkasky.laststreetlight.ads;

import android.app.Activity;
import android.content.Context;
import android.net.ConnectivityManager;
import android.net.NetworkCapabilities;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.Signature;
import android.os.Build;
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
import com.google.android.play.core.review.ReviewInfo;
import com.google.android.play.core.review.ReviewManager;
import com.google.android.play.core.review.ReviewManagerFactory;
import com.google.android.ump.ConsentInformation;
import com.google.android.ump.ConsentRequestParameters;
import com.google.android.ump.UserMessagingPlatform;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;

import java.lang.ref.WeakReference;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Collection;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.function.BiConsumer;
import java.util.concurrent.atomic.AtomicReference;

public final class MapRewardAds extends GodotPlugin {
    private static final String PRIVACY_PREFS = "map_ad_privacy";
    private static final String PRIVACY_REQUIRED = "privacy_options_required";
    private static final String PACKAGE = "com.maxsimkasky.laststreetlight";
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
    private Session privacySession;
    private boolean consentUpdated;
    private boolean adsInitialized;
    private boolean foreground;
    private int reviewTicket;
    private volatile int readyTicket;
    private ReviewInfo reviewInfo;
    private ReviewManager reviews;
    private volatile String showingReceipt;
    private volatile String failedReceipt;
    private volatile String failureReason = "";
    private final Backoff backoff = new Backoff();
    private String retryUnit;
    private volatile boolean retryPending;
    private RewardedAd cached;
    private String cachedUnit;
    private long cachedAt;
    private static final long MAX_CACHE_MS = 45 * 60_000;
    private static final long LOAD_TIMEOUT_MS = 20_000;

    // Bound both the delay and total background work from one user tap.
    static final class Backoff {
        private static final long[] DELAYS = {5_000, 15_000, 45_000, 45_000};
        private int failures;
        long nextDelay() { return failures < DELAYS.length ? DELAYS[failures++] : 0; }
        void reset() { failures = 0; }
    }

    static final class Request {
        static final long MIN_WATCH_MS = 1_000;
        static final long MAX_SESSION_MS = 180_000;
        final String receipt;
        final String unit;
        boolean showing;
        String failure = "";
        boolean earned;
        long shownAt = -1;
        boolean finished;
        long dismissedAt = -1;
        static final long CALLBACK_GRACE_MS = 1_000;

        boolean preload() { return receipt == null; }

        void reward(long now) {
            if (finished || preload() || !showing || shownAt < 0 || now < shownAt) return;
            // A mediated ad can deliver its reward after dismissal. Callback
            // latency must never count towards the time actually watched.
            if (dismissedAt >= 0 && now - dismissedAt > CALLBACK_GRACE_MS) return;
            long elapsed = (dismissedAt >= 0 ? Math.min(now, dismissedAt) : now) - shownAt;
            if (elapsed >= MIN_WATCH_MS && elapsed <= MAX_SESSION_MS) earned = true;
        }

        boolean finish(boolean dismissed) {
            if (finished) return false;
            finished = true;
            return !preload() && dismissed && showing && earned;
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

    private void runOnUi(Runnable task) {
        if (Looper.myLooper() == Looper.getMainLooper()) task.run();
        else ui.post(task);
    }

    @Override public void onMainDestroy() {
        destroyed = true;
        runOnUi(() -> {
            clearReview();
            showingReceipt = null;
            ui.removeCallbacksAndMessages(null);
            earnedReceipt.set(null);
            pending = null;
            clearPreload();
            closePrivacy();
        });
        super.onMainDestroy();
    }

    @Override public void onMainPause() {
        runOnUi(() -> {
            if (destroyed) return;
            foreground = false;
            clearReview();
            // Fullscreen playback itself pauses Godot. Keep its dismissal/reward callbacks.
            closePrivacy();
            clearPreload();
            if (pending != null && !pending.showing) complete(pending, false);
        });
        super.onMainPause();
    }

    @Override public void onMainResume() {
        super.onMainResume();
        runOnUi(() -> {
            if (destroyed) return;
            foreground = true;
            if (retryUnit != null && pending == null && !ui.hasCallbacks(retryLoad)) schedulePreload(retryUnit);
        });
    }

    private void clearReview() {
        readyTicket = 0;
        reviewTicket = 0;
        reviewInfo = null;
        reviews = null;
    }

    private boolean canReview(Activity activity) {
        return foreground && activity != null && activity.hasWindowFocus()
                && pending == null && privacySession == null && isOnline();
    }

    // Play may decline a request or show no UI. Never wait for it on the game thread.
    @UsedByGodot public void prepareReview(int ticket) {
        ui.post(() -> {
            clearReview();
            try {
                Activity activity = liveActivity();
                if (ticket <= 0 || !canReview(activity)) return;
                reviewTicket = ticket;
                reviews = ReviewManagerFactory.create(activity.getApplicationContext());
                WeakReference<MapRewardAds> ref = new WeakReference<>(this);
                reviews.requestReviewFlow().addOnCompleteListener(activity, task -> {
                    MapRewardAds bridge = ref.get();
                    if (bridge == null || bridge.destroyed || bridge.reviewTicket != ticket) return;
                    if (!task.isSuccessful()) {
                        bridge.clearReview();
                        return;
                    }
                    bridge.reviewInfo = task.getResult();
                    if (bridge.reviewInfo != null) bridge.readyTicket = ticket;
                });
            } catch (RuntimeException | LinkageError unavailable) {
                clearReview();
            }
        });
    }

    @UsedByGodot public boolean reviewReady(int ticket) {
        return ticket > 0 && readyTicket == ticket;
    }

    @UsedByGodot public void cancelReview(int ticket) {
        ui.post(() -> {
            if (reviewTicket == ticket) clearReview();
        });
    }

    @UsedByGodot public void launchReview(int ticket) {
        ui.post(() -> {
            if (!reviewReady(ticket)) return;
            try {
                Activity activity = liveActivity();
                if (canReview(activity) && reviews != null && reviewInfo != null) {
                    reviews.launchReviewFlow(activity, reviewInfo);
                }
            } catch (RuntimeException | LinkageError unavailable) {
                // No fallback dialog. Only Google Play may solicit the review.
            } finally {
                clearReview();
            }
        });
    }

    // SDK callbacks may outlive the Activity. Never capture a strong reference
    // to it (or the Godot plugin) in a load, consent or fullscreen callback.
    private static final class Session {
        final WeakReference<MapRewardAds> plugin;
        final WeakReference<Activity> owner;
        final Request request;

        Session(MapRewardAds plugin, Activity activity, Request request) {
            this.plugin = new WeakReference<>(plugin);
            this.owner = new WeakReference<>(activity);
            this.request = request;
        }

        void run(BiConsumer<MapRewardAds, Activity> action) {
            MapRewardAds bridge = plugin.get();
            if (bridge == null || bridge.destroyed) return;
            if (Looper.myLooper() != Looper.getMainLooper()) {
                bridge.ui.post(() -> run(action));
                return;
            }
            if (bridge.pending != request || (request == null && bridge.privacySession != this)) return;
            Activity activity = owner.get();
            try {
                if (activity != null && bridge.liveActivity() == activity
                        && (bridge.foreground || (request != null && request.showing))) {
                    action.accept(bridge, activity);
                    return;
                }
            } catch (RuntimeException | LinkageError unavailable) {
                // A rotated window or unavailable SDK must release the UI lock.
            }
            if (request == null) bridge.closePrivacy();
            else if (request.preload()) bridge.clearPreload();
            else bridge.complete(request, false);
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

    /** Multi-SHA256 signer allowlist matching the Play certificate contract. */
    @UsedByGodot public boolean isSignerAllowed() {
        return isPlaySignerAllowed(liveActivity());
    }

    static String normalizeFingerprint(String raw) {
        if (raw == null) return "";
        String clean = raw.replace(":", "").replaceAll("\\s+", "").toUpperCase(Locale.ROOT);
        if (clean.startsWith("SHA256:")) clean = clean.substring(7);
        return clean;
    }

    static Set<String> parseAllowedSigners(String raw) {
        Set<String> allowlist = new LinkedHashSet<>();
        if (raw == null) return allowlist;
        String value = raw.trim();
        if (value.regionMatches(true, 0, "sha256:", 0, 7)) value = value.substring(7);
        if (value.trim().isEmpty()) return allowlist;
        for (String entry : value.split("[,;]")) {
            String clean = normalizeFingerprint(entry);
            if (clean.matches("[A-F0-9]{64}")) allowlist.add(clean);
        }
        return allowlist;
    }

    static boolean matchesAllowedSigner(String rawAllowlist, Collection<String> certFingerprints) {
        Set<String> allowlist = parseAllowedSigners(rawAllowlist);
        return matchesAllowedSigner(allowlist, certFingerprints);
    }

    static boolean matchesAllowedSigner(Set<String> allowlist, Collection<String> certFingerprints) {
        if (allowlist == null || allowlist.isEmpty()) return true;
        if (certFingerprints == null || certFingerprints.isEmpty()) return false;
        for (String cert : certFingerprints) {
            String clean = normalizeFingerprint(cert);
            if (!clean.isEmpty() && allowlist.contains(clean)) return true;
        }
        return false;
    }

    private static String sha256Hex(Signature signer) {
        if (signer == null) return null;
        try {
            byte[] bytes = signer.toByteArray();
            if (bytes == null || bytes.length == 0) return null;
            byte[] digest = MessageDigest.getInstance("SHA-256").digest(bytes);
            StringBuilder out = new StringBuilder(digest.length * 2);
            for (byte b : digest) {
                out.append(Character.forDigit((b >>> 4) & 15, 16));
                out.append(Character.forDigit(b & 15, 16));
            }
            return out.toString();
        } catch (Exception unavailable) {
            return null;
        }
    }

    private static boolean isPlaySignerAllowed(Activity activity) {
        if (activity == null) return true;
        try {
            PackageManager manager = activity.getPackageManager();
            String pkg = activity.getPackageName();
            if (manager == null || pkg == null || pkg.isEmpty()) return true;
            ApplicationInfo meta = manager.getApplicationInfo(pkg, PackageManager.GET_META_DATA);
            String pin = meta == null || meta.metaData == null
                    ? "" : meta.metaData.getString(PACKAGE + ".PLAY_SIGNER", "");
            Set<String> allowlist = parseAllowedSigners(pin);
            if (allowlist.isEmpty()) return true;
            List<String> candidateHashes = new ArrayList<>();
            if (Build.VERSION.SDK_INT >= 28) {
                PackageInfo info = manager.getPackageInfo(pkg, PackageManager.GET_SIGNING_CERTIFICATES);
                if (info != null && info.signingInfo != null) {
                    Signature[] apkSigners = info.signingInfo.getApkContentsSigners();
                    if (apkSigners != null) {
                        for (Signature signer : apkSigners) {
                            String digest = sha256Hex(signer);
                            if (digest != null) candidateHashes.add(digest);
                        }
                    }
                    if (!info.signingInfo.hasMultipleSigners()) {
                        Signature[] history = info.signingInfo.getSigningCertificateHistory();
                        if (history != null) {
                            for (Signature signer : history) {
                                String digest = sha256Hex(signer);
                                if (digest != null && !candidateHashes.contains(digest)) {
                                    candidateHashes.add(digest);
                                }
                            }
                        }
                    }
                }
            }
            return matchesAllowedSigner(allowlist, candidateHashes);
        } catch (Exception | LinkageError unavailable) {
            return true;
        }
    }

    private static boolean validUnit(String unit, boolean testMode, Activity activity) {
        if (activity == null || unit == null || !unit.matches("ca-app-pub-[0-9]{16}/[0-9]{10}")
                || testMode != TEST_UNIT.equals(unit)) return false;
        ApplicationInfo info = activity.getApplicationInfo();
        return !testMode || (info != null && (info.flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0);
    }

    @UsedByGodot public void requestReward(String receipt, String unit, boolean testMode) {
        if (destroyed || receipt == null || !receipt.matches("[0-9a-f]{32}")) return;
        ui.post(() -> {
            if (destroyed) return;
            if (pending != null && receipt.equals(pending.receipt)) return;
            if (unit == null || unit.trim().isEmpty() || pending != null
                    || privacySession != null || retryPending || !foreground) {
                emitSignal(COMPLETED, receipt, false);
                return;
            }
            Request request = new Request(receipt, unit);
            pending = request;
            earnedReceipt.set(null);
            watchLoad(request);
            ui.postDelayed(() -> {
                request.failure = "timeout";
                complete(request, false);
            }, request, Request.MAX_SESSION_MS);
            Session session = new Session(this, liveActivity(), request);
            session.run((bridge, activity) -> {
                if (!validUnit(unit, testMode, activity)) {
                    bridge.complete(request, false);
                    return;
                }
                if (!bridge.isOnline()) {
                    bridge.loadFailed(request);
                    return;
                }
                requestConsent(session, activity);
            });
        });
    }

    private static void requestConsent(Session session, Activity activity) {
        ConsentInformation consent = UserMessagingPlatform.getConsentInformation(activity);
        session.run((bridge, owner) -> {
            if (bridge.consentUpdated) {
                bridge.startAd(session, owner, consent);
                return;
            }
            consent.requestConsentInfoUpdate(
                    owner, new ConsentRequestParameters.Builder().build(),
                    () -> session.run((current, window) -> {
                        current.updatePrivacy(window, consent);
                        UserMessagingPlatform.loadAndShowConsentFormIfRequired(window, error ->
                                session.run((live, host) -> {
                                    live.updatePrivacy(host, consent);
                                    live.consentUpdated = error == null;
                                    live.startAd(session, host, consent);
                                }));
                    }),
                    error -> session.run((current, window) -> {
                        current.updatePrivacy(window, consent);
                        current.startAd(session, window, consent);
                    }));
        });
    }

    private void startAd(Session session, Activity activity, ConsentInformation consent) {
        Request request = session.request;
        if (!consent.canRequestAds()) {
            clearPreload();
            complete(request, false);
            return;
        }
        if (!isOnline()) {
            loadFailed(request);
            return;
        }
        if (adsInitialized) {
            loadOrShow(session, activity);
        } else {
            MobileAds.initialize(activity.getApplicationContext(), status ->
                    session.run((bridge, host) -> {
                        bridge.adsInitialized = status != null;
                        if (bridge.adsInitialized) bridge.loadOrShow(session, host);
                        else bridge.complete(request, false);
                    }));
        }
    }

    private void loadOrShow(Session session, Activity activity) {
        Request request = session.request;
        if (!foreground || !isOnline()) {
            loadFailed(request);
            return;
        }
        if (!request.preload() && cached != null && request.unit.equals(cachedUnit)
                && SystemClock.elapsedRealtime() - cachedAt < MAX_CACHE_MS) {
            RewardedAd ad = cached;
            clearPreload();
            show(session, ad);
            return;
        }
        cached = null;
        load(session, activity.getApplicationContext());
    }

    private static void load(Session session, Context context) {
        Bundle extras = new Bundle();
        extras.putString("npa", "1");
        AdRequest adRequest = new AdRequest.Builder()
                .addNetworkExtrasBundle(AdMobAdapter.class, extras).build();
        RewardedAd.load(context, session.request.unit, adRequest, new RewardedAdLoadCallback() {
            @Override public void onAdLoaded(RewardedAd ad) {
                session.run((bridge, activity) -> {
                    Request request = session.request;
                    if (request.showing) return;
                    if (ad == null || !bridge.isOnline()) {
                        bridge.loadFailed(request);
                    } else if (request.preload()) {
                        // No receipt, no automatic display and no reward on a retry.
                        bridge.cached = ad;
                        bridge.cachedUnit = request.unit;
                        bridge.cachedAt = SystemClock.elapsedRealtime();
                        bridge.backoff.reset();
                        bridge.retryUnit = null;
                        bridge.retryPending = false;
                        bridge.complete(request, false);
                    } else {
                        show(session, ad);
                    }
                });
            }

            @Override public void onAdFailedToLoad(LoadAdError error) {
                session.run((bridge, activity) -> {
                    if (error != null && error.getCode() == AdRequest.ERROR_CODE_NO_FILL) {
                        session.request.failure = "no_fill";
                    }
                    if (error == null || error.getCode() != AdRequest.ERROR_CODE_INVALID_REQUEST) {
                        bridge.loadFailed(session.request);
                    } else {
                        bridge.clearPreload();
                        bridge.complete(session.request, false);
                    }
                });
            }
        });
    }

    private static void show(Session session, RewardedAd ad) {
        Request request = session.request;
        session.run((bridge, window) -> {
            if (!bridge.foreground || !window.hasWindowFocus() || !bridge.isOnline()) {
                bridge.complete(request, false);
                return;
            }
            ad.setFullScreenContentCallback(new FullScreenContentCallback() {
                @Override public void onAdShowedFullScreenContent() {
                    session.run((current, owner) -> {
                        if (request.shownAt < 0) request.shownAt = SystemClock.elapsedRealtime();
                    });
                }
                @Override public void onAdFailedToShowFullScreenContent(AdError error) {
                    session.run((current, owner) -> current.complete(request, false));
                }
                @Override public void onAdDismissedFullScreenContent() {
                    session.run((current, owner) -> {
                        if (request.dismissedAt >= 0) return;
                        request.dismissedAt = SystemClock.elapsedRealtime();
                        if (request.earned) current.complete(request, true);
                        else current.ui.postDelayed(() -> session.run((live, host) ->
                                live.complete(request, true)), request, Request.CALLBACK_GRACE_MS);
                    });
                }
            });
            request.showing = true;
            bridge.showingReceipt = request.receipt;
            ad.show(window, reward -> session.run((current, owner) -> {
                if (reward == null || reward.getAmount() <= 0) return;
                request.reward(SystemClock.elapsedRealtime());
                if (request.earned && request.dismissedAt >= 0) current.complete(request, true);
            }));
        });
    }

    // Start the deadline before UMP and SDK initialization, including cold retries.
    private void watchLoad(Request request) {
        ui.postDelayed(() -> {
            if (pending == request && !request.showing) {
                request.failure = "timeout";
                loadFailed(request);
            }
        }, request, LOAD_TIMEOUT_MS);
    }

    private void loadFailed(Request request) {
        if (destroyed || request != pending || request.showing) return;
        schedulePreload(request.unit);
        complete(request, false);
    }

    // A tap can arrive after the network disappeared but before a UI refresh.
    // Queue only a preload, never an ad display or a consent dialog.
    @UsedByGodot public void requestPreload(String unit, boolean testMode) {
        if (destroyed) return;
        ui.post(() -> {
            if (destroyed || pending != null || retryPending || privacySession != null) return;
            try {
                if (validUnit(unit, testMode, liveActivity())) schedulePreload(unit);
            } catch (RuntimeException | LinkageError unavailable) {
                clearPreload();
            }
        });
    }

    private void schedulePreload(String unit) {
        if (destroyed || privacySession != null || ui.hasCallbacks(retryLoad)) return;
        retryUnit = unit;
        retryPending = true;
        if (!foreground) return;
        long delay = backoff.nextDelay();
        if (delay == 0) clearPreload();
        else ui.postDelayed(retryLoad, delay);
    }

    private final Runnable retryLoad = this::retryLoad;

    private void retryLoad() {
        if (destroyed || retryUnit == null || !foreground) return;
        if (privacySession != null || pending != null) {
            clearPreload();
            return;
        }
        if (!isOnline()) {
            schedulePreload(retryUnit);
            return;
        }
        Request preload = new Request(null, retryUnit);
        pending = preload;
        Session session = new Session(this, liveActivity(), preload);
        watchLoad(preload);
        session.run((bridge, activity) -> {
            ConsentInformation consent = UserMessagingPlatform.getConsentInformation(activity);
            if (bridge.consentUpdated) {
                bridge.startAd(session, activity, consent);
                return;
            }
            // Cold-offline retries refresh eligibility only. If a form is
            // required, leave it for a fresh, explicit foreground tap.
            consent.requestConsentInfoUpdate(activity, new ConsentRequestParameters.Builder().build(),
                    () -> session.run((current, host) -> {
                        current.updatePrivacy(host, consent);
                        if (!current.foreground || !consent.canRequestAds()) {
                            current.clearPreload();
                            return;
                        }
                        current.startAd(session, host, consent);
                    }),
                    error -> session.run((current, host) -> current.loadFailed(preload)));
        });
    }

    @UsedByGodot public boolean isPreloadPending() {
        return !destroyed && retryPending;
    }

    @UsedByGodot public void cancelPreload() {
        if (!destroyed) ui.post(this::clearPreload);
    }

    private void clearPreload() {
        ui.removeCallbacks(retryLoad);
        retryUnit = null;
        retryPending = false;
        backoff.reset();
        cached = null;
        cachedUnit = null;
        if (pending != null && pending.preload()) complete(pending, false);
    }

    @UsedByGodot public void cancelUnshown(String receipt) {
        if (destroyed || receipt == null) return;
        ui.post(() -> {
            if (pending != null && receipt.equals(pending.receipt) && !pending.showing) {
                complete(pending, false);
            }
        });
    }

    private void complete(Request request, boolean dismissed) {
        if (destroyed || request == null || pending != request) return;
        pending = null;
        ui.removeCallbacksAndMessages(request);
        boolean earned = request.finish(dismissed);
        if (request.preload()) {
            if (!ui.hasCallbacks(retryLoad) && foreground && retryPending) clearPreload();
            return;
        }
        showingReceipt = null;
        failureReason = request.failure;
        failedReceipt = earned ? null : request.receipt;
        if (earned) earnedReceipt.set(request.receipt);
        emitSignal(COMPLETED, request.receipt, earned);
    }

    @UsedByGodot public boolean isAdShowing(String receipt) {
        return receipt != null && receipt.equals(showingReceipt);
    }

    @UsedByGodot public String adFailure(String receipt) {
        return receipt != null && receipt.equals(failedReceipt) ? failureReason : "";
    }

    @UsedByGodot public boolean takeEarnedReward(String receipt) {
        if (destroyed || receipt == null || !receipt.matches("[0-9a-f]{32}")) return false;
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
            if (destroyed || !foreground || !privacyRequired || privacySession != null || !isOnline()) return;
            clearPreload();
            if (pending != null) return;
            Session session = new Session(this, liveActivity(), null);
            privacySession = session;
            ui.postDelayed(this::closePrivacy, session, LOAD_TIMEOUT_MS);
            session.run((bridge, activity) -> {
                ConsentInformation consent = UserMessagingPlatform.getConsentInformation(activity);
                if (bridge.consentUpdated) {
                    bridge.openPrivacyForm(session, activity, consent);
                    return;
                }
                consent.requestConsentInfoUpdate(
                        activity, new ConsentRequestParameters.Builder().build(),
                        () -> session.run((current, window) -> {
                            current.updatePrivacy(window, consent);
                            current.consentUpdated = true;
                            if (current.privacyRequired) current.openPrivacyForm(session, window, consent);
                            else current.closePrivacy();
                        }),
                        error -> session.run((current, window) -> current.closePrivacy()));
            });
        });
    }

    private void closePrivacy() {
        if (privacySession != null) ui.removeCallbacksAndMessages(privacySession);
        privacySession = null;
    }

    private void openPrivacyForm(Session session, Activity activity, ConsentInformation consent) {
        // A visible form can legitimately take longer than the load timeout.
        ui.removeCallbacksAndMessages(session);
        ui.postDelayed(this::closePrivacy, session, Request.MAX_SESSION_MS);
        UserMessagingPlatform.showPrivacyOptionsForm(activity, error -> session.run((bridge, owner) -> {
            bridge.closePrivacy();
            bridge.updatePrivacy(owner, consent);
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
