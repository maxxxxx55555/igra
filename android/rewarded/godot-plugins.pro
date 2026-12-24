# Godot loads these classes from AndroidManifest.xml and discovers methods at runtime.
-keepattributes RuntimeVisibleAnnotations
-keep @interface org.godotengine.godot.plugin.UsedByGodot
-keep class com.maxsimkasky.laststreetlight.ads.MapRewardAds {
    public <init>(org.godotengine.godot.Godot);
    @org.godotengine.godot.plugin.UsedByGodot <methods>;
}
-keep class com.maxsimkasky.laststreetlight.billing.PlayStoreBilling {
    public <init>(org.godotengine.godot.Godot);
    @org.godotengine.godot.plugin.UsedByGodot <methods>;
}
