import java.util.*;
import java.nio.*;
import org.lwjgl.PointerBuffer;
import org.lwjgl.Version;
import org.lwjgl.system.*;
import org.lwjgl.vulkan.*;
import static org.lwjgl.sdl.SDLError.*;
import static org.lwjgl.sdl.SDLInit.*;
import static org.lwjgl.sdl.SDLVersion.*;
import static org.lwjgl.sdl.SDLVideo.*;
import static org.lwjgl.sdl.SDLVulkan.*;
import static org.lwjgl.system.MemoryStack.*;
import static org.lwjgl.vulkan.VK10.*;

/**
 * The 26.3 client's platform path on iOS: LWJGL core (statically linked, loaded as a built-in JNI library),
 * SDL3 and MoltenVK (embedded frameworks loaded by LWJGL/SDL), a Vulkan instance, a window and a surface.
 * Runs on the JVM's own thread, not the UIKit main thread, to see what SDL allows there.
 */
public final class LwjglProbe {
    interface Step { String run() throws Throwable; }

    static boolean step(List<String> out, String name, Step s) {
        try { out.add("lwjgl " + name + ": OK " + s.run()); return true; }
        catch (Throwable t) { out.add("lwjgl " + name + ": FAIL " + t); System.err.println("== " + name); t.printStackTrace(); return false; }
    }

    public static List<String> run() {
        List<String> out = new ArrayList<>();
        String fw = System.getProperty("swiftcraft.frameworks");
        String sdlPath = fw + "/SDL3.framework/SDL3", mvkPath = fw + "/MoltenVK.framework/MoltenVK";
        Configuration.SDL_LIBRARY_NAME.set(sdlPath);
        Configuration.VULKAN_LIBRARY_NAME.set(mvkPath);

        if (!step(out, "core", () -> Version.getVersion() + " platform=" + Platform.get() + " arch=" + Platform.getArchitecture()
                + " pointer=" + Pointer.POINTER_SIZE)) return out;
        if (!step(out, "sdl-load", () -> { int v = SDL_GetVersion(); return "SDL " + v / 1000000 + "." + v / 1000 % 1000 + "." + v % 1000
                + " sdlIsMainThread=" + SDL_IsMainThread(); })) return out;
        step(out, "call-cost", () -> {
            final int n = 200_000;
            long sink = 0;
            for (int i = 0; i < n / 10; i++) sink += org.lwjgl.sdl.SDLTimer.SDL_GetTicks();   // warm-up
            long t0 = System.nanoTime();
            for (int i = 0; i < n; i++) sink += org.lwjgl.sdl.SDLTimer.SDL_GetTicks();
            double ns = (System.nanoTime() - t0) / (double) n;
            String jniClass = String.valueOf(org.lwjgl.system.JNI.class.getProtectionDomain().getCodeSource().getLocation());
            return String.format("mode=%s SDL_GetTicks %.0f ns/call (n=%d, sink=%d) multiRelease=%s",
                    System.getProperty("swiftcraft.lwjgl.mode"), ns, n, sink > 0 ? 1 : 0, System.getProperty("jdk.util.jar.enableMultiRelease"));
        });
        step(out, "java-foreign", () -> {
            var linker = java.lang.foreign.Linker.nativeLinker();
            var strlen = linker.downcallHandle(linker.defaultLookup().find("strlen").orElseThrow(),
                    java.lang.foreign.FunctionDescriptor.of(java.lang.foreign.ValueLayout.JAVA_LONG, java.lang.foreign.ValueLayout.ADDRESS));
            try (var arena = java.lang.foreign.Arena.ofConfined()) {
                return "linker=" + linker.getClass().getSimpleName() + " strlen(\"swiftcraft\")=" + (long) strlen.invokeExact(arena.allocateFrom("swiftcraft"));
            }
        });
        if (!Boolean.getBoolean("swiftcraft.sdl.video")) { out.add("lwjgl sdl-video: skipped (needs main thread; run 11)"); return out; }
        step(out, "sdl-set-main-ready", () -> { org.lwjgl.sdl.SDLMain.SDL_SetMainReady(); return "done"; });
        if (!step(out, "sdl-init-video", () -> { if (!SDL_Init(SDL_INIT_VIDEO)) throw new IllegalStateException(SDL_GetError()); return "driver=" + SDL_GetCurrentVideoDriver(); })) return out;
        if (!step(out, "sdl-vulkan-load", () -> { if (!SDL_Vulkan_LoadLibrary(mvkPath)) throw new IllegalStateException(SDL_GetError()); return mvkPath.substring(mvkPath.lastIndexOf("Frameworks")); })) return out;

        long[] window = new long[1];
        int[] pixels = new int[2];
        VkPhysicalDevice[] physical = new VkPhysicalDevice[1];
        long[] surfaceOut = new long[1];
        if (!step(out, "sdl-window", () -> {
            window[0] = SDL_CreateWindow("Swiftcraft probe", 0, 0, SDL_WINDOW_VULKAN | SDL_WINDOW_FULLSCREEN | SDL_WINDOW_HIGH_PIXEL_DENSITY);
            if (window[0] == 0) throw new IllegalStateException(SDL_GetError());
            try (MemoryStack s = stackPush()) {
                IntBuffer w = s.mallocInt(1), h = s.mallocInt(1);
                SDL_GetWindowSizeInPixels(window[0], w, h);
                pixels[0] = w.get(0); pixels[1] = h.get(0);
                return "pixels=" + w.get(0) + "x" + h.get(0);
            }
        })) return out;

        VkInstance[] instance = new VkInstance[1];
        if (!step(out, "vk-instance", () -> {
            // LWJGL's SDLVulkan.SDL_Vulkan_LoadLibrary already initializes VK from SDL's vkGetInstanceProcAddr.
            boolean preCreated = true;
            try { VK.getFunctionProvider(); } catch (IllegalStateException notYet) { preCreated = false; VK.create(); }
            try (MemoryStack s = stackPush()) {
                PointerBuffer sdlExts = SDL_Vulkan_GetInstanceExtensions();
                if (sdlExts == null) throw new IllegalStateException(SDL_GetError());
                // Only request what the implementation offers (MoltenVK used directly, without the Vulkan loader).
                IntBuffer cnt = s.mallocInt(1);
                vkEnumerateInstanceExtensionProperties((ByteBuffer) null, cnt, null);
                VkExtensionProperties.Buffer availExt = VkExtensionProperties.malloc(cnt.get(0), s);
                vkEnumerateInstanceExtensionProperties((ByteBuffer) null, cnt, availExt);
                Set<String> available = new TreeSet<>();
                for (VkExtensionProperties e : availExt) available.add(e.extensionNameString());
                List<String> names = new ArrayList<>();
                for (int i = sdlExts.position(); i < sdlExts.limit(); i++) names.add(MemoryUtil.memUTF8(sdlExts.get(i)));
                boolean portabilityEnum = available.contains(KHRPortabilityEnumeration.VK_KHR_PORTABILITY_ENUMERATION_EXTENSION_NAME);
                if (portabilityEnum) names.add(KHRPortabilityEnumeration.VK_KHR_PORTABILITY_ENUMERATION_EXTENSION_NAME);
                List<String> missing = new ArrayList<>();
                for (String nme : names) if (!available.contains(nme)) missing.add(nme);
                if (!missing.isEmpty()) throw new IllegalStateException("instance extensions missing " + missing + " available=" + available);
                PointerBuffer exts = s.mallocPointer(names.size());
                for (String nme : names) exts.put(s.UTF8(nme));
                exts.flip();
                VkApplicationInfo app = VkApplicationInfo.calloc(s).sType$Default().pApplicationName(s.UTF8("swiftcraft-probe"))
                        .apiVersion(VK.getInstanceVersionSupported());
                VkInstanceCreateInfo ci = VkInstanceCreateInfo.calloc(s).sType$Default().pApplicationInfo(app)
                        .ppEnabledExtensionNames(exts).flags(portabilityEnum ? KHRPortabilityEnumeration.VK_INSTANCE_CREATE_ENUMERATE_PORTABILITY_BIT_KHR : 0);
                PointerBuffer p = s.mallocPointer(1);
                int r = vkCreateInstance(ci, null, p);
                if (r != VK_SUCCESS) throw new IllegalStateException("vkCreateInstance=" + r);
                instance[0] = new VkInstance(p.get(0), ci);
                int v = VK.getInstanceVersionSupported();
                return "vkCreatedBySDL=" + preCreated + " loaderApi=" + VK_API_VERSION_MAJOR(v) + "." + VK_API_VERSION_MINOR(v) + "." + VK_API_VERSION_PATCH(v) + " exts=" + names + " available=" + available.size();
            }
        })) return out;

        step(out, "vk-device", () -> {
            try (MemoryStack s = stackPush()) {
                IntBuffer n = s.mallocInt(1);
                vkEnumeratePhysicalDevices(instance[0], n, null);
                PointerBuffer devs = s.mallocPointer(n.get(0));
                vkEnumeratePhysicalDevices(instance[0], n, devs);
                VkPhysicalDevice pd = new VkPhysicalDevice(devs.get(0), instance[0]);
                physical[0] = pd;
                VkPhysicalDeviceProperties props = VkPhysicalDeviceProperties.malloc(s);
                vkGetPhysicalDeviceProperties(pd, props);
                vkEnumerateDeviceExtensionProperties(pd, (ByteBuffer) null, n, null);
                int a = props.apiVersion();
                return "devices=" + devs.remaining() + " name=" + props.deviceNameString() + " api=" + VK_API_VERSION_MAJOR(a) + "."
                        + VK_API_VERSION_MINOR(a) + "." + VK_API_VERSION_PATCH(a) + " deviceExts=" + n.get(0)
                        + " maxImage2D=" + props.limits().maxImageDimension2D();
            }
        });

        step(out, "sdl-vulkan-surface", () -> {
            try (MemoryStack s = stackPush()) {
                LongBuffer surface = s.mallocLong(1);
                if (!SDL_Vulkan_CreateSurface(window[0], instance[0], null, surface)) throw new IllegalStateException(SDL_GetError());
                surfaceOut[0] = surface.get(0);
                return "surface=0x" + Long.toHexString(surface.get(0));
            }
        });
        if (physical[0] != null) out.addAll(VulkanCapsProbe.run(physical[0]));
        if (surfaceOut[0] != 0 && physical[0] != null) out.addAll(VulkanClearProbe.run(instance[0], physical[0], surfaceOut[0], pixels[0], pixels[1]));
        return out;
    }
}
