import java.util.*;

/** Loads a JNI library from an embedded framework by absolute path, the way LWJGL's Library.loadSystem does. */
public final class FrameworkProbe {
    static native int add(int a, int b);
    static native boolean canDlsymSelf();

    public static List<String> run() {
        List<String> out = new ArrayList<>();
        String path = System.getProperty("swiftcraft.frameworks") + "/ProbeNative.framework/ProbeNative";
        try {
            long t0 = System.nanoTime();
            System.load(path);
            out.add(String.format("framework System.load OK in %.1f ms: %s", (System.nanoTime() - t0) / 1e6, path));
            out.add("framework add(2,40)=" + add(2, 40) + " dlsymSelf=" + canDlsymSelf());
        } catch (Throwable t) {
            out.add("framework System.load FAIL " + t);
        }
        return out;
    }
}
