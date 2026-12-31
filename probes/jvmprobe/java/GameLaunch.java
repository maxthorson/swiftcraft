import java.lang.management.*;
import java.lang.reflect.Method;
import java.nio.file.*;
import java.util.*;

/**
 * Launches the staged Minecraft client on the current thread (the iOS main thread under the SDL host), with a
 * watchdog that reports progress and where the main thread is, every 10 s, to the probe log.
 * Reads ${swiftcraft.game.root}/launch/{game-args.txt, main-class.txt} written by tools/mklaunch.py.
 */
public final class GameLaunch {
    static final long T0 = System.nanoTime();

    static double uptime() { return (System.nanoTime() - T0) / 1e9; }

    public static List<String> run() {
        List<String> out = new ArrayList<>();
        String root = System.getProperty("swiftcraft.game.root");
        Path launch = Paths.get(root, "launch");
        try {
            List<String> args = new ArrayList<>();
            for (String a : Files.readAllLines(launch.resolve("game-args.txt"))) args.add(a.replace("${root}", root));
            String mainClass = Files.readAllLines(launch.resolve("main-class.txt")).get(0).trim();
            Files.createDirectories(Paths.get(root, "instance"));
            Probe.nativeReport("game: main=" + mainClass + " args=" + String.join(" ", args).replace(root, "<root>"));
            startWatchdog(Thread.currentThread(), Paths.get(System.getProperty("swiftcraft.docs"), "game-threads.txt"));
            Method main = Class.forName(mainClass).getMethod("main", String[].class);
            Probe.nativeReport(String.format("game: invoking %s.main at t=%.1fs", mainClass, uptime()));
            main.invoke(null, (Object) args.toArray(new String[0]));
            out.add(String.format("game: main returned normally at t=%.1fs", uptime()));
        } catch (Throwable t) {
            Throwable cause = t instanceof java.lang.reflect.InvocationTargetException && t.getCause() != null ? t.getCause() : t;
            out.add(String.format("game: FAIL at t=%.1fs %s", uptime(), cause));
            System.err.println("== game"); cause.printStackTrace();
        }
        return out;
    }

    static void startWatchdog(Thread main, Path dumpFile) {
        Thread w = new Thread(() -> {
            MemoryMXBean mem = ManagementFactory.getMemoryMXBean();
            ThreadMXBean threads = ManagementFactory.getThreadMXBean();
            while (true) {
                try { Thread.sleep(10_000); } catch (InterruptedException e) { return; }
                try {
                    MemoryUsage heap = mem.getHeapMemoryUsage();
                    StackTraceElement[] st = main.getStackTrace();
                    StringBuilder top = new StringBuilder();
                    for (int i = 0; i < Math.min(6, st.length); i++) top.append(i == 0 ? "" : " <- ").append(st[i].getClassName())
                            .append('.').append(st[i].getMethodName());
                    Probe.nativeReport(String.format("watchdog t=%.0fs heap=%dM/%dM threads=%d main=%s depth=%d top=%s",
                            uptime(), heap.getUsed() >> 20, heap.getMax() >> 20, threads.getThreadCount(), main.getState(), st.length, top));
                    StringBuilder dump = new StringBuilder(String.format("t=%.0fs%n", uptime()));
                    for (Map.Entry<Thread, StackTraceElement[]> e : Thread.getAllStackTraces().entrySet()) {
                        dump.append('"').append(e.getKey().getName()).append("\" ").append(e.getKey().getState()).append('\n');
                        for (StackTraceElement f : e.getValue()) dump.append("    at ").append(f).append('\n');
                    }
                    Files.writeString(dumpFile, dump);
                } catch (Throwable t) {
                    Probe.nativeReport("watchdog error " + t);
                }
            }
        }, "swiftcraft-watchdog");
        w.setDaemon(true);
        w.start();
    }
}
