-- INPUT: shared Launcher Pack settings framework
-- OUTPUT: validated choices for the Web Player session
-- POS: Free Running 2 settings
local launcher = require("launcher")
launcher.define {
    id = "freerunning2",
    title = {en="Free Running 2", zh="3D极限跑酷"},
    credits = {{"credit_porter", "Bili 解腻Jenny"}},
    fields = {
        launcher.select {key="scale", env="FR_SCALE", label={zh="画面模式", en="Display"},
            options={{"aspect",{zh="等比居中",en="Fit"}},{"stretch",{zh="全屏拉伸",en="Stretch"}}}},
        launcher.select {key="fps", env="FR_FPS", label={zh="帧率上限", en="FPS limit"},
            options={{"0",{zh="不限",en="Unlimited"}},{"15","15"},{"20","20"},{"30","30"},{"60","60"}}},
        launcher.toggle {key="mouse", env="FR_MOUSE", default="on",
            label={zh="启动时显示鼠标", en="Mouse on start"}},
        launcher.toggle {key="sharp", env="FR_SHARP", label={zh="锐利缩放", en="Sharp scaling"}},
    },
}
