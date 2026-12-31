import java.util.*;
import java.util.function.Supplier;

/** Touches one API from each JDK module the Minecraft 26.3 client depends on; reports OK or the failure. */
public final class ModuleSmoke {
    static void check(List<String> out, String name, Supplier<Object> body) {
        try { out.add("module " + name + ": OK " + body.get()); }
        catch (Throwable t) { out.add("module " + name + ": FAIL " + t); }
    }
    public static List<String> run() {
        List<String> out = new ArrayList<>();
        check(out, "java.desktop/sound", () -> new javax.sound.sampled.AudioFormat(44100f, 16, 2, true, false));
        check(out, "java.desktop/headless", () -> "headless=" + java.awt.GraphicsEnvironment.isHeadless());
        check(out, "java.management", () -> {
            var mem = java.lang.management.ManagementFactory.getMemoryMXBean().getHeapMemoryUsage();
            int threads = java.lang.management.ManagementFactory.getThreadMXBean().getThreadCount();
            return "heapUsed=" + (mem.getUsed() >> 20) + "MB threads=" + threads;
        });
        check(out, "java.net.http", () -> java.net.http.HttpClient.newHttpClient().version());
        check(out, "java.naming/dns", () -> {
            var env = new Hashtable<String, String>();
            env.put("java.naming.factory.initial", "com.sun.jndi.dns.DnsContextFactory");
            try { return new javax.naming.directory.InitialDirContext(env).getClass().getSimpleName(); }
            catch (javax.naming.NamingException e) { throw new RuntimeException(e); }
        });
        check(out, "java.xml", () -> {
            try {
                var doc = javax.xml.parsers.DocumentBuilderFactory.newInstance().newDocumentBuilder()
                        .parse(new java.io.ByteArrayInputStream("<a><b/></a>".getBytes()));
                return "root=" + doc.getDocumentElement().getTagName();
            } catch (Exception e) { throw new RuntimeException(e); }
        });
        check(out, "jdk.jfr", () -> "available=" + jdk.jfr.FlightRecorder.isAvailable());
        check(out, "java.prefs", () -> java.util.prefs.Preferences.userRoot().name().isEmpty() ? "root" : "?");
        check(out, "jdk.zipfs", () -> java.nio.file.spi.FileSystemProvider.installedProviders().stream()
                .map(java.nio.file.spi.FileSystemProvider::getScheme).toList());
        check(out, "java.security/TLS", () -> {
            try { return javax.net.ssl.SSLContext.getDefault().getProtocol(); }
            catch (Exception e) { throw new RuntimeException(e); }
        });
        check(out, "jdk.localedata", () -> String.format(Locale.GERMANY, "%,.2f", 1234567.891));
        return out;
    }
}
