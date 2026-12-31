import java.util.*;

/** Measures how deep Java recursion gets under Zero for given thread stack sizes (Zero recurses on the C stack). */
public final class StackProbe {
    static int depth;
    // A frame with a few locals and an object argument, closer to real code than an empty method.
    static long recurse(Object o, long a, int b) { depth++; long x = a * 31 + b; return recurse(o, x, b + 1) + x; }

    static int maxDepth(long stackBytes) throws InterruptedException {
        int[] result = new int[1];
        Thread t = new Thread(null, () -> {
            depth = 0;
            try { recurse(new Object(), 1, 0); } catch (StackOverflowError e) { result[0] = depth; }
        }, "stack-probe", stackBytes);
        t.start(); t.join();
        return result[0];
    }

    public static List<String> run() {
        List<String> out = new ArrayList<>();
        try {
            for (long mb : new long[] {1, 2, 4, 16}) {
                int d = maxDepth(mb << 20);
                out.add(String.format("stack %2d MB thread: max depth %d (~%d bytes/frame)", mb, d, d == 0 ? 0 : (mb << 20) / d));
            }
        } catch (Throwable t) { out.add("stack probe FAIL " + t); }
        return out;
    }
}
