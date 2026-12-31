// Android ZeroFG test only. Request HIGH (never REALTIME) on the shared
// graphics+compute family only when the driver explicitly reports it.
LocalVector<VkDeviceQueueCreateInfo> jh_queues;
VkDeviceQueueGlobalPriorityCreateInfoKHR jh_priority{};
jh_priority.sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_GLOBAL_PRIORITY_CREATE_INFO_KHR;
jh_priority.globalPriority = VK_QUEUE_GLOBAL_PRIORITY_HIGH_KHR;
uint32_t jh_high_family = UINT32_MAX;
if (getenv("JH_ZERO_DEVICE") && enabled_device_extension_names.has(VK_KHR_GLOBAL_PRIORITY_EXTENSION_NAME) &&
        vkGetPhysicalDeviceQueueFamilyProperties2) {
    uint32_t n = 0;
    vkGetPhysicalDeviceQueueFamilyProperties2(physical_device, &n, nullptr);
    LocalVector<VkQueueFamilyProperties2> families;
    LocalVector<VkQueueFamilyGlobalPriorityPropertiesKHR> levels;
    families.resize(n);
    levels.resize(n);
    for (uint32_t i = 0; i < n; ++i) {
        levels[i] = {};
        levels[i].sType = VK_STRUCTURE_TYPE_QUEUE_FAMILY_GLOBAL_PRIORITY_PROPERTIES_KHR;
        families[i] = {};
        families[i].sType = VK_STRUCTURE_TYPE_QUEUE_FAMILY_PROPERTIES_2;
        families[i].pNext = &levels[i];
    }
    vkGetPhysicalDeviceQueueFamilyProperties2(physical_device, &n, families.ptr());
    for (uint32_t i = 0; i < create_info.queueCreateInfoCount; ++i) {
        auto q = create_info.pQueueCreateInfos[i];
        const auto family = q.queueFamilyIndex;
        constexpr auto both = VK_QUEUE_GRAPHICS_BIT | VK_QUEUE_COMPUTE_BIT;
        if (jh_high_family == UINT32_MAX && family < n &&
                (families[family].queueFamilyProperties.queueFlags & both) == both) {
            for (uint32_t k = 0; k < levels[family].priorityCount; ++k) {
                if (levels[family].priorities[k] == VK_QUEUE_GLOBAL_PRIORITY_HIGH_KHR) {
                    jh_high_family = family;
                    jh_priority.pNext = q.pNext;
                    q.pNext = &jh_priority;
                    break;
                }
            }
        }
        jh_queues.push_back(q);
    }
    if (jh_high_family != UINT32_MAX) create_info.pQueueCreateInfos = jh_queues.ptr();
}
VkResult err = vkCreateDevice(physical_device, &create_info, VKC::get_allocation_callbacks(VK_OBJECT_TYPE_DEVICE), &vk_device);
if (jh_high_family != UINT32_MAX && err != VK_SUCCESS && err != VK_ERROR_DEVICE_LOST) {
    jh_high_family = UINT32_MAX;
    create_info.pQueueCreateInfos = p_queue_create_info.ptr();
    err = vkCreateDevice(physical_device, &create_info, VKC::get_allocation_callbacks(VK_OBJECT_TYPE_DEVICE), &vk_device);
    print_line("JHRail: HIGH queue unavailable, retried at normal priority");
}
if (err != VK_SUCCESS && err != VK_ERROR_DEVICE_LOST && create_info.pNext == &jh_sync) {
    create_info.pNext = jh_sync.pNext;
    unsetenv("JH_ZERO_DEVICE");
    err = vkCreateDevice(physical_device, &create_info, VKC::get_allocation_callbacks(VK_OBJECT_TYPE_DEVICE), &vk_device);
    if (err == VK_SUCCESS) jh_graphics_boot(9, 0);
}
if (err == VK_SUCCESS) jh_priority_family.store(jh_high_family);
