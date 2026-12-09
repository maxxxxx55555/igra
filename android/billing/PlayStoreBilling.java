package com.maxsimkasky.laststreetlight.billing;

import android.app.Activity;
import android.os.Handler;
import android.os.Looper;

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

/** Minimal, UI-thread-only Google Play Billing v7 bridge for Godot v2 Android plugins. */
public final class PlayStoreBilling extends GodotPlugin implements PurchasesUpdatedListener {
    private static final SignalInfo PRODUCTS_LOADED =
            new SignalInfo("products_loaded", String.class);
    private static final SignalInfo PURCHASE_COMPLETED =
            new SignalInfo("purchase_completed", String.class, String.class, String.class);
    private static final SignalInfo PURCHASE_FAILED =
            new SignalInfo("purchase_failed", String.class, String.class, String.class);
    private static final SignalInfo PURCHASES_RESTORED =
            new SignalInfo("purchases_restored", String.class);

    private static final int MAX_RECONNECT_ATTEMPTS = 3;

    private final Handler ui = new Handler(Looper.getMainLooper());
    private final Map<String, ProductDetails> productDetails = new HashMap<>();
    private final Map<String, Purchase> purchasesByToken = new HashMap<>();
    private BillingClient client;
    private int reconnectAttempts;
    private boolean connecting;

    public PlayStoreBilling(Godot godot) {
        super(godot);
        ui.post(this::connect);
    }

    @Override public String getPluginName() {
        return "PlayStoreBilling";
    }

    @Override public Set<SignalInfo> getPluginSignals() {
        return Set.of(PRODUCTS_LOADED, PURCHASE_COMPLETED, PURCHASE_FAILED, PURCHASES_RESTORED);
    }

    private void connect() {
        Activity activity = getActivity();
        if (activity == null || connecting) return;
        if (client != null && client.isReady()) return;
        connecting = true;
        client = BillingClient.newBuilder(activity)
                .setListener(this)
                .enablePendingPurchases(
                        PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
                .build();
        client.startConnection(new BillingClientStateListener() {
            @Override public void onBillingSetupFinished(BillingResult result) {
                ui.post(() -> {
                    connecting = false;
                    if (result.getResponseCode() == BillingClient.BillingResponseCode.OK) {
                        reconnectAttempts = 0;
                        queryOwnedPurchases();
                    }
                });
            }

            @Override public void onBillingServiceDisconnected() {
                ui.post(() -> {
                    connecting = false;
                    if (reconnectAttempts < MAX_RECONNECT_ATTEMPTS) {
                        reconnectAttempts++;
                        ui.postDelayed(PlayStoreBilling.this::connect, 400L * reconnectAttempts);
                    }
                });
            }
        });
    }

    private boolean ready() {
        return client != null && client.isReady();
    }

    @UsedByGodot public boolean isAvailable() {
        return ready();
    }

    @UsedByGodot public void queryProducts(String skusJson) {
        ui.post(() -> {
            if (!ready()) {
                emitSignal(PURCHASE_FAILED, "", "STORE_UNAVAILABLE", "Billing client is not ready");
                return;
            }
            final List<String> skus = new ArrayList<>();
            try {
                JSONArray array = new JSONArray(skusJson);
                for (int i = 0; i < array.length(); i++) {
                    String sku = array.optString(i, "");
                    if (!sku.isEmpty() && !skus.contains(sku)) skus.add(sku);
                }
            } catch (Exception error) {
                emitSignal(PURCHASE_FAILED, "", "INVALID_CATALOG", "Malformed SKU list");
                return;
            }
            if (skus.isEmpty()) return;
            List<QueryProductDetailsParams.Product> products = new ArrayList<>();
            for (String sku : skus) {
                products.add(QueryProductDetailsParams.Product.newBuilder()
                        .setProductId(sku)
                        .setProductType(BillingClient.ProductType.INAPP)
                        .build());
            }
            QueryProductDetailsParams params = QueryProductDetailsParams.newBuilder()
                    .setProductList(products)
                    .build();
            client.queryProductDetailsAsync(params, (result, details) -> ui.post(() -> {
                if (result.getResponseCode() != BillingClient.BillingResponseCode.OK) {
                    emitSignal(PURCHASE_FAILED, "", code(result), "Product query failed");
                    return;
                }
                productDetails.clear();
                JSONArray payload = new JSONArray();
                for (ProductDetails detail : details) {
                    productDetails.put(detail.getProductId(), detail);
                    ProductDetails.OneTimePurchaseOfferDetails offer = detail.getOneTimePurchaseOfferDetails();
                    JSONObject item = new JSONObject();
                    try {
                        item.put("sku", detail.getProductId());
                        item.put("formatted_price", offer == null ? "" : offer.getFormattedPrice());
                        item.put("title", detail.getTitle());
                        item.put("description", detail.getDescription());
                        payload.put(item);
                    } catch (Exception ignored) {
                        // A single malformed product must not break the whole catalog.
                    }
                }
                emitSignal(PRODUCTS_LOADED, payload.toString());
            }));
        });
    }

    @UsedByGodot public void launchPurchase(String sku, boolean consumable) {
        ui.post(() -> {
            Activity activity = getActivity();
            if (!ready() || activity == null) {
                emitSignal(PURCHASE_FAILED, sku, "STORE_UNAVAILABLE", "Billing client is not ready");
                return;
            }
            ProductDetails detail = productDetails.get(sku);
            if (detail == null) {
                emitSignal(PURCHASE_FAILED, sku, "UNKNOWN_SKU", "Product details are not loaded");
                return;
            }
            BillingFlowParams flowParams = BillingFlowParams.newBuilder()
                    .setProductDetailsParamsList(Collections.singletonList(
                            BillingFlowParams.ProductDetailsParams.newBuilder()
                                    .setProductDetails(detail)
                                    .build()))
                    .build();
            BillingResult result = client.launchBillingFlow(activity, flowParams);
            if (result.getResponseCode() != BillingClient.BillingResponseCode.OK) {
                emitSignal(PURCHASE_FAILED, sku, code(result), "Billing flow failed");
            }
        });
    }

    @Override public void onPurchasesUpdated(BillingResult result, List<Purchase> purchases) {
        ui.post(() -> {
            if (result.getResponseCode() != BillingClient.BillingResponseCode.OK || purchases == null) {
                if (result.getResponseCode() != BillingClient.BillingResponseCode.USER_CANCELED) {
                    emitSignal(PURCHASE_FAILED, "", code(result), "Purchase update failed");
                }
                return;
            }
            for (Purchase purchase : purchases) {
                if (purchase.getPurchaseState() != Purchase.PurchaseState.PURCHASED) continue;
                String sku = purchase.getProducts().isEmpty() ? "" : purchase.getProducts().get(0);
                if (sku.isEmpty() || purchase.getPurchaseToken().isEmpty()) continue;
                purchasesByToken.put(purchase.getPurchaseToken(), purchase);
                emitSignal(PURCHASE_COMPLETED, sku, purchase.getPurchaseToken(),
                        purchase.getOrderId() == null ? "" : purchase.getOrderId());
            }
        });
    }

    @UsedByGodot public void queryOwnedPurchases() {
        ui.post(() -> {
            if (!ready()) {
                emitSignal(PURCHASE_FAILED, "", "STORE_UNAVAILABLE", "Billing client is not ready");
                return;
            }
            QueryPurchasesParams params = QueryPurchasesParams.newBuilder()
                    .setProductType(BillingClient.ProductType.INAPP)
                    .build();
            client.queryPurchasesAsync(params, (result, purchases) -> ui.post(() -> {
                if (result.getResponseCode() != BillingClient.BillingResponseCode.OK) {
                    emitSignal(PURCHASE_FAILED, "", code(result), "Restore query failed");
                    return;
                }
                JSONArray owned = new JSONArray();
                Set<String> seen = new HashSet<>();
                for (Purchase purchase : purchases) {
                    if (purchase.getPurchaseState() != Purchase.PurchaseState.PURCHASED) continue;
                    purchasesByToken.put(purchase.getPurchaseToken(), purchase);
                    for (String sku : purchase.getProducts()) {
                        if (!seen.contains(sku)) {
                            seen.add(sku);
                            owned.put(sku);
                        }
                    }
                    if (!purchase.isAcknowledged() && !purchase.getProducts().isEmpty()) {
                        // Interrupted purchases are replayed so the vault can dedupe and acknowledge them.
                        emitSignal(PURCHASE_COMPLETED, purchase.getProducts().get(0),
                                purchase.getPurchaseToken(),
                                purchase.getOrderId() == null ? "" : purchase.getOrderId());
                    }
                }
                emitSignal(PURCHASES_RESTORED, owned.toString());
            }));
        });
    }

    @UsedByGodot public void acknowledgeOrConsume(String purchaseToken, boolean consumable) {
        ui.post(() -> {
            if (!ready() || purchaseToken == null || purchaseToken.isEmpty()) return;
            Purchase purchase = purchasesByToken.get(purchaseToken);
            if (consumable) {
                ConsumeParams params = ConsumeParams.newBuilder()
                        .setPurchaseToken(purchaseToken)
                        .build();
                client.consumeAsync(params, (result, token) -> {
                    if (result.getResponseCode() == BillingClient.BillingResponseCode.OK) {
                        purchasesByToken.remove(token);
                    }
                });
            } else if (purchase != null && !purchase.isAcknowledged()) {
                AcknowledgePurchaseParams params = AcknowledgePurchaseParams.newBuilder()
                        .setPurchaseToken(purchaseToken)
                        .build();
                client.acknowledgePurchase(params, result -> {
                    if (result.getResponseCode() == BillingClient.BillingResponseCode.OK) {
                        purchasesByToken.remove(purchaseToken);
                    }
                });
            }
        });
    }

    private static String code(BillingResult result) {
        switch (result.getResponseCode()) {
            case BillingClient.BillingResponseCode.USER_CANCELED: return "USER_CANCELED";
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
