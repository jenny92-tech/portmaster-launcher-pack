# Je-仙剑98HD-jhaizhou

Je 复用 [pal98-hd 的 Linux PortMaster 包](https://github.com/jhaizhou-ops/pal98-hd/pull/2)，只增加 PortMaster 设置界面、设备适配和配图。致敬大宇资讯狂徒创作群与《仙剑奇侠传》九八柔情篇原制作团队。高清版作者为 [jhaizhou-ops](https://github.com/jhaizhou-ops)。

## 安装

1. 将 ZIP 解压到掌机的 `ports/`。TrimUI 分目录安装时，脚本和同名 PNG 放到 `Roms/PORTS/`，游戏目录放到 `Data/ports/`。
2. 把自己有权使用的一份原始 `.pal98pak` 放进 `pal98hd_jhaizhou/data/`，保留原包。原包直读无需解压、转码或挂载。
3. 运行「Je-仙剑98HD-jhaizhou」。设置界面依赖 PortMaster 的 LÖVE 运行时，缺失时使用当前设置直接启动。

原包模式的存档与游戏配置放在 `data/direct-save/`。旧版同名目录含有不同布局，请先备份并移开，避免覆盖旧数据。基础包和 Je 包分别保存进度。

## 设置

默认使用 GLES 和轻量光效。高级设置提供 Vulkan / GLES、A/B 与 X/Y 独立交换、CRT 滤镜和特效强度。换键仅影响游戏。支持 SDL Gamepad 的新版引擎按映射后的面键分组，Select + Start 退出。启动器从包内补充缺少的 rk3562-joystick 映射，已有按钮式映射只补空闲的十字键方向。已映射的左摇杆使用 SDL 标准轴。完整光效恢复景深和泛光。沿用上游走图节奏。

启动器调用同一个 `sdlpal-direct --probe-renderer` 检查两条图形路径。Vulkan 初始化失败且返回 78 时，只有通过 GLES 检测才重试。游戏退出或其他错误不会触发重启。手动运行启动脚本并传入 `--display-check` 可单独检查显示支持。

RK3562 上的 EmulationStation 服务交接仍待真机验证。没有活动图形会话时，由公共层在独立 systemd 单元中启动，取得游戏锁后暂停前端服务，退出或探测失败时恢复。非 root 账户需要固件允许免交互启动临时单元及停止、启动前端服务。

## 构建

早期构建验证使用 [公共引擎提交 eee0301](https://github.com/jenny92-tech/pal98-hd/commit/eee030193c94a93218ef4fec8cb69787616ae7ef)。上游合并前使用此提交的 [构建说明](https://github.com/jenny92-tech/pal98-hd/blob/eee030193c94a93218ef4fec8cb69787616ae7ef/unix/portmaster/README.md) 生成基础包。新版按键功能需要含 PAL_ExitChord 和 SDL Gamepad 事件处理的引擎包，早期提交不包含这部分。

```sh
bash ports/pal98hd/test_launcher.sh
bash ports/pal98hd/package.sh /path/to/仙剑98重置版.zip
```

输出为 `dist/Je-仙剑98HD-jhaizhou.zip`。公共包的中文入口原样放在 `pal98hd_jhaizhou/run-engine`，通过 `PAL_PORT_DIR` 指定安装目录。保留上游许可文件，分发前需核对源码提供义务和配图授权。
