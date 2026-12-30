// Test template only. The graph layer consumes the tensor layer below it.
const char *ml_graph = "VK_LAYER_ML_Graph_Emulation";
const char *ml_tensor = "VK_LAYER_ML_Tensor_Emulation";
uint32_t ml_count = 0;
bool ml_requested = false;
setenv("JH_ML_LAYERS", "not_found", 1);
if (instance_api_version >= VK_API_VERSION_1_3 &&
        vkEnumerateInstanceLayerProperties(&ml_count, nullptr) == VK_SUCCESS && ml_count) {
    TightLocalVector<VkLayerProperties> ml_props;
    ml_props.resize(ml_count);
    if (vkEnumerateInstanceLayerProperties(&ml_count, ml_props.ptr()) == VK_SUCCESS) {
        bool graph = false, tensor = false;
        for (uint32_t i = 0; i < ml_count; ++i) {
            graph |= strcmp(ml_props[i].layerName, ml_graph) == 0;
            tensor |= strcmp(ml_props[i].layerName, ml_tensor) == 0;
        }
        if (graph && tensor) {
            app_info.apiVersion = VK_API_VERSION_1_3;
            enabled_layer_names.push_back(ml_graph);
            enabled_layer_names.push_back(ml_tensor);
            ml_requested = true;
        } else if (graph || tensor) {
            setenv("JH_ML_LAYERS", graph ? "missing_tensor" : "missing_graph", 1);
        }
    }
} else if (instance_api_version < VK_API_VERSION_1_3) {
    setenv("JH_ML_LAYERS", "old_api", 1);
}
