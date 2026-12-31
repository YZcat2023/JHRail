#pragma once
#include <vulkan/vulkan.h>

// ABI shared by Godot (Volk) and the test-only companion (system loader).
struct JhZeroCall {
    VkSwapchainKHR chain;
    VkDevice device;
    VkPhysicalDevice gpu;
    VkInstance instance;
    VkExtent2D extent;
    VkFormat format;
    bool supported;
    bool fp16;
    VkQueue queue;
    uint32_t family;
    VkPresentInfoKHR *present;
    VkResult result;
    PFN_vkQueuePresentKHR submit;
    void (*pace)(VkDevice, VkSwapchainKHR, uint64_t, uint32_t);
    uint64_t refresh;
    uint32_t minimum_images;
    bool display_timing;
    PFN_vkQueuePresentKHR direct;
    VkExtent2D internal;
    void *queue_mutex;
    void (*queue_lock)(void *, bool);
    bool before_acquire;
    bool high_priority;
    bool sgsr;
    int (*boot)(int, int);
};
