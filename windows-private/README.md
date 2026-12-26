# Windows 隐私屏定制版

基于 rustdesk/rustdesk 1.5.5，源提交 c8fcee54fa301850cbe22190e0c2dc38ba4f67bf。此仓库只发布 Windows x64 私有补丁。

- 模式 1 采用纯黑遮罩，开启时隐藏实体屏光标，正常退出时恢复。它不会关闭屏幕背光。
- 模式 2 对新申请但仍未激活的 Amyuni 输出保留现有活动路径，只添加可用的 Amyuni 输出，等待系统完成切换。请求被取消且切换成功时，按连接 ID 撤销。多屏环境可能改变显示布局。
- Windows 原有在线更新查询已停用。启用“检查更新”后，主界面启动时由当前用户运行本机脚本，每个自然日成功检查一次。仅接受本仓库最新正式 Release 的 v主版.次版.修订-win.序号 标签，按数字比较。点击提示只打开发布页。GitHub CLI 要先登录。脚本不会下载安装包，也不调用模型。

## 安装与验证

v1.5.5-win.2 是从 v1.5.5-win.1 升级的增量补丁。原版 1.5.5+73 需先安装 win.1。解压完整压缩包，在管理员 PowerShell 运行 Install.ps1。程序会备份原 DLL，重启服务并校验文件。定制 DLL 没有官方签名。切勿直接安装官方客户端覆盖本目录。

在远端选择模式 1 并开启隐私模式，确认实体屏全黑、移动鼠标无光标、手机可操作。关闭后确认显示和光标恢复。测试模式 2 前请确保有备用远控通道。退出后检查物理屏布局。

## 维护

使用仓库锁定的子模块、Flutter Rust Bridge 1.80.1 和官方 Windows 构建依赖。执行 cargo build --release --lib --features flutter,hwcodec,vram --locked 生成核心。用 cargo test --release --lib --features flutter,hwcodec,vram --locked privacy_mode:: -- --test-threads=1 回归。

模式 1 使用 rustdesk-org/RustDeskTempTopMostWindow 提交 ecd8d6a139eee76845ea66423fb739af450fda90。在该仓库应用 mode1.patch，再以 Release x64 编译 WindowInjection。许可证见 LICENSE-mode1.txt。

升级时先合入官方变更，重新验证两个模式和导出接口，更新检查脚本版本和安装器允许的上一版本哈希。仅在验证后发布私有 Release。禁止将本机配置、凭据、备份或个人日志纳入版本库。

## 自动跟踪正式版

私有仓库 main 上的 private-windows.yml 每天北京时间 06:23 检查一次官方 releases/latest。仅处理高于最新私有正式版本的 x.y.z 稳定版。手动运行且版本相同时只校验补丁。定时任务在最近五次失败记录中发现同版本已尝试后跳过，修正后可手动运行。保留账户 Actions 的零美元超额预算和到限停止设置。

自动任务对固定的官方提交应用 privacy.patch，黑屏组件使用 mode1.patch 和前述固定提交。保持上游 Windows x64 MSI 的界面，编译核心和遮罩。发布前检查隐私测试、导出接口、程序版本和包摘要。发布权限仅授予最后一个独立任务。原有上游工作流归档在 .github/upstream-workflows，防止其夜间构建和发布任务误触发。

每个新版本生成 vX.Y.Z-win.1 补丁。自动发布不会安装到本机。升级时在电脑旁操作，先安装对应官方 x64 MSI，再以管理员运行解压后的 Install.ps1。安装补丁前至验证完成期间不要依赖隐私屏。保留旧版安装包以便跨版本回退。实体屏、光标和 Amyuni 驱动需要另行验证。
