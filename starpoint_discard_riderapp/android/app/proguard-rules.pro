# Flutter and its plugins are reflected into from the engine.
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**

# flutter_local_notifications resolves scheduled notification classes by name.
-keep class com.dexterous.** { *; }
-dontwarn com.dexterous.**
