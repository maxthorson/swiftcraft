// Diagnostic Vulkan entry-point shim (opt-in: SWIFTCRAFT_VK_SHIM=1). Forwards everything to the real
// implementation (MoltenVK, path in SWIFTCRAFT_VK_REAL) but reports drawIndirectFirstInstance as supported,
// so the 26.3 client gets past backend selection on the iOS *simulator* GPU, which lacks only that feature.
// Not a correctness fix: indirect draws with firstInstance != 0 may render wrong. Never the default.
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>
#include <vulkan/vulkan.h>

static PFN_vkGetInstanceProcAddr real_gipa;
static PFN_vkGetPhysicalDeviceFeatures real_features;
static PFN_vkGetPhysicalDeviceFeatures2 real_features2;
static PFN_vkCreateDevice real_create_device;

static void init(void) {
    if (real_gipa) return;
    void *h = dlopen(getenv("SWIFTCRAFT_VK_REAL"), RTLD_NOW | RTLD_LOCAL);
    if (h) real_gipa = (PFN_vkGetInstanceProcAddr)dlsym(h, "vkGetInstanceProcAddr");
}

static void VKAPI_CALL shim_features(VkPhysicalDevice pd, VkPhysicalDeviceFeatures *f) {
    real_features(pd, f);
    f->drawIndirectFirstInstance = VK_TRUE;
}

static void VKAPI_CALL shim_features2(VkPhysicalDevice pd, VkPhysicalDeviceFeatures2 *f) {
    real_features2(pd, f);
    f->features.drawIndirectFirstInstance = VK_TRUE;
}

// The device can't actually enable the feature it lacks: drop it from the request again.
static VkResult VKAPI_CALL shim_create_device(VkPhysicalDevice pd, const VkDeviceCreateInfo *ci,
                                              const VkAllocationCallbacks *alloc, VkDevice *out) {
    VkDeviceCreateInfo copy = *ci;
    VkPhysicalDeviceFeatures features;
    if (ci->pEnabledFeatures) {
        features = *ci->pEnabledFeatures;
        features.drawIndirectFirstInstance = VK_FALSE;
        copy.pEnabledFeatures = &features;
    }
    for (VkBaseOutStructure *n = (VkBaseOutStructure *)ci->pNext; n; n = n->pNext)
        if (n->sType == VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2)
            ((VkPhysicalDeviceFeatures2 *)n)->features.drawIndirectFirstInstance = VK_FALSE;
    return real_create_device(pd, &copy, alloc, out);
}

__attribute__((visibility("default")))
VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL vkGetInstanceProcAddr(VkInstance instance, const char *name) {
    init();
    if (!real_gipa) return NULL;
    PFN_vkVoidFunction fn = real_gipa(instance, name);
    if (!fn || !name) return fn;
    if (strcmp(name, "vkGetInstanceProcAddr") == 0) return (PFN_vkVoidFunction)vkGetInstanceProcAddr;
    if (strcmp(name, "vkCreateDevice") == 0) { real_create_device = (PFN_vkCreateDevice)fn; return (PFN_vkVoidFunction)shim_create_device; }
    if (strcmp(name, "vkGetPhysicalDeviceFeatures") == 0) { real_features = (PFN_vkGetPhysicalDeviceFeatures)fn; return (PFN_vkVoidFunction)shim_features; }
    if (strcmp(name, "vkGetPhysicalDeviceFeatures2") == 0 || strcmp(name, "vkGetPhysicalDeviceFeatures2KHR") == 0) {
        real_features2 = (PFN_vkGetPhysicalDeviceFeatures2)fn; return (PFN_vkVoidFunction)shim_features2;
    }
    return fn;
}
