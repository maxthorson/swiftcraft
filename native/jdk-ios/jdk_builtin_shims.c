// Built-in (JEP 178) entry points the static iOS JDK is missing. Every other JDK native library in the
// static image defines JNI_OnLoad_<name>; libfallbackLinker does not, so System.loadLibrary("fallbackLinker")
// fails, LibFallback.SUPPORTED is false and java.lang.foreign reports "Platform does not support native
// linker". Its natives are already linked into the executable; this only marks the library as built in.
#include <jni.h>

JNIEXPORT jint JNICALL JNI_OnLoad_fallbackLinker(JavaVM *vm, void *reserved) { return JNI_VERSION_1_8; }
