# LiteRT-LM / MediaPipe call back into Kotlin/Java classes (getters, ctors) via JNI.
# R8 sees no Kotlin caller and strips them -> NoSuchMethodError (SamplerConfig.getTopK) + SIGABRT.
-keep class com.google.ai.edge.litertlm.** { *; }
-keepclassmembers class com.google.ai.edge.litertlm.** { *; }
-keep class com.google.mediapipe.** { *; }
-keep class com.google.ai.edge.** { *; }
-dontwarn com.google.ai.edge.**
-dontwarn com.google.mediapipe.**
