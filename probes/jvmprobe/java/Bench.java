import java.util.*;

/** Game-like micro workloads. Each returns a checksum so the work cannot be skipped. */
public final class Bench {
    record Vec3(double x, double y, double z) {
        Vec3 add(Vec3 o) { return new Vec3(x + o.x, y + o.y, z + o.z); }
        Vec3 scale(double s) { return new Vec3(x * s, y * s, z * s); }
    }
    interface Block { int light(int x, int y, int z); }
    static final class Air implements Block { public int light(int x, int y, int z) { return 15; } }
    static final class Stone implements Block { public int light(int x, int y, int z) { return (x ^ y ^ z) & 3; } }
    static final class Torch implements Block { public int light(int x, int y, int z) { return 14 - ((x + z) & 1); } }

    static long alloc(int n) {            // short-lived vector objects, like entity physics
        Vec3 p = new Vec3(0, 64, 0), v = new Vec3(0.1, -0.08, 0.05);
        for (int i = 0; i < n; i++) { p = p.add(v.scale(0.98)); if (p.y < 0) p = new Vec3(p.x, 64, p.z); }
        return (long) (p.x * 1000 + p.y * 10 + p.z);
    }
    static long hashmap(int n) {          // block-position keyed maps
        HashMap<Long, Integer> m = new HashMap<>();
        for (int i = 0; i < n; i++) m.put(((long) (i & 1023) << 32) | (i >>> 10), i);
        long s = 0;
        for (int i = 0; i < n; i++) s += m.getOrDefault(((long) (i & 1023) << 32) | (i >>> 10), 0);
        return s + m.size();
    }
    static long matrix(int n) {           // 4x4 float transforms
        float[] a = new float[16], b = new float[16], c = new float[16];
        for (int i = 0; i < 16; i++) { a[i] = i * 0.01f; b[i] = 1 - i * 0.02f; }
        for (int k = 0; k < n; k++) {
            for (int r = 0; r < 4; r++) for (int col = 0; col < 4; col++) {
                float s = 0; for (int i = 0; i < 4; i++) s += a[r * 4 + i] * b[i * 4 + col]; c[r * 4 + col] = s * 0.25f;
            }
            float[] t = a; a = c; c = t;
            a[k & 15] += 0.001f;
        }
        long h = 0; for (float f : a) h = h * 31 + Float.floatToIntBits(f); return h;
    }
    static long virtualCalls(int n) {     // megamorphic interface dispatch
        Block[] blocks = { new Air(), new Stone(), new Torch() };
        long s = 0;
        for (int i = 0; i < n; i++) s += blocks[i % 3].light(i & 15, i >> 4 & 255, i >> 12 & 15);
        return s;
    }
    static long chunkScan(int passes) {   // 16x384x16 section-like array, neighbor reads (lighting/meshing)
        final int W = 16, H = 384; short[] data = new short[W * H * W];
        for (int i = 0; i < data.length; i++) data[i] = (short) ((i * 31) & 7);
        long s = 0;
        for (int p = 0; p < passes; p++)
            for (int y = 1; y < H - 1; y++) for (int z = 1; z < W - 1; z++) for (int x = 1; x < W - 1; x++) {
                int i = (y * W + z) * W + x;
                if (data[i] != 0 && (data[i + 1] == 0 || data[i - 1] == 0 || data[i + W] == 0 || data[i - W] == 0
                        || data[i + W * W] == 0 || data[i - W * W] == 0)) s++;
            }
        return s;
    }
    static long strings(int n) {          // chat/log/formatting style string work
        long s = 0; StringBuilder sb = new StringBuilder();
        for (int i = 0; i < n; i++) { sb.setLength(0); sb.append("chunk[").append(i & 31).append(',').append(i >> 5).append(']'); s += sb.toString().hashCode(); }
        return s;
    }
    static long sorting(int n) {          // entity sorting by distance, boxed comparisons
        Random r = new Random(42); ArrayList<Integer> l = new ArrayList<>(n);
        for (int i = 0; i < n; i++) l.add(r.nextInt(1_000_000));
        l.sort(Comparator.naturalOrder());
        return l.get(n / 2) + l.get(0);
    }

    /** Runs every workload twice (warm-up, then timed) and returns one report line per workload. */
    public static List<String> run() {
        String[] names = { "alloc", "hashmap", "matrix", "virtualCalls", "chunkScan", "strings", "sorting" };
        int[] sizes = { 1_000_000, 200_000, 100_000, 3_000_000, 4, 200_000, 200_000 };
        List<String> out = new ArrayList<>();
        double total = 0;
        for (int w = 0; w < names.length; w++) {
            run(w, sizes[w] / 10 + 1);
            long t0 = System.nanoTime();
            long check = run(w, sizes[w]);
            double ms = (System.nanoTime() - t0) / 1e6;
            total += ms;
            out.add(String.format("bench %-12s n=%-9d %9.1f ms  check=%d", names[w], sizes[w], ms, check));
        }
        out.add(String.format("bench TOTAL %.1f ms", total));
        return out;
    }
    static long run(int w, int n) {
        return switch (w) {
            case 0 -> alloc(n); case 1 -> hashmap(n); case 2 -> matrix(n); case 3 -> virtualCalls(n);
            case 4 -> chunkScan(n); case 5 -> strings(n); default -> sorting(n);
        };
    }
    public static void main(String[] args) { run().forEach(System.out::println); }
}
