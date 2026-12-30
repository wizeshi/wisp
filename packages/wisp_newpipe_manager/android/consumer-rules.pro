# Suppress missing desktop-JDK java.beans classes referenced by Rhino's
# JavaToJSONConverters.BEAN converter (not available in the Android runtime).
-dontwarn java.beans.BeanDescriptor
-dontwarn java.beans.BeanInfo
-dontwarn java.beans.IntrospectionException
-dontwarn java.beans.Introspector
-dontwarn java.beans.PropertyDescriptor

# Keep Mozilla Rhino runtime classes loaded reflectively by string name in
# ScriptRuntime.initSafeStandardObjects() / RegExp / TypedArrays (used by
# NewPipeExtractor JS evaluation). Deliberately excludes
# org.mozilla.javascript.engine.** (rhino-engine / javax.script).
-keep class org.mozilla.javascript.* { *; }
-keep class org.mozilla.javascript.regexp.** { *; }
-keep class org.mozilla.javascript.typedarrays.** { *; }
-keep class org.mozilla.javascript.jdk18.** { *; }
