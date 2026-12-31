import java.nio.*;
import java.util.*;
import org.lwjgl.system.MemoryStack;
import org.lwjgl.vulkan.*;
import static org.lwjgl.system.MemoryStack.stackPush;
import static org.lwjgl.vulkan.VK10.*;
import static org.lwjgl.vulkan.VK11.*;

/**
 * Checks, on the running GPU, every extension and feature the 26.3 client's Vulkan backend tests
 * (VulkanFeatureSets: "Minecraft base required", "Vulkan Portability Subset", plus the optional sets).
 * Mirrors the names only; the authoritative check is the game's own.
 */
public final class VulkanCapsProbe {
    static final String[] REQUIRED_EXTS = { "VK_KHR_dynamic_rendering", "VK_KHR_push_descriptor", "VK_KHR_synchronization2",
            "VK_EXT_vertex_attribute_divisor", "VK_KHR_swapchain" };
    static final String[] OPTIONAL_EXTS = { "VK_KHR_portability_subset", "VK_EXT_multi_draw", "VK_EXT_calibrated_timestamps",
            "VK_AMD_buffer_marker", "VK_NV_device_diagnostic_checkpoints", "VK_KHR_vertex_attribute_divisor" };

    public static List<String> run(VkPhysicalDevice pd) {
        List<String> out = new ArrayList<>();
        try (MemoryStack s = stackPush()) {
            IntBuffer n = s.mallocInt(1);
            vkEnumerateDeviceExtensionProperties(pd, (ByteBuffer) null, n, null);
            VkExtensionProperties.Buffer avail = VkExtensionProperties.malloc(n.get(0), s);
            vkEnumerateDeviceExtensionProperties(pd, (ByteBuffer) null, n, avail);
            Map<String, Integer> exts = new TreeMap<>();
            for (VkExtensionProperties e : avail) exts.put(e.extensionNameString(), e.specVersion());

            List<String> missing = new ArrayList<>();
            StringBuilder ex = new StringBuilder();
            for (String e : REQUIRED_EXTS) { boolean ok = exts.containsKey(e); if (!ok) missing.add(e); ex.append(e).append('=').append(ok ? "Y" : "N").append(' '); }
            out.add("caps required-exts: " + ex.toString().trim());
            ex.setLength(0);
            for (String e : OPTIONAL_EXTS) ex.append(e).append('=').append(exts.containsKey(e) ? "Y" : "N").append(' ');
            out.add("caps optional-exts: " + ex.toString().trim());

            // Feature chain: core 1.0 + Vulkan 1.1/1.2 + the extension structs the game reads.
            VkPhysicalDeviceVulkan11Features f11 = VkPhysicalDeviceVulkan11Features.calloc(s).sType$Default();
            VkPhysicalDeviceVulkan12Features f12 = VkPhysicalDeviceVulkan12Features.calloc(s).sType$Default();
            VkPhysicalDeviceSynchronization2Features sync2 = VkPhysicalDeviceSynchronization2Features.calloc(s).sType$Default();
            VkPhysicalDeviceDynamicRenderingFeatures dyn = VkPhysicalDeviceDynamicRenderingFeatures.calloc(s).sType$Default();
            VkPhysicalDeviceVertexAttributeDivisorFeaturesEXT div = VkPhysicalDeviceVertexAttributeDivisorFeaturesEXT.calloc(s).sType$Default();
            VkPhysicalDevicePortabilitySubsetFeaturesKHR port = VkPhysicalDevicePortabilitySubsetFeaturesKHR.calloc(s).sType$Default();
            VkPhysicalDeviceMultiDrawFeaturesEXT md = VkPhysicalDeviceMultiDrawFeaturesEXT.calloc(s).sType$Default();
            VkPhysicalDeviceFeatures2 f2 = VkPhysicalDeviceFeatures2.calloc(s).sType$Default();
            f2.pNext(f11).pNext(f12).pNext(sync2).pNext(dyn);
            if (exts.containsKey("VK_EXT_vertex_attribute_divisor")) f2.pNext(div);
            if (exts.containsKey("VK_KHR_portability_subset")) f2.pNext(port);
            if (exts.containsKey("VK_EXT_multi_draw")) f2.pNext(md);
            vkGetPhysicalDeviceFeatures2(pd, f2);
            VkPhysicalDeviceFeatures c = f2.features();

            Map<String, Boolean> req = new LinkedHashMap<>();
            req.put("multiDrawIndirect", c.multiDrawIndirect());
            req.put("drawIndirectFirstInstance", c.drawIndirectFirstInstance());
            req.put("samplerAnisotropy", c.samplerAnisotropy());
            req.put("shaderDrawParameters", f11.shaderDrawParameters());
            req.put("timelineSemaphore", f12.timelineSemaphore());
            req.put("hostQueryReset", f12.hostQueryReset());
            req.put("synchronization2", sync2.synchronization2());
            req.put("dynamicRendering", dyn.dynamicRendering());
            req.put("vertexAttributeInstanceRateDivisor", div.vertexAttributeInstanceRateDivisor());
            StringBuilder fb = new StringBuilder();
            req.forEach((k, v) -> { fb.append(k).append('=').append(v ? "Y" : "N").append(' '); if (!v) missing.add(k); });
            out.add("caps required-features: " + fb.toString().trim());
            if (exts.containsKey("VK_KHR_portability_subset")) {
                out.add("caps portability-subset: triangleFans=" + yn(port.triangleFans()) + " (game's portability set)"
                        + " constantAlphaColorBlendFactors=" + yn(port.constantAlphaColorBlendFactors()) + " events=" + yn(port.events())
                        + " imageViewFormatSwizzle=" + yn(port.imageViewFormatSwizzle()) + " pointPolygons=" + yn(port.pointPolygons())
                        + " separateStencilMaskRef=" + yn(port.separateStencilMaskRef()) + " vertexAttributeAccessBeyondStride="
                        + yn(port.vertexAttributeAccessBeyondStride()) + " samplerMipLodBias=" + yn(port.samplerMipLodBias()));
                if (!port.triangleFans()) missing.add("triangleFans(portability)");
            }
            out.add("caps optional-features: fillModeNonSolid=" + yn(c.fillModeNonSolid()) + " multiDraw=" + yn(md.multiDraw()));
            VkPhysicalDeviceProperties p = VkPhysicalDeviceProperties.malloc(s);
            vkGetPhysicalDeviceProperties(pd, p);
            out.add("caps device: " + p.deviceNameString() + " type=" + p.deviceType() + " vendor=0x" + Integer.toHexString(p.vendorID())
                    + " api=" + VK_API_VERSION_MAJOR(p.apiVersion()) + "." + VK_API_VERSION_MINOR(p.apiVersion()) + "." + VK_API_VERSION_PATCH(p.apiVersion())
                    + " maxPushConstants=" + p.limits().maxPushConstantsSize() + " maxSamplerAnisotropy=" + p.limits().maxSamplerAnisotropy());
            out.add("caps VERDICT: " + (missing.isEmpty() ? "all game-checked requirements present" : "MISSING " + missing));
        } catch (Throwable t) {
            out.add("caps FAIL " + t);
            System.err.println("== caps"); t.printStackTrace();
        }
        return out;
    }

    static String yn(boolean b) { return b ? "Y" : "N"; }
}
