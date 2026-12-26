package com.maxsimkasky.laststreetlight.billing;

import android.app.Activity;
import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.content.pm.InstallSourceInfo;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.Signature;
import android.net.ConnectivityManager;
import android.net.NetworkCapabilities;
import android.os.Build;
import android.os.Handler;
import android.os.SystemClock;

import java.security.MessageDigest;
import java.util.Collection;
import java.util.LinkedHashSet;
import java.util.Locale;
import java.util.concurrent.ConcurrentHashMap;
import android.os.Looper;
import android.util.Log;

import com.android.billingclient.api.AcknowledgePurchaseParams;
import com.android.billingclient.api.BillingClient;
import com.android.billingclient.api.BillingClientStateListener;
import com.android.billingclient.api.BillingFlowParams;
import com.android.billingclient.api.BillingResult;
import com.android.billingclient.api.ConsumeParams;
import com.android.billingclient.api.PendingPurchasesParams;
import com.android.billingclient.api.ProductDetails;
import com.android.billingclient.api.Purchase;
import com.android.billingclient.api.PurchasesUpdatedListener;
import com.android.billingclient.api.QueryPurchasesParams;
import com.android.billingclient.api.QueryProductDetailsParams;
import com.android.billingclient.api.QueryProductDetailsResult;
import com.android.billingclient.api.UnfetchedProduct;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/** Minimal, UI-thread-only Google Play Billing 8 bridge for Godot v2 Android plugins. */
public final class PlayStoreBilling extends GodotPlugin implements PurchasesUpdatedListener {
    private static final SignalInfo PRODUCTS_LOADED =
            new SignalInfo("products_loaded", String.class);
    private static final SignalInfo PURCHASE_COMPLETED =
            new SignalInfo("purchase_completed", String.class, String.class, String.class);
    private static final SignalInfo PURCHASE_FAILED =
            new SignalInfo("purchase_failed", String.class, String.class, String.class);
    private static final SignalInfo PURCHASES_RESTORED =
            new SignalInfo("purchases_restored", String.class);

    private static final String TAG = "PlayStoreBilling";

    private final Handler ui = new Handler(Looper.getMainLooper());
    private final Map<String, ProductDetails> productDetails = new HashMap<>();
    private final Map<String, Purchase> purchasesByToken = new ConcurrentHashMap<>();
    private final Set<String> ownedSkus = ConcurrentHashMap.newKeySet();
    private final Map<String, Long> settling = new HashMap<>();
    private final Flow flow = new Flow();
    private final Retry catalogRetry = new Retry();
    private final Retry ownershipRetry = new Retry();
    private final Map<String, Retry> settlementRetries = new HashMap<>();
    private volatile boolean destroyed;
    private int setupGeneration;
    private int catalogGeneration;
    private int restoreGeneration;
    private static final long REQUEST_MS = 30_000;
    private static final String PACKAGE = "com.maxsimkasky.laststreetlight";
    private static final String PLAY = "com.android.vending";
    private volatile BillingClient client;
    private boolean initialized;
    private String pendingCatalog;
    private String lastCatalog;
    private boolean connecting;

    public PlayStoreBilling(Godot godot) {
        super(godot);
        dispatch(() -> connect());
    }

    @Override public String getPluginName() {
        return "PlayStoreBilling";
    }

    @Override public Set<SignalInfo> getPluginSignals() {
        return Set.of(PRODUCTS_LOADED, PURCHASE_COMPLETED, PURCHASE_FAILED, PURCHASES_RESTORED);
    }

    /** Compare the Play certificate only on Play installs. Sideloaded APKs use an upload key. */
    @UsedByGodot public String get_apk_integrity_report() {
        JSONObject report = new JSONObject();
        try {
            Activity activity = liveActivity();
            if (activity == null) return "{}";
            String name = activity.getPackageName();
            if (name == null || name.isEmpty()) return "{}";
            report.put("package_name", name);
            report.put("package_ok", PACKAGE.equals(name));
            ApplicationInfo app = activity.getApplicationInfo();
            if (app != null) {
                report.put("debuggable", (app.flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0);
            }
            report.put("test_keys", Build.TAGS != null && Build.TAGS.contains("test-keys"));
            PackageManager manager = activity.getPackageManager();
            if (manager == null) return report.toString();
            try {
                List<String> candidateHashes = new ArrayList<>();
                JSONArray hashes = new JSONArray();
                if (Build.VERSION.SDK_INT >= 28) {
                    PackageInfo info = manager.getPackageInfo(name, PackageManager.GET_SIGNING_CERTIFICATES);
                    if (info != null && info.signingInfo != null) {
                        Signature[] apkSigners = info.signingInfo.getApkContentsSigners();
                        if (apkSigners != null) {
                            for (Signature signer : apkSigners) {
                                String digest = sha256Hex(signer);
                                if (digest != null) {
                                    hashes.put(digest);
                                    candidateHashes.add(digest);
                                }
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
                report.put("signing_sha256", hashes);
                try {
                    String installer = null;
                    if (Build.VERSION.SDK_INT >= 30) {
                        InstallSourceInfo source = manager.getInstallSourceInfo(name);
                        if (source != null) {
                            installer = source.getInstallingPackageName();
                            if (Build.VERSION.SDK_INT >= 34) {
                                String owner = source.getUpdateOwnerPackageName();
                                if (owner != null) report.put("play_update_owner", PLAY.equals(owner));
                            }
                        }
                    } else {
                        installer = legacyInstaller(manager, name);
                    }
                    if (installer != null) report.put("play_installer", PLAY.equals(installer));
                    if (PLAY.equals(installer)) {
                        ApplicationInfo meta = manager.getApplicationInfo(name, PackageManager.GET_META_DATA);
                        String pin = meta.metaData == null ? "" : meta.metaData.getString(PACKAGE + ".PLAY_SIGNER", "");
                        Set<String> allowlist = parseAllowedSigners(pin);
                        if (!allowlist.isEmpty() && !candidateHashes.isEmpty()) {
                            report.put("play_signer_match", matchesAllowedSigner(allowlist, candidateHashes));
                        }
                    }
                } catch (Exception | LinkageError unavailable) {
                    // A missing installer is normal on restored or sideloaded devices.
                }
            } catch (Exception | LinkageError unavailable) {
                // Keep independently collected package and build data.
            }
        } catch (Exception | LinkageError unavailable) {
            return "{}";
        }
        return report.toString();
    }

    private static String sha256Hex(Signature signer) {
        if (signer == null) return null;
        try {
            byte[] bytes = signer.toByteArray();
            if (bytes == null || bytes.length == 0) return null;
            return hex(MessageDigest.getInstance("SHA-256").digest(bytes));
        } catch (Exception unavailable) {
            return null;
        }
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

    @SuppressWarnings("deprecation") // API 29 has no getInstallSourceInfo.
    private static String legacyInstaller(PackageManager manager, String name) {
        return manager.getInstallerPackageName(name);
    }

    private static String hex(byte[] bytes) {
        StringBuilder out = new StringBuilder(bytes.length * 2);
        for (byte b : bytes) {
            out.append(Character.forDigit((b >>> 4) & 15, 16));
            out.append(Character.forDigit(b & 15, 16));
        }
        return out.toString();
    }

    /** Guard only the active UI. A later Play reconciliation still delivers a paid order. */
    static final class Flow {
        static final long TIMEOUT_MS = 180_000;
        String active = "";
        long deadline;

        boolean begin(String sku, long now) {
            if (!known(sku) || (!active.isEmpty() && now < deadline)) return false;
            active = sku;
            deadline = now + TIMEOUT_MS;
            return true;
        }

        /** Why a checkout may not open, or "". The service stays bound and the catalog stays loaded in airplane mode, so neither proves that Play can be reached. */
        static String blocked(boolean connected, boolean focused, boolean online) {
            return !connected || !focused ? "STORE_UNAVAILABLE" : online ? "" : "NETWORK_ERROR";
        }

        static boolean consumable(String sku) {
            return "tls_supply_drop_small".equals(sku) || "tls_supply_drop_large".equals(sku);
        }

        static boolean known(String sku) {
            return consumable(sku) || "tls_supporter_lantern".equals(sku)
                    || "tls_remove_ad_prompts".equals(sku);
        }

        static boolean valid(String token, String sku, int quantity, boolean purchased) {
            return purchased && known(sku) && quantity == 1 && token != null
                    && !token.trim().isEmpty() && token.length() <= 512;
        }

        String end() {
            String previous = active;
            active = "";
            return previous;
        }
    }

    // One outstanding task per operation. Never retry launchBillingFlow: only a
    // new tap authorizes another UI launch. Reconcile the order instead.
    static final class Retry {
        private static final long[] DELAYS = {1_000, 4_000, 16_000};
        private int attempt;
        private int generation;
        private boolean queued;

        long enqueue() {
            if (queued || attempt >= DELAYS.length) return 0;
            queued = true;
            ++generation;
            return DELAYS[attempt++];
        }

        int ticket() { return generation; }

        boolean take(int ticket) {
            if (!queued || generation != ticket) return false;
            queued = false;
            return true;
        }

        void reset() {
            ++generation;
            attempt = 0;
            queued = false;
        }
    }

    private void later(Retry retry, Runnable action) {
        if (destroyed) return;
        long delay = retry.enqueue();
        if (delay == 0) return;
        int ticket = retry.ticket();
        ui.postDelayed(() -> {
            if (!destroyed && retry.take(ticket)) action.run();
        }, delay);
    }

    private void retryConnection() {
        later(ownershipRetry, this::queryOwnedPurchases);
        if (lastCatalog != null) later(catalogRetry, () -> queryProducts(lastCatalog));
    }

    private static boolean transientFailure(BillingResult result) {
        if (result == null) return true;
        switch (result.getResponseCode()) {
            case BillingClient.BillingResponseCode.SERVICE_DISCONNECTED:
            case BillingClient.BillingResponseCode.SERVICE_UNAVAILABLE:
            case BillingClient.BillingResponseCode.NETWORK_ERROR:
            case BillingClient.BillingResponseCode.ERROR:
                return true;
            default:
                return false;
        }
    }

    private void finishFlow(BillingResult result) {
        String sku = flow.end();
        if (transientFailure(result)) retryConnection();
        // ITEM_ALREADY_OWNED is a reconciliation signal, not a grant or a new
        // checkout. Godot requests an ownership query on this signal.
        if (!sku.isEmpty()) fail(sku, code(result));
        else if ("ITEM_ALREADY_OWNED".equals(code(result))) queryOwnedPurchases();
    }

    private Activity liveActivity() {
        Activity activity = getActivity();
        return !destroyed && activity != null && !activity.isDestroyed() && !activity.isFinishing()
                ? activity : null;
    }

    private void dispatch(Runnable task) {
        if (destroyed) return;
        ui.post(() -> {
            if (destroyed) return;
            try {
                task.run();
            } catch (RuntimeException | LinkageError unavailable) {
                if (connecting) {
                    connecting = false;
                    pendingCatalog = null;
                    ++setupGeneration;
                    closeClient();
                }
                retryConnection();
                if (!flow.active.isEmpty()) fail(flow.end(), "STORE_UNAVAILABLE");
            }
        });
    }

    private void fail(String sku, String status) {
        if (!destroyed) emitSignal(PURCHASE_FAILED, sku == null ? "" : sku, status, "Billing unavailable");
    }

    private void closeClient() {
        BillingClient previous = client;
        initialized = false;
        client = null;
        if (previous != null) {
            try {
                previous.endConnection();
            } catch (RuntimeException | LinkageError ignored) {
                Log.i(TAG, "Store already closed");
            }
        }
    }

    @Override public void onMainDestroy() {
        destroyed = true;
        ui.removeCallbacksAndMessages(null);
        purchasesByToken.clear();
        ownedSkus.clear();
        settling.clear();
        settlementRetries.clear();
        closeClient();
        super.onMainDestroy();
    }

    @Override public void onMainResume() {
        super.onMainResume();
        dispatch(() -> {
            ownershipRetry.reset();
            catalogRetry.reset();
            settlementRetries.values().forEach(Retry::reset);
            if (lastCatalog != null) queryProducts(lastCatalog);
            // Always reconcile here, including initial setup failure or process death.
            queryOwnedPurchases();
        });
    }

    private static boolean ok(BillingResult result) {
        return result != null && result.getResponseCode() == BillingClient.BillingResponseCode.OK;
    }

    private boolean connect() {
        if (initialized || connecting) return true;
        Activity activity = liveActivity();
        if (activity == null) return false;
        connecting = true;
        int generation = ++setupGeneration;
        client = BillingClient.newBuilder(activity)
                .setListener(this)
                .enablePendingPurchases(
                        PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
                .enableAutoServiceReconnection()
                .build();
        ui.postDelayed(() -> {
            if (destroyed || generation != setupGeneration || !connecting) return;
            ++setupGeneration;
            connecting = false;
            pendingCatalog = null;
            closeClient();
            retryConnection();
        }, REQUEST_MS);
        client.startConnection(new BillingClientStateListener() {
            @Override public void onBillingSetupFinished(BillingResult result) {
                dispatch(() -> {
                    if (generation != setupGeneration || !connecting) return;
                    connecting = false;
                    String catalog = pendingCatalog;
                    pendingCatalog = null;
                    if (!ok(result)) {
                        closeClient();
                        if (transientFailure(result)) retryConnection();
                        else fail("", code(result));
                        return;
                    }
                    initialized = true;
                    if (catalog != null) queryProducts(catalog);
                    queryOwnedPurchases();
                });
            }

            @Override public void onBillingServiceDisconnected() {
                // After setup, auto-reconnection occurs on the next API call.
                dispatch(() -> {
                    // Keep the existing client: Billing 8 reconnects on the next query.
                    if (generation == setupGeneration && initialized) retryConnection();
                });
            }
        });
        return true;
    }

    @UsedByGodot public boolean isAvailable() {
        try {
            BillingClient current = client;
            return !destroyed && current != null && current.isReady() && online();
        } catch (RuntimeException | LinkageError unavailable) {
            return false;
        }
    }

    // Tells an open connection only. A lost one mid-checkout is Play's own error, and the flow deadline ends the wait either way.
    private boolean online() {
        Activity activity = liveActivity();
        if (activity == null) return false;
        ConnectivityManager manager =
                (ConnectivityManager) activity.getSystemService(Context.CONNECTIVITY_SERVICE);
        if (manager == null || manager.getActiveNetwork() == null) return false;
        NetworkCapabilities link = manager.getNetworkCapabilities(manager.getActiveNetwork());
        return link != null && link.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET);
    }

    @UsedByGodot public void queryProducts(String skusJson) {
        dispatch(() -> {
            if (skusJson == null || skusJson.length() > 1024) {
                fail("", "INVALID_CATALOG");
                return;
            }
            lastCatalog = skusJson;
            if (!initialized) {
                if (connect()) pendingCatalog = skusJson;
                else fail("", "STORE_UNAVAILABLE");
                return;
            }
            Set<String> skus = new HashSet<>();
            try {
                JSONArray array = new JSONArray(skusJson);
                for (int i = 0; i < array.length(); i++) {
                    String sku = array.optString(i, "");
                    if (Flow.known(sku)) skus.add(sku);
                }
            } catch (Exception error) {
                fail("", "INVALID_CATALOG");
                return;
            }
            if (skus.isEmpty()) {
                fail("", "INVALID_CATALOG");
                return;
            }
            List<QueryProductDetailsParams.Product> products = new ArrayList<>();
            for (String sku : skus) {
                products.add(QueryProductDetailsParams.Product.newBuilder()
                        .setProductId(sku).setProductType(BillingClient.ProductType.INAPP).build());
            }
            QueryProductDetailsParams params = QueryProductDetailsParams.newBuilder()
                    .setProductList(products).build();
            int generation = ++catalogGeneration;
            ui.postDelayed(() -> {
                if (!destroyed && generation == catalogGeneration) {
                    ++catalogGeneration;
                    later(catalogRetry, () -> queryProducts(lastCatalog));
                }
            }, REQUEST_MS);
            client.queryProductDetailsAsync(params, (BillingResult status, QueryProductDetailsResult result) ->
                    dispatch(() -> {
                        if (generation != catalogGeneration) return;
                        ++catalogGeneration;
                        publishCatalog(status, result);
                    }));
        });
    }

    private void publishCatalog(BillingResult status, QueryProductDetailsResult result) {
        if (!ok(status) || result == null) {
            if (transientFailure(status) || ok(status)) later(catalogRetry, () -> queryProducts(lastCatalog));
            else fail("", code(status));
            return;
        }
        catalogRetry.reset();
        List<UnfetchedProduct> unfetched = result.getUnfetchedProductList();
        if (unfetched != null) {
            for (UnfetchedProduct missing : unfetched) {
                if (missing != null) Log.w(TAG, "Unavailable product " + missing.getProductId()
                        + ": " + missing.getStatusCode());
            }
        }
        productDetails.clear();
        JSONArray payload = new JSONArray();
        List<ProductDetails> fetched = result.getProductDetailsList();
        if (fetched == null) fetched = Collections.emptyList();
        for (ProductDetails detail : fetched) {
            if (detail == null || !Flow.known(detail.getProductId())) continue;
            ProductDetails.OneTimePurchaseOfferDetails offer = purchaseOffer(detail);
            if (offer == null) continue;
            JSONObject item = new JSONObject();
            try {
                item.put("sku", detail.getProductId());
                item.put("formatted_price", offer.getFormattedPrice());
                item.put("currency", offer.getPriceCurrencyCode());
                item.put("title", detail.getTitle());
                item.put("description", detail.getDescription());
                payload.put(item);
                productDetails.put(detail.getProductId(), detail);
            } catch (org.json.JSONException error) {
                Log.w(TAG, "Invalid catalog entry for " + detail.getProductId(), error);
            }
        }
        emitSignal(PRODUCTS_LOADED, payload.toString());
    }

    // Publish and charge the same immediate, permanent buy option (never a rental or preorder).
    private static ProductDetails.OneTimePurchaseOfferDetails purchaseOffer(ProductDetails details) {
        ProductDetails.OneTimePurchaseOfferDetails primary = details.getOneTimePurchaseOfferDetails();
        if (primary != null && primary.getRentalDetails() == null && primary.getPreorderDetails() == null) {
            return primary;
        }
        List<ProductDetails.OneTimePurchaseOfferDetails> offers = details.getOneTimePurchaseOfferDetailsList();
        if (offers != null) {
            for (ProductDetails.OneTimePurchaseOfferDetails offer : offers) {
                if (offer != null && offer.getRentalDetails() == null && offer.getPreorderDetails() == null) return offer;
            }
        }
        return null;
    }

    @UsedByGodot public void launchPurchase(String sku, boolean consumable) {
        dispatch(() -> {
            Activity activity = liveActivity();
            String blocked = Flow.blocked(initialized, activity != null && activity.hasWindowFocus(), online());
            if (!blocked.isEmpty()) {
                if (!initialized) retryConnection();
                fail(sku, blocked);
                return;
            }
            ProductDetails detail = productDetails.get(sku);
            if (detail == null || !Flow.known(sku) || consumable != Flow.consumable(sku)) {
                fail(sku, "UNKNOWN_SKU");
                return;
            }
            ProductDetails.OneTimePurchaseOfferDetails offer = purchaseOffer(detail);
            if (offer == null) {
                fail(sku, "ITEM_UNAVAILABLE");
                return;
            }
            if (!flow.begin(sku, SystemClock.elapsedRealtime())) {
                fail(sku, "PURCHASE_BUSY");
                return;
            }
            final long until = flow.deadline;
            ui.postDelayed(() -> {
                if (!destroyed && !flow.active.isEmpty() && until == flow.deadline) {
                    fail(flow.end(), "PURCHASE_TIMEOUT");
                }
            }, Flow.TIMEOUT_MS);
            BillingFlowParams.ProductDetailsParams.Builder item =
                    BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(detail);
            if (offer.getOfferToken() != null && !offer.getOfferToken().isEmpty()) {
                item.setOfferToken(offer.getOfferToken());
            }
            BillingFlowParams flowParams = BillingFlowParams.newBuilder()
                    .setProductDetailsParamsList(Collections.singletonList(item.build())).build();
            BillingResult result = client.launchBillingFlow(activity, flowParams);
            if (!ok(result)) finishFlow(result);
        });
    }

    private static String skuOf(Purchase purchase) {
        if (purchase == null || !PACKAGE.equals(purchase.getPackageName())) return "";
        List<String> products = purchase.getProducts();
        if (products == null || products.size() != 1 || !Flow.known(products.get(0))) return "";
        return products.get(0);
    }

    // A local SDK match is not server-side receipt validation. Never log a purchase token.
    private boolean publishPurchase(Purchase purchase, boolean restore) {
        String sku = skuOf(purchase);
        if (sku.isEmpty()) return false;
        String token = purchase.getPurchaseToken();
        if (!Flow.valid(token, sku, purchase.getQuantity(),
                purchase.getPurchaseState() == Purchase.PurchaseState.PURCHASED)) return false;
        if (!Flow.consumable(sku)) ownedSkus.add(sku);
        if (sku.equals(flow.active)) flow.end();
        if (!restore || !purchase.isAcknowledged() || Flow.consumable(sku)) {
            if (settling.containsKey(token)) return true;
            purchasesByToken.put(token, purchase);
            emitSignal(PURCHASE_COMPLETED, sku, token,
                    purchase.getOrderId() == null ? "" : purchase.getOrderId());
        }
        return true;
    }

    @UsedByGodot public boolean matchesPurchase(String sku, String token) {
        try {
            if (destroyed || !Flow.known(sku) || token == null) return false;
            return sku.equals(skuOf(purchasesByToken.get(token)));
        } catch (RuntimeException | LinkageError unavailable) {
            return false;
        }
    }

    @UsedByGodot public boolean ownsProduct(String sku) {
        return !destroyed && Flow.known(sku) && !Flow.consumable(sku) && ownedSkus.contains(sku);
    }

    @Override public void onPurchasesUpdated(BillingResult result, List<Purchase> purchases) {
        dispatch(() -> {
            if (!ok(result)) {
                finishFlow(result);
                return;
            }
            if (purchases == null || purchases.isEmpty()) {
                if (!flow.active.isEmpty()) fail(flow.end(), "EMPTY_PURCHASE");
                later(ownershipRetry, this::queryOwnedPurchases);
                return;
            }
            // An older ownership snapshot must not clear a newer pending order.
            ++restoreGeneration;
            boolean recognized = false;
            for (Purchase purchase : purchases) {
                String sku = skuOf(purchase);
                if (sku.isEmpty()) continue;
                if (purchase.getPurchaseState() == Purchase.PurchaseState.PENDING) {
                    if (sku.equals(flow.active)) flow.end();
                    fail(sku, "PENDING");
                    recognized = true;
                } else {
                    recognized |= publishPurchase(purchase, false);
                }
            }
            if (!recognized && !flow.active.isEmpty()) fail(flow.end(), "INVALID_PURCHASE");
            later(ownershipRetry, this::queryOwnedPurchases);
        });
    }

    @UsedByGodot public void queryOwnedPurchases() {
        dispatch(() -> {
            if (!initialized) {
                if (!connect()) fail("", "STORE_UNAVAILABLE");
                return;
            }
            QueryPurchasesParams params = QueryPurchasesParams.newBuilder()
                    .setProductType(BillingClient.ProductType.INAPP).build();
            int generation = ++restoreGeneration;
            ui.postDelayed(() -> {
                if (!destroyed && generation == restoreGeneration) {
                    ++restoreGeneration;
                    later(ownershipRetry, this::queryOwnedPurchases);
                }
            }, REQUEST_MS);
            client.queryPurchasesAsync(params, (result, purchases) -> dispatch(() -> {
                if (generation != restoreGeneration) return;
                ++restoreGeneration;
                if (!ok(result) || purchases == null) {
                    if (transientFailure(result) || ok(result)) later(ownershipRetry, this::queryOwnedPurchases);
                    else fail("", code(result));
                    return;
                }
                ownershipRetry.reset();
                ownedSkus.clear();
                Set<String> pending = new HashSet<>();
                Set<String> outstanding = new HashSet<>();
                for (Purchase purchase : purchases) {
                    String sku = skuOf(purchase);
                    if (sku.isEmpty()) continue;
                    if (purchase.getPurchaseState() == Purchase.PurchaseState.PENDING) {
                        pending.add(sku);
                        if (sku.equals(flow.active)) fail(flow.end(), "PENDING");
                    } else if (publishPurchase(purchase, true)) {
                        outstanding.add(purchase.getPurchaseToken());
                    }
                }
                purchasesByToken.keySet().retainAll(outstanding);
                settlementRetries.keySet().retainAll(outstanding);
                JSONArray snapshot = new JSONArray(ownedSkus);
                for (String sku : pending) {
                    Map<String, Object> entry = new HashMap<>();
                    entry.put("sku", sku);
                    entry.put("pending", true);
                    snapshot.put(new JSONObject(entry));
                }
                emitSignal(PURCHASES_RESTORED, snapshot.toString());
            }));
        });
    }

    @UsedByGodot public void acknowledgeOrConsume(String purchaseToken, boolean consumable) {
        dispatch(() -> {
            if (purchaseToken == null || settling.containsKey(purchaseToken)) return;
            if (!initialized) {
                retryConnection();
                return;
            }
            Purchase purchase = purchasesByToken.get(purchaseToken);
            String sku = skuOf(purchase);
            if (sku.isEmpty() || consumable != Flow.consumable(sku)) return;
            if (!consumable && purchase.isAcknowledged()) {
                purchasesByToken.remove(purchaseToken);
                return;
            }
            Long started = SystemClock.elapsedRealtime();
            settling.put(purchaseToken, started);
            ui.postDelayed(() -> {
                if (!destroyed) finishSettlement(purchaseToken, started, false);
            }, REQUEST_MS);
            if (consumable) {
                ConsumeParams params = ConsumeParams.newBuilder().setPurchaseToken(purchaseToken).build();
                client.consumeAsync(params, (result, token) -> dispatch(() ->
                        finishSettlement(purchaseToken, started, ok(result) && purchaseToken.equals(token))));
            } else {
                AcknowledgePurchaseParams params = AcknowledgePurchaseParams.newBuilder()
                        .setPurchaseToken(purchaseToken).build();
                client.acknowledgePurchase(params, result -> dispatch(() ->
                        finishSettlement(purchaseToken, started, ok(result))));
            }
        });
    }

    private void finishSettlement(String token, Long started, boolean succeeded) {
        if (!settling.remove(token, started)) return;
        if (succeeded) {
            purchasesByToken.remove(token);
            Retry retry = settlementRetries.remove(token);
            if (retry != null) retry.reset();
        } else if (purchasesByToken.containsKey(token)) {
            // Refresh from Play rather than consuming a token that may already
            // have settled remotely. Godot retries only the durable receipt.
            Retry retry = settlementRetries.computeIfAbsent(token, ignored -> new Retry());
            later(retry, this::queryOwnedPurchases);
        }
    }

    private static String code(BillingResult result) {
        if (result == null) return "STORE_UNAVAILABLE";
        switch (result.getResponseCode()) {
            case BillingClient.BillingResponseCode.USER_CANCELED: return "USER_CANCELED";
            case BillingClient.BillingResponseCode.SERVICE_DISCONNECTED: return "SERVICE_DISCONNECTED";
            case BillingClient.BillingResponseCode.NETWORK_ERROR: return "NETWORK_ERROR";
            case BillingClient.BillingResponseCode.SERVICE_UNAVAILABLE: return "SERVICE_UNAVAILABLE";
            case BillingClient.BillingResponseCode.BILLING_UNAVAILABLE: return "BILLING_UNAVAILABLE";
            case BillingClient.BillingResponseCode.ITEM_UNAVAILABLE: return "ITEM_UNAVAILABLE";
            case BillingClient.BillingResponseCode.DEVELOPER_ERROR: return "DEVELOPER_ERROR";
            case BillingClient.BillingResponseCode.ERROR: return "ERROR";
            case BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED: return "ITEM_ALREADY_OWNED";
            default: return "BILLING_ERROR_" + result.getResponseCode();
        }
    }
}
