import java.nio.*;
import java.util.*;
import org.lwjgl.PointerBuffer;
import org.lwjgl.sdl.SDL_Event;
import org.lwjgl.system.MemoryStack;
import org.lwjgl.vulkan.*;
import static org.lwjgl.sdl.SDLEvents.*;
import static org.lwjgl.system.MemoryStack.stackPush;
import static org.lwjgl.vulkan.KHRSurface.*;
import static org.lwjgl.vulkan.KHRSwapchain.*;
import static org.lwjgl.vulkan.VK10.*;

/**
 * Smallest real render loop on the game's path: Vulkan device + swapchain on the SDL surface (MoltenVK -> Metal),
 * then ~5 s of frames that clear to a cycling colour while pumping SDL events (taps are counted).
 * Reports swapchain format/size, present mode, frame-time stats and event counts.
 */
public final class VulkanClearProbe {
    static final int FRAMES = Integer.getInteger("swiftcraft.clear.frames", 300);

    static void check(int r, String what) { if (r != VK_SUCCESS) throw new IllegalStateException(what + " = " + r); }

    public static List<String> run(VkInstance instance, VkPhysicalDevice pd, long surface, int pixelW, int pixelH) {
        List<String> out = new ArrayList<>();
        VkDevice device = null; long swapchain = 0, pool = 0, fence = 0, acquireSem = 0; long[] renderSems = new long[0];
        try (MemoryStack s = stackPush()) {
            // Queue family with graphics + present.
            IntBuffer n = s.mallocInt(1);
            vkGetPhysicalDeviceQueueFamilyProperties(pd, n, null);
            VkQueueFamilyProperties.Buffer qf = VkQueueFamilyProperties.malloc(n.get(0), s);
            vkGetPhysicalDeviceQueueFamilyProperties(pd, n, qf);
            int family = -1;
            IntBuffer supported = s.mallocInt(1);
            for (int i = 0; i < qf.capacity() && family < 0; i++) {
                vkGetPhysicalDeviceSurfaceSupportKHR(pd, i, surface, supported);
                if ((qf.get(i).queueFlags() & VK_QUEUE_GRAPHICS_BIT) != 0 && supported.get(0) == VK_TRUE) family = i;
            }
            if (family < 0) throw new IllegalStateException("no graphics+present queue family");

            // Device with swapchain (+ portability subset, which MoltenVK requires to be enabled when offered).
            vkEnumerateDeviceExtensionProperties(pd, (ByteBuffer) null, n, null);
            VkExtensionProperties.Buffer avail = VkExtensionProperties.malloc(n.get(0), s);
            vkEnumerateDeviceExtensionProperties(pd, (ByteBuffer) null, n, avail);
            boolean portability = false;
            for (VkExtensionProperties e : avail) portability |= e.extensionNameString().equals(KHRPortabilitySubset.VK_KHR_PORTABILITY_SUBSET_EXTENSION_NAME);
            PointerBuffer exts = s.mallocPointer(portability ? 2 : 1);
            exts.put(s.UTF8(VK_KHR_SWAPCHAIN_EXTENSION_NAME));
            if (portability) exts.put(s.UTF8(KHRPortabilitySubset.VK_KHR_PORTABILITY_SUBSET_EXTENSION_NAME));
            exts.flip();
            VkDeviceQueueCreateInfo.Buffer qci = VkDeviceQueueCreateInfo.calloc(1, s).sType$Default()
                    .queueFamilyIndex(family).pQueuePriorities(s.floats(1f));
            VkDeviceCreateInfo dci = VkDeviceCreateInfo.calloc(s).sType$Default().pQueueCreateInfos(qci).ppEnabledExtensionNames(exts);
            PointerBuffer pp = s.mallocPointer(1);
            check(vkCreateDevice(pd, dci, null, pp), "vkCreateDevice");
            device = new VkDevice(pp.get(0), pd, dci);
            vkGetDeviceQueue(device, family, 0, pp);
            VkQueue queue = new VkQueue(pp.get(0), device);

            // Swapchain.
            VkSurfaceCapabilitiesKHR caps = VkSurfaceCapabilitiesKHR.malloc(s);
            check(vkGetPhysicalDeviceSurfaceCapabilitiesKHR(pd, surface, caps), "surface caps");
            vkGetPhysicalDeviceSurfaceFormatsKHR(pd, surface, n, null);
            VkSurfaceFormatKHR.Buffer formats = VkSurfaceFormatKHR.malloc(n.get(0), s);
            vkGetPhysicalDeviceSurfaceFormatsKHR(pd, surface, n, formats);
            VkSurfaceFormatKHR fmt = formats.get(0);
            for (VkSurfaceFormatKHR f : formats) if (f.format() == VK_FORMAT_B8G8R8A8_UNORM) fmt = f;
            int w = caps.currentExtent().width() == 0xFFFFFFFF ? pixelW : caps.currentExtent().width();
            int h = caps.currentExtent().height() == 0xFFFFFFFF ? pixelH : caps.currentExtent().height();
            int imageCount = Math.max(caps.minImageCount(), 2);
            if (caps.maxImageCount() > 0) imageCount = Math.min(imageCount, caps.maxImageCount());
            VkSwapchainCreateInfoKHR sci = VkSwapchainCreateInfoKHR.calloc(s).sType$Default().surface(surface)
                    .minImageCount(imageCount).imageFormat(fmt.format()).imageColorSpace(fmt.colorSpace())
                    .imageArrayLayers(1).imageUsage(VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT)
                    .imageSharingMode(VK_SHARING_MODE_EXCLUSIVE).preTransform(caps.currentTransform())
                    .compositeAlpha(VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR).presentMode(VK_PRESENT_MODE_FIFO_KHR).clipped(true);
            sci.imageExtent().set(w, h);
            LongBuffer lp = s.mallocLong(1);
            check(vkCreateSwapchainKHR(device, sci, null, lp), "vkCreateSwapchainKHR");
            swapchain = lp.get(0);
            vkGetSwapchainImagesKHR(device, swapchain, n, null);
            LongBuffer images = s.mallocLong(n.get(0));
            vkGetSwapchainImagesKHR(device, swapchain, n, images);
            out.add(String.format("vulkan swapchain: OK %dx%d format=%d colorSpace=%d images=%d portabilitySubset=%b queueFamily=%d",
                    w, h, fmt.format(), fmt.colorSpace(), images.remaining(), portability, family));

            // Command buffer, sync objects.
            check(vkCreateCommandPool(device, VkCommandPoolCreateInfo.calloc(s).sType$Default()
                    .flags(VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT).queueFamilyIndex(family), null, lp), "pool");
            pool = lp.get(0);
            check(vkAllocateCommandBuffers(device, VkCommandBufferAllocateInfo.calloc(s).sType$Default().commandPool(pool)
                    .level(VK_COMMAND_BUFFER_LEVEL_PRIMARY).commandBufferCount(1), pp), "cmdbuf");
            VkCommandBuffer cb = new VkCommandBuffer(pp.get(0), device);
            check(vkCreateFence(device, VkFenceCreateInfo.calloc(s).sType$Default().flags(VK_FENCE_CREATE_SIGNALED_BIT), null, lp), "fence");
            fence = lp.get(0);
            VkSemaphoreCreateInfo semInfo = VkSemaphoreCreateInfo.calloc(s).sType$Default();
            check(vkCreateSemaphore(device, semInfo, null, lp), "sem"); acquireSem = lp.get(0);
            renderSems = new long[images.remaining()];
            for (int i = 0; i < renderSems.length; i++) { check(vkCreateSemaphore(device, semInfo, null, lp), "sem"); renderSems[i] = lp.get(0); }

            // Frame loop.
            SDL_Event ev = SDL_Event.malloc(s);
            IntBuffer imageIndex = s.mallocInt(1);
            VkImageSubresourceRange range = VkImageSubresourceRange.calloc(s).aspectMask(VK_IMAGE_ASPECT_COLOR_BIT).levelCount(1).layerCount(1);
            VkClearColorValue color = VkClearColorValue.calloc(s);
            VkImageMemoryBarrier.Buffer barrier = VkImageMemoryBarrier.calloc(1, s).sType$Default()
                    .srcQueueFamilyIndex(VK_QUEUE_FAMILY_IGNORED).dstQueueFamilyIndex(VK_QUEUE_FAMILY_IGNORED).subresourceRange(range);
            VkCommandBufferBeginInfo begin = VkCommandBufferBeginInfo.calloc(s).sType$Default().flags(VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT);
            int taps = 0, events = 0, suboptimal = 0;
            double[] frameMs = new double[FRAMES];
            long start = System.nanoTime(), prev = start;
            for (int frame = 0; frame < FRAMES; frame++) try (MemoryStack fs = s.push()) {  // per-frame scratch
                SDL_PumpEvents();
                while (SDL_PollEvent(ev)) { events++; if (ev.type() == SDL_EVENT_FINGER_DOWN) taps++; }

                vkWaitForFences(device, fence, true, Long.MAX_VALUE);
                vkResetFences(device, fence);
                int r = vkAcquireNextImageKHR(device, swapchain, Long.MAX_VALUE, acquireSem, VK_NULL_HANDLE, imageIndex);
                if (r == VK_SUBOPTIMAL_KHR) suboptimal++; else check(r, "acquire");
                int idx = imageIndex.get(0);
                long image = images.get(idx);

                float t = frame / 60f;  // hue cycle
                color.float32(0, 0.5f + 0.5f * (float) Math.sin(t)).float32(1, 0.5f + 0.5f * (float) Math.sin(t + 2.1f))
                     .float32(2, 0.5f + 0.5f * (float) Math.sin(t + 4.2f)).float32(3, 1f);
                vkResetCommandBuffer(cb, 0);
                vkBeginCommandBuffer(cb, begin);
                barrier.get(0).image(image).oldLayout(VK_IMAGE_LAYOUT_UNDEFINED).newLayout(VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL)
                       .srcAccessMask(0).dstAccessMask(VK_ACCESS_TRANSFER_WRITE_BIT);
                vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT, 0, null, null, barrier);
                vkCmdClearColorImage(cb, image, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, color, range);
                barrier.get(0).oldLayout(VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL).newLayout(VK_IMAGE_LAYOUT_PRESENT_SRC_KHR)
                       .srcAccessMask(VK_ACCESS_TRANSFER_WRITE_BIT).dstAccessMask(0);
                vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, 0, null, null, barrier);
                vkEndCommandBuffer(cb);

                VkSubmitInfo submit = VkSubmitInfo.calloc(fs).sType$Default().waitSemaphoreCount(1).pWaitSemaphores(fs.longs(acquireSem))
                        .pWaitDstStageMask(fs.ints(VK_PIPELINE_STAGE_TRANSFER_BIT)).pCommandBuffers(fs.pointers(cb))
                        .pSignalSemaphores(fs.longs(renderSems[idx]));
                check(vkQueueSubmit(queue, submit, fence), "submit");
                VkPresentInfoKHR present = VkPresentInfoKHR.calloc(fs).sType$Default().pWaitSemaphores(fs.longs(renderSems[idx]))
                        .swapchainCount(1).pSwapchains(fs.longs(swapchain)).pImageIndices(fs.ints(idx));
                r = vkQueuePresentKHR(queue, present);
                if (r == VK_SUBOPTIMAL_KHR) suboptimal++; else check(r, "present");

                long now = System.nanoTime();
                frameMs[frame] = (now - prev) / 1e6;
                prev = now;
            }
            vkDeviceWaitIdle(device);
            double total = (System.nanoTime() - start) / 1e9;
            double[] sorted = frameMs.clone(); Arrays.sort(sorted);
            out.add(String.format("vulkan clear-loop: OK frames=%d in %.2f s = %.1f fps; frame ms p50=%.1f p95=%.1f max=%.1f; events=%d taps=%d suboptimal=%d",
                    FRAMES, total, FRAMES / total, sorted[FRAMES / 2], sorted[(int) (FRAMES * 0.95)], sorted[FRAMES - 1], events, taps, suboptimal));
        } catch (Throwable t) {
            out.add("vulkan clear-loop: FAIL " + t);
            System.err.println("== vulkan clear-loop"); t.printStackTrace();
        } finally {
            if (device != null) {
                vkDeviceWaitIdle(device);
                for (long sem : renderSems) vkDestroySemaphore(device, sem, null);
                if (acquireSem != 0) vkDestroySemaphore(device, acquireSem, null);
                if (fence != 0) vkDestroyFence(device, fence, null);
                if (pool != 0) vkDestroyCommandPool(device, pool, null);
                if (swapchain != 0) vkDestroySwapchainKHR(device, swapchain, null);
                vkDestroyDevice(device, null);
            }
        }
        return out;
    }
}
