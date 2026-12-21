# Google ML Kit Text Recognition (Latin bundled; other scripts optional)
-keep class com.google.mlkit.** { *; }
-dontwarn com.google.mlkit.**

-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
-dontwarn com.google.mlkit.vision.text.latin.**

# Google Play Services & Play Core (Flutter deferred components / location / ML Kit)
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.android.gms.**
-keep class com.google.android.play.core.** { *; }
-dontwarn com.google.android.play.core.**

# Component discovery & annotations referenced by ML Kit / Play Services
-keep class * implements com.google.firebase.components.ComponentRegistrar {
    public <init>();
}
-dontwarn javax.annotation.**
-dontwarn javax.inject.**
-dontwarn com.google.errorprone.annotations.**
-dontwarn org.codehaus.mojo.animal_sniffer.**

# Flutter embedding & plugins
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.embedding.** { *; }
