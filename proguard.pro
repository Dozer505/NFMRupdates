# ProGuard configuration for the pure-Java (unsupported-platform) build.
# Lives in THIS repo (NFMRupdates); the build copies it into the game
# checkout (game/proguard.pro) because ProGuard resolves the relative
# -injars/-outjars below against the config file's own directory.
#
# Design choices, driven by this codebase:
#  -dontshrink/-dontoptimize: the game's giant methods (GameSparker.run,
#   Madness.drive, ...) and reflection-heavy paths make shrinking/optimizing
#   a correctness risk for zero size benefit that matters here. Obfuscation
#   (renaming) is the goal, not minimization.
#  jasypt is excluded from the injars below: no game code references
#   it (SaveTransfer uses javax.crypto directly), and its servlet/ICU classes
#   only add unresolved-reference noise.
#  -keep jouvieje.**/org.jdesktop.**: NativeBass is JNI — native method
#   names are derived from class+method names, renaming breaks binding.
#  -keepclasseswithmembernames native methods: belt-and-braces for any
#   current/future JNI declarations in app classes.
# Class.forName uses in the game name only JDK classes (com.sun.management.*),
# which are library classes and never renamed.
-injars target/nfm.jar
-injars target/libs/nativebass-1.0.jar
-injars target/libs/nativebass-examples-1.0.jar
-injars target/libs/dragshotmod-1.0.jar
-injars target/libs/logmaster-rev5.jar
-injars target/libs/easyogg-1.0.jar
-injars target/libs/javamod-1.0.jar
-injars target/libs/jlayer-1.0.1.jar
-injars target/libs/jogg-0.0.7.jar
-injars target/libs/jorbis-0.0.15.jar
-injars target/libs/startup2-1.0.jar
-outjars dist/java-stage/NFMR.jar

-dontshrink
-dontoptimize
-allowaccessmodification

-keepattributes Exceptions,InnerClasses,Signature,RuntimeVisibleAnnotations,RuntimeInvisibleAnnotations,SourceFile

# (package-private class — a `public class` spec would not match it.)
-keep class RunApp {
    public static void main(java.lang.String[]);
}

# JNI libraries: class/method names are part of the native ABI.
-keep class jouvieje.** { *; }
-keep class org.jdesktop.** { *; }

# Any class declaring native methods keeps its name (JNI binding).
-keepclasseswithmembernames class * {
    native <methods>;
}

# Serialization (RunApp/GameSparker/xtGraphics carry explicit serialVersionUIDs).
-keepclassmembers class * implements java.io.Serializable {
    static final long serialVersionUID;
    private static final java.io.ObjectStreamField[] serialPersistentFields;
    private void writeObject(java.io.ObjectOutputStream);
    private void readObject(java.io.ObjectInputStream);
    java.lang.Object readObjectNoData();
}

# Runtime-only references to JDK-internal management classes.
-dontwarn java.**
-dontwarn com.sun.management.**
-dontwarn sun.**
-dontwarn jdk.internal.**
-ignorewarnings
