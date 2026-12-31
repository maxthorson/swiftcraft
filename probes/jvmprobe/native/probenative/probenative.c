// Minimal JNI library shipped as an embedded, signed dynamic framework.
// Tests whether the static iOS JDK can System.load() a bundled framework binary,
// which is how LWJGL loads liblwjgl, SDL3, MoltenVK, etc.
#include <jni.h>
#include <dlfcn.h>

JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM *vm, void *reserved) { return JNI_VERSION_21; }

JNIEXPORT jint JNICALL Java_FrameworkProbe_add(JNIEnv *env, jclass cls, jint a, jint b) { return a + b; }

// Also checks dlopen/dlsym by name from inside the framework, as LWJGL does for SDL/Vulkan entry points.
JNIEXPORT jboolean JNICALL Java_FrameworkProbe_canDlsymSelf(JNIEnv *env, jclass cls) {
    void *h = dlopen(NULL, RTLD_NOW);
    return h && dlsym(h, "Java_FrameworkProbe_add") ? JNI_TRUE : JNI_FALSE;
}
