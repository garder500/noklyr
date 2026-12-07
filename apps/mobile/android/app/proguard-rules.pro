# LiteRT-LM / MediaPipe call back into Kotlin/Java classes (getters, ctors) via JNI.
# R8 sees no Kotlin caller and strips them -> NoSuchMethodError (SamplerConfig.getTopK) + SIGABRT.
-keep class com.google.ai.edge.litertlm.** { *; }
-keepclassmembers class com.google.ai.edge.litertlm.** { *; }
-keep class com.google.mediapipe.** { *; }
-keep class com.google.ai.edge.** { *; }
-dontwarn com.google.ai.edge.**
-dontwarn com.google.mediapipe.**

# ML Kit (text recognition, language-id, translate, entity extraction, barcode)
# resolves components/native bindings reflectively. Minified release builds
# failed with NPE "Object.getClass() on a null object reference" in OCR and
# language-id silently returned "und".
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_** { *; }
-keep class com.google.android.odml.** { *; }
-keep class com.google.android.gms.vision.** { *; }
-keep class com.google.android.gms.common.internal.** { *; }
-keep class com.google.firebase.components.** { *; }
-dontwarn com.google.mlkit.**
-dontwarn com.google.android.gms.internal.mlkit_**

# sherpa-onnx (offline Whisper): Kotlin config/result classes read by JNI.
-keep class com.k2fsa.sherpa.onnx.** { *; }
-dontwarn com.k2fsa.sherpa.onnx.**

# Google Play In-App Updates
-keep class com.google.android.play.core.appupdate.** { *; }
-keep class com.google.android.play.core.install.** { *; }
-dontwarn com.google.android.play.core.**
