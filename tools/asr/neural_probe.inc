// Physical support only. Never append anything to the actual device create chain.
{
    const uint32_t api = physical_device_properties.apiVersion;
    String report = vformat("%d.%d", VK_API_VERSION_MAJOR(api), VK_API_VERSION_MINOR(api));
    String missing;
    uint32_t count = 0;
    TightLocalVector<VkExtensionProperties> available;
    bool ok = vkEnumerateDeviceExtensionProperties(physical_device, nullptr, &count, nullptr) == VK_SUCCESS && count;
    if (ok) {
        available.resize(count);
        ok = vkEnumerateDeviceExtensionProperties(physical_device, nullptr, &count, available.ptr()) == VK_SUCCESS;
    }
    auto has = [&](const char *name) {
        for (uint32_t i = 0; i < count; ++i) {
            if (strcmp(available[i].extensionName, name) == 0) return true;
        }
        return false;
    };
    String optical = "unknown";
    if (!ok || !context_driver->functions_get().GetPhysicalDeviceFeatures2) {
        missing = "unknown";
    } else if (api < VK_API_VERSION_1_3) {
        missing = "Vulkan 1.3";
    } else {
        VkPhysicalDeviceFeatures2 query{};
        query.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2;
        VkPhysicalDeviceVulkan12Features core{};
        core.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES;
        VkPhysicalDeviceVulkan13Features sync{};
        sync.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES;
        query.pNext = &core;
        core.pNext = &sync;
        VkPhysicalDeviceTensorFeaturesARM tensors{};
        VkPhysicalDeviceDataGraphFeaturesARM graph{};
        VkPhysicalDeviceShaderReplicatedCompositesFeaturesEXT replicated{};
        // Khronos VkPhysicalDeviceDataGraphOpticalFlowFeaturesARM, after header 335.
        struct OpticalFeatures { VkStructureType sType; void *pNext; VkBool32 supported; } flow{};
        auto link = [&](auto &f, VkStructureType type) {
            f.sType = type;
            f.pNext = sync.pNext;
            sync.pNext = &f;
        };
        if (has("VK_ARM_tensors")) link(tensors, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_TENSOR_FEATURES_ARM);
        if (has("VK_ARM_data_graph")) link(graph, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DATA_GRAPH_FEATURES_ARM);
        if (has("VK_EXT_shader_replicated_composites")) link(replicated, VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SHADER_REPLICATED_COMPOSITES_FEATURES_EXT);
        if (has("VK_ARM_data_graph_optical_flow")) link(flow, static_cast<VkStructureType>(1000631000));
        context_driver->functions_get().GetPhysicalDeviceFeatures2(physical_device, &query);
        if (!tensors.tensors) missing += " tensors";
        if (!graph.dataGraph || !graph.dataGraphShaderModule) missing += " dataGraph";
        if (!replicated.shaderReplicatedComposites) missing += " replicatedComposites";
        if (!has("VK_KHR_deferred_host_operations")) missing += " deferredHost";
        if (api < VK_API_VERSION_1_4 && !has("VK_KHR_maintenance5") && !has("VK_KHR_extended_flags")) missing += " maintenance5/flags";
        if (!core.vulkanMemoryModel || !core.vulkanMemoryModelDeviceScope) missing += " memoryModel";
        if (!sync.synchronization2) missing += " sync2";
        if (!core.shaderInt8) missing += " int8";
        optical = flow.supported ? "yes" : "no";
    }
    report += "|" + missing + "|" + optical;
    setenv("JH_ARM_NG_PROBE", report.utf8().get_data(), 1);
}
