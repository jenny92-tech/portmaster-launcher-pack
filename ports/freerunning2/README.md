# Free Running 2 · 3D极限跑酷

ARM64 Linux 私测包（吹米已验证），使用已离线准备的游戏与 Linux Player，不能直接打开未经处理的 .unity3d。仅供自用，不分发游戏资源。依赖 PortMaster LÖVE 11.5 和 Weston 0.2，以及可用的 joydev 手柄、XWayland、GLES 3、Linux 手柄输入与私有挂载权限。按键和显示组件直接用 Rudroid HostConfig 读取 config.toml。

L1 切换鼠标，左摇杆移动，方向键微调，A 点击，B 右击。进入游戏后关闭鼠标，X/Y 确认，A/B 跳跃，Start 暂停，Start + Select 退出。设置页只修改显示模式、帧率、过滤和启动鼠标，保留自定义绑定。

在仓库根目录运行 bash ports/freerunning2/prepare.sh GAME_DIR RUDROID_DIR ARM64_DIR，随后 bash _kit/dist_port_zip.sh freerunning2。GAME_DIR 为已准备的专用私有输入目录，ARM64_DIR 为 unity_loader_web/build.sh 输出目录。安装脚本到 Roms/PORTS，数据目录到 Data/ports。
