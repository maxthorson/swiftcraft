// Entry points that let the statically linked JDK treat LWJGL's JNI libraries as built-in
// (JEP 178): System.loadLibrary("lwjgl") finds JNI_OnLoad_lwjgl in the executable instead of
// opening a file. Built-in libraries must report JNI 1.8 or newer.
#include <jni.h>

jint lwjgl_core_JNI_OnLoad(JavaVM *vm, void *reserved);  // LWJGL's JNI_OnLoad, renamed at compile time

JNIEXPORT jint JNICALL JNI_OnLoad_lwjgl(JavaVM *vm, void *reserved) {
    jint v = lwjgl_core_JNI_OnLoad(vm, reserved);
    return v < 0 ? v : JNI_VERSION_1_8;
}
JNIEXPORT jint JNICALL JNI_OnLoad_lwjgl_stb(JavaVM *vm, void *reserved) { return JNI_VERSION_1_8; }
JNIEXPORT jint JNICALL JNI_OnLoad_lwjgl_vma(JavaVM *vm, void *reserved) { return JNI_VERSION_1_8; }
JNIEXPORT jint JNICALL JNI_OnLoad_lwjgl_opengl(JavaVM *vm, void *reserved) { return JNI_VERSION_1_8; }
