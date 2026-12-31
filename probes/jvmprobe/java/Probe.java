// Java probe: proves a Java 25 (class major 69) program runs in the bundled
// interpreter, calls a statically linked native method, and drives a Metal frame.
public final class Probe {
    static native void nativeReport(String message);  // thread-safe (host serializes)
    static native void nativeSetClearColor(float r, float g, float b);

    record Point(int x, int y) {}

    public static void main(String[] args) throws Exception {
        String docs = System.getProperty("swiftcraft.docs");
        System.setOut(new java.io.PrintStream(new java.io.FileOutputStream(docs + "/java-stdout.log"), true));
        System.setErr(new java.io.PrintStream(new java.io.FileOutputStream(docs + "/java-stderr.log"), true));
        Object o = new Point(3, 4);
        String pattern = switch (o) {                       // record patterns (Java 21+)
            case Point(int x, int y) -> "len2=" + (x * x + y * y);
            default -> "?";
        };
        long t0 = System.nanoTime(), sum = 0;
        for (int i = 0; i < 10_000_000; i++) sum += i ^ (i >>> 3);
        double loopMs = (System.nanoTime() - t0) / 1e6;

        nativeReport("java.version=" + System.getProperty("java.version")
                + " vm=" + System.getProperty("java.vm.name") + " " + System.getProperty("java.vm.info")
                + " feature=" + Runtime.version().feature()
                + " " + pattern + " loop10M=" + String.format("%.1f", loopMs) + "ms sum=" + sum);
        nativeSetClearColor(0.10f, 0.60f, 0.30f);
        String suite = System.getProperty("swiftcraft.suite", "full");
        nativeReport("suite=" + suite + " host=" + System.getProperty("swiftcraft.host"));
        if (suite.equals("full")) {
            for (String line : FrameworkProbe.run()) nativeReport(line);
            for (String line : StackProbe.run()) nativeReport(line);
        }
        if (suite.equals("game")) {
            for (String line : GameLaunch.run()) nativeReport(line);
            return;
        }
        for (String line : LwjglProbe.run()) nativeReport(line);
        if (suite.equals("full")) {
            for (String line : ModuleSmoke.run()) nativeReport(line);
            for (String line : Bench.run()) nativeReport(line);
        }
    }
}
