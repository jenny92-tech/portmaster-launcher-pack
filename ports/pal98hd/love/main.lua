-- Settings only. PortKit owns navigation, persistence and the launch action.
local launcher = require("launcher")
local graphics = require("graphics")
local gfx = graphics.from_backends {
    available = {gles=os.getenv("PAL_GLES_OK")=="1", vulkan=os.getenv("PAL_VULKAN_OK")=="1"},
    order = {"gles", "vulkan"},
}
local port = launcher.define {
    id="pal98hd_jhaizhou", title={en="PAL 98 HD",zh="仙剑奇侠传 98 HD"},
    prelaunch={
        core_files={os.getenv("PAL_DATA_FILE") ~= "" and os.getenv("PAL_DATA_FILE") or "data/game/sss.mkf"},
        missing_msg={zh="请把一份原始 .pal98pak 放到 pal98hd_jhaizhou/data/，无需解压。",
                     en="Place one original .pal98pak in pal98hd_jhaizhou/data/ without extracting it."},
    },
    credits={
        {{zh="致敬原作",en="Original game"},"大宇资讯 · 狂徒创作群"},
        {{zh="高清版作者",en="HD edition"},"GitHub @jhaizhou-ops"},
        {{zh="游戏引擎",en="Engine"},"SDLPAL"},
        {"credit_porter","Bili 解腻Jenny"},
    },
    fields={
        launcher.select {key="backend",label={en="Graphics backend",zh="图形后端"},default=gfx.default_api(),env="PAL_BACKEND",
            disabled_values=gfx.disabled_values(),
            options={{"gles","OpenGL ES 3.0"},{"vulkan","Vulkan"}}},
        launcher.select {key="art",label={en="Artwork",zh="画面"},default="1",env="PAL_ART",
            options={{"1",{en="HD",zh="高清"}},{"0",{en="Original",zh="原版"}}}},
        launcher.select {key="lighting",label={en="HD lighting",zh="高清光影"},default="fast",env="PAL_LIGHTING",
            options={{"fast",{en="Smooth",zh="流畅"}},{"full",{en="Full",zh="完整"}}}},
        launcher.select {key="fx",label={en="Effects",zh="特效强度"},default="1",env="PAL_FX",
            options={{"0",{en="Off",zh="关闭"}},{"1",{en="Standard",zh="标准"}},{"2",{en="Strong",zh="强"}}}},
        launcher.toggle {key="crt",label={en="CRT filter",zh="复古滤镜"},env="PAL_CRT"},
        launcher.toggle {key="swap_ab",label={en="Swap A/B",zh="交换 A/B"},env="PAL_SWAP_AB"},
        (launcher.toggle {key="swap_xy",label={en="Swap X/Y",zh="交换 X/Y"},env="PAL_SWAP_XY"}),
    },
    pages={
        {title="title",rows={"art","lighting",(launcher.button("advanced","page:2"))},actions={"start","quit"}},
        {title="advanced_title",rows={"backend","crt","fx","swap_ab","swap_xy"},actions={"start","back"}},
    },
}

-- Game settings override the launcher's cached values on every visit.
-- Import only recognized values, leaving first-run defaults intact.
function port.on_load(_, state)
    if not gfx.supports(state.backend) then state.backend=gfx.default_api() end
    local f = io.open(love.filesystem.getSource().."/../data/direct-save/hd_settings.txt", "r")
    if not f then return end
    for line in f:lines() do
        local key, value = line:match("^(%a+)=(%d)%s*$")
        if key == "hd" and value:match("[01]") then state.art = value
        elseif key == "crt" and value:match("[01]") then state.crt = value == "1" and "on" or "off"
        elseif key == "fx" and value:match("[012]") then state.fx = value end
    end
    f:close()
end
