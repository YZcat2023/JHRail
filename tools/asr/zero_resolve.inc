// Only synthetic images pass through this stage. Scene references remain
// at Canvas resolution; rotation into the physical framebuffer happens last.
#include "resolve_spv.h"

struct Resolve {
    VkDevice dev{};
    VkExtent2D display{}, logical{};
    VkRenderPass pass{};
    VkPipelineLayout layout{};
    VkPipeline graphics{}, compute{};
    VkDescriptorSetLayout bindings{};
    VkDescriptorPool pool{};
    VkSampler sampler{};
    VkBuffer bias{};
    VkDeviceMemory memory{};
    VkDescriptorSet sets[4]{};
    VkShaderModule modules[3]{};
    std::vector<VkImageView> views;
    std::vector<VkFramebuffer> fb;
    Texture refs[2];
    VkDeviceSize stride = 0;
    bool native = false;

    void destroy() {
        if (!dev) return;
        for (auto f : fb) if (f) vkDestroyFramebuffer(dev,f,nullptr);
        for (auto v : views) if (v) vkDestroyImageView(dev,v,nullptr);
        for (auto m : modules) if (m) vkDestroyShaderModule(dev,m,nullptr);
        if (graphics) vkDestroyPipeline(dev,graphics,nullptr);
        if (compute) vkDestroyPipeline(dev,compute,nullptr);
        if (layout) vkDestroyPipelineLayout(dev,layout,nullptr);
        if (pool) vkDestroyDescriptorPool(dev,pool,nullptr);
        if (bindings) vkDestroyDescriptorSetLayout(dev,bindings,nullptr);
        if (pass) vkDestroyRenderPass(dev,pass,nullptr);
        if (sampler) vkDestroySampler(dev,sampler,nullptr);
        if (bias) vkDestroyBuffer(dev,bias,nullptr);
        if (memory) vkFreeMemory(dev,memory,nullptr);
        for (auto &r : refs) r.destroy(dev);
    }

    VkPipelineShaderStageCreateInfo shader(unsigned i,VkShaderStageFlagBits stage,const uint32_t *code,size_t bytes) {
        VkShaderModuleCreateInfo ci{VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO};
        ci.codeSize = bytes; ci.pCode = code;
        CHECK(vkCreateShaderModule(dev,&ci,nullptr,&modules[i]));
        VkPipelineShaderStageCreateInfo info{VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO};
        info.stage = stage; info.module = modules[i]; info.pName = "main";
        return info;
    }
    void init(const JhZeroCall &s,VkExtent2D size,VkExtent2D canvas_size,const std::vector<VkImage> &images,unsigned slots) {
        dev = s.device; display = s.extent;
        logical = canvas_size;
        native = logical.width == size.width && logical.height == size.height;
        if (!native) for (auto &r : refs)
            r.create(s,logical,rgba,VK_IMAGE_USAGE_SAMPLED_BIT|VK_IMAGE_USAGE_TRANSFER_DST_BIT);
        VkPhysicalDeviceProperties props{};
        vkGetPhysicalDeviceProperties(s.gpu,&props);
        stride = std::max<VkDeviceSize>(16,props.limits.minStorageBufferOffsetAlignment);
        VkBufferCreateInfo bc{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
        bc.size = stride*slots; bc.usage = VK_BUFFER_USAGE_STORAGE_BUFFER_BIT;
        CHECK(vkCreateBuffer(dev,&bc,nullptr,&bias));
        VkMemoryRequirements req{};
        vkGetBufferMemoryRequirements(dev,bias,&req);
        VkMemoryAllocateInfo ma{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
        ma.allocationSize = req.size;
        if (!req.memoryTypeBits) throw std::runtime_error("resolve memory");
        ma.memoryTypeIndex = __builtin_ctz(req.memoryTypeBits);
        CHECK(vkAllocateMemory(dev,&ma,nullptr,&memory));
        CHECK(vkBindBufferMemory(dev,bias,memory,0));
        VkSamplerCreateInfo sc{VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO};
        sc.magFilter = sc.minFilter = VK_FILTER_LINEAR;
        sc.addressModeU = sc.addressModeV = sc.addressModeW = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
        CHECK(vkCreateSampler(dev,&sc,nullptr,&sampler));
        const auto tex = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
        const auto buf = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
        VkDescriptorSetLayoutBinding b[5]{};
        for (unsigned i=0;i<5;++i)
            b[i] = {i,i==3 ? buf : tex,1,VK_SHADER_STAGE_FRAGMENT_BIT|VK_SHADER_STAGE_COMPUTE_BIT,nullptr};
        VkDescriptorSetLayoutCreateInfo dc{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO};
        dc.bindingCount = 5; dc.pBindings = b;
        CHECK(vkCreateDescriptorSetLayout(dev,&dc,nullptr,&bindings));
        VkDescriptorPoolSize sizes[] = {{tex,4*slots},{buf,slots}};
        VkDescriptorPoolCreateInfo pc{VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO};
        pc.maxSets = slots; pc.poolSizeCount = 2; pc.pPoolSizes = sizes;
        CHECK(vkCreateDescriptorPool(dev,&pc,nullptr,&pool));
        VkDescriptorSetLayout layouts[] = {bindings,bindings,bindings,bindings};
        VkDescriptorSetAllocateInfo ai{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO};
        ai.descriptorPool=pool; ai.descriptorSetCount=slots; ai.pSetLayouts=layouts;
        CHECK(vkAllocateDescriptorSets(dev,&ai,sets));
        VkPipelineLayoutCreateInfo lc{VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};
        VkPushConstantRange options{VK_SHADER_STAGE_FRAGMENT_BIT,0,sizeof(uint32_t)};
        lc.pushConstantRangeCount=1; lc.pPushConstantRanges=&options;
        lc.setLayoutCount=1; lc.pSetLayouts=layouts;
        CHECK(vkCreatePipelineLayout(dev,&lc,nullptr,&layout));
        VkAttachmentDescription att{};
        att.format=s.format; att.samples=VK_SAMPLE_COUNT_1_BIT;
        att.loadOp=att.stencilLoadOp=VK_ATTACHMENT_LOAD_OP_DONT_CARE;
        att.storeOp=VK_ATTACHMENT_STORE_OP_STORE; att.stencilStoreOp=VK_ATTACHMENT_STORE_OP_DONT_CARE;
        att.initialLayout=VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
        att.finalLayout=VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
        VkAttachmentReference ref{0,att.finalLayout};
        VkSubpassDescription sub{};
        sub.pipelineBindPoint=VK_PIPELINE_BIND_POINT_GRAPHICS;
        sub.colorAttachmentCount=1; sub.pColorAttachments=&ref;
        VkRenderPassCreateInfo rp{VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO};
        rp.attachmentCount=1; rp.pAttachments=&att; rp.subpassCount=1; rp.pSubpasses=&sub;
        CHECK(vkCreateRenderPass(dev,&rp,nullptr,&pass));
        views.resize(images.size()); fb.resize(images.size());
        for (unsigned i=0;i<images.size();++i) {
            VkImageViewCreateInfo vc{VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};
            vc.image=images[i]; vc.viewType=VK_IMAGE_VIEW_TYPE_2D; vc.format=s.format;
            vc.subresourceRange={VK_IMAGE_ASPECT_COLOR_BIT,0,1,0,1};
            CHECK(vkCreateImageView(dev,&vc,nullptr,&views[i]));
            VkFramebufferCreateInfo fc{VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO};
            fc.renderPass=pass; fc.attachmentCount=1; fc.pAttachments=&views[i];
            fc.width=display.width; fc.height=display.height; fc.layers=1;
            CHECK(vkCreateFramebuffer(dev,&fc,nullptr,&fb[i]));
        }
        VkComputePipelineCreateInfo cs{VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO};
        cs.stage=shader(0,VK_SHADER_STAGE_COMPUTE_BIT,resolve_comp,sizeof(resolve_comp));
        cs.layout=layout;
        CHECK(vkCreateComputePipelines(dev,VK_NULL_HANDLE,1,&cs,nullptr,&compute));
        VkPipelineShaderStageCreateInfo stages[]={
            shader(1,VK_SHADER_STAGE_VERTEX_BIT,resolve_vert,sizeof(resolve_vert)),
            shader(2,VK_SHADER_STAGE_FRAGMENT_BIT,resolve_frag,sizeof(resolve_frag))};
        VkPipelineVertexInputStateCreateInfo vi{VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO};
        VkPipelineInputAssemblyStateCreateInfo ia{VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO};
        ia.topology=VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;
        VkViewport viewport{0,0,float(display.width),float(display.height),0,1};
        VkRect2D rect{{0,0},display};
        VkPipelineViewportStateCreateInfo vp{VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO};
        vp.viewportCount=vp.scissorCount=1; vp.pViewports=&viewport; vp.pScissors=&rect;
        VkPipelineRasterizationStateCreateInfo rs{VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO};
        rs.lineWidth=1.f;
        VkPipelineMultisampleStateCreateInfo ms{VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO};
        ms.rasterizationSamples=VK_SAMPLE_COUNT_1_BIT;
        VkPipelineColorBlendAttachmentState color{}; color.colorWriteMask=0xf;
        VkPipelineColorBlendStateCreateInfo blend{VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO};
        blend.attachmentCount=1; blend.pAttachments=&color;
        VkGraphicsPipelineCreateInfo gp{VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO};
        gp.stageCount=2; gp.pStages=stages; gp.pVertexInputState=&vi; gp.pInputAssemblyState=&ia;
        gp.pViewportState=&vp; gp.pRasterizationState=&rs; gp.pMultisampleState=&ms;
        gp.pColorBlendState=&blend; gp.layout=layout; gp.renderPass=pass;
        CHECK(vkCreateGraphicsPipelines(dev,VK_NULL_HANDLE,1,&gp,nullptr,&graphics));
    }
    void save(VkCommandBuffer cmd,VkImage real,unsigned bank) {
        if (native) return;
        auto dst_image = refs[bank].im.image;
        transition(cmd,dst_image,discard,dst);
        copy(cmd,real,dst_image,logical);
        transition(cmd,dst_image,dst,sampled);
    }
    void draw(VkCommandBuffer cmd,unsigned slot,unsigned screen,unsigned bank,
              VkImageView a,VkImageView b,VkImageView m,VkImageView canvas,uint32_t rotation,bool sgsr) {
        if (!native) { a=refs[bank^1].im.view; b=refs[bank].im.view; }
        uint32_t options=(rotation / 90u) | (sgsr ? 4u : 0u);
        const auto set=sets[slot];
        VkDescriptorImageInfo reads[]={{sampler,a,sampled},{sampler,b,sampled},{sampler,m,sampled},{sampler,canvas,sampled}};
        VkDescriptorBufferInfo ssbo{bias,slot*stride,16};
        VkWriteDescriptorSet writes[5]{};
        for (unsigned i=0;i<5;++i) {
            auto &w=writes[i];
            w.sType=VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;
            w.dstSet=set; w.dstBinding=i; w.descriptorCount=1;
            w.descriptorType=i==3 ? VK_DESCRIPTOR_TYPE_STORAGE_BUFFER : VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
            if (i==3) w.pBufferInfo=&ssbo;
            else w.pImageInfo=&reads[i==4 ? 3 : i];
        }
        vkUpdateDescriptorSets(dev,5,writes,0,nullptr);
        {
            vkCmdBindPipeline(cmd,VK_PIPELINE_BIND_POINT_COMPUTE,compute);
            vkCmdBindDescriptorSets(cmd,VK_PIPELINE_BIND_POINT_COMPUTE,layout,0,1,&set,0,nullptr);
            vkCmdDispatch(cmd,1,1,1);
            VkMemoryBarrier mb{VK_STRUCTURE_TYPE_MEMORY_BARRIER};
            mb.srcAccessMask=VK_ACCESS_SHADER_WRITE_BIT; mb.dstAccessMask=VK_ACCESS_SHADER_READ_BIT;
            vkCmdPipelineBarrier(cmd,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
                                 0,1,&mb,0,nullptr,0,nullptr);
        }
        VkRenderPassBeginInfo begin{VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO};
        begin.renderPass=pass; begin.framebuffer=fb.at(screen); begin.renderArea.extent=display;
        vkCmdBeginRenderPass(cmd,&begin,VK_SUBPASS_CONTENTS_INLINE);
        vkCmdBindPipeline(cmd,VK_PIPELINE_BIND_POINT_GRAPHICS,graphics);
        vkCmdBindDescriptorSets(cmd,VK_PIPELINE_BIND_POINT_GRAPHICS,layout,0,1,&set,0,nullptr);
        vkCmdPushConstants(cmd,layout,VK_SHADER_STAGE_FRAGMENT_BIT,0,sizeof(options),&options);
        vkCmdDraw(cmd,3,1,0,0);
        vkCmdEndRenderPass(cmd);
    }
};
