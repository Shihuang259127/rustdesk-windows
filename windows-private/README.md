# Windows 补丁维护说明

## 选择安装包

- 首次安装使用官方 Windows x64 MSI，默认安装目录为 `C:\Program Files\RustDesk`。应用补丁前先退出远控，并保留其他访问方式。
- 1.5.5+73 可直接安装公开版 win.2。已装早期 win.1 或公开版 win.1 也可以升级。安装脚本会核对主程序版本和两个 DLL 的 SHA-256 组合，其他版本会停止安装。
- 在 PowerShell 运行 `Get-FileHash .\rustdesk-1.5.5-win.2-public.zip -Algorithm SHA256`，与 Release 中的摘要对照。解压全部文件，在管理员 PowerShell 中运行 `.\Install.ps1`。请勿单独下载仓库中的脚本运行。
- 如需回退，在本机停止 RustDesk 服务并退出客户端，用安装时输出的 `backup-private-*` 目录还原 DLL 和原有更新脚本。若原来没有更新脚本，移除补丁新增的脚本。重新启动服务。跨官方版本回退需安装匹配的官方 MSI。
- 验证模式 1 时检查实体屏和光标。模式 2 依赖 Amyuni 虚拟屏，需分别验证手机画面、实体屏和退出后的布局。若远端黑屏，先关闭隐私模式并切回模式 1。

## 更新来源

启用“检查更新”后，Windows 客户端启动时调用 `Check-PrivateUpdate.ps1`。文件名和缓存名为兼容旧版保留。脚本匿名读取本仓库最新正式发布页的跳转地址，不消耗 GitHub REST API 配额，每个自然日成功检查一次，只接受 `vX.Y.Z-win.N` 正式标签，按数字比较。用户确认后仅打开发布页。可运行 `.\Check-PrivateUpdate.ps1 -Force -CheckOnly` 自检。

[发布工作流](../.github/workflows/private-windows.yml) 每天北京时间 06:23 计划检查官方正式版。仅当上游版本较新时，才构建 Windows 补丁。手动运行且版本相同时只验证补丁。最近五次失败中有相同版本的准备任务时，定时检查跳过重试，修复后可手动触发。只有发布任务可写入仓库。

## 源码与验证

仓库中的客户端快照基于 [RustDesk 1.5.5](https://github.com/rustdesk/rustdesk/commit/c8fcee54fa301850cbe22190e0c2dc38ba4f67bf)。后续自动发布会在 Release 中记录实际的上游提交。复现时请取该提交及子模块，在干净的上游目录应用 [privacy.patch](privacy.patch)，不要对已修改的快照重复应用。对 [遮罩组件固定版本](https://github.com/rustdesk-org/RustDeskTempTopMostWindow/tree/ecd8d6a139eee76845ea66423fb739af450fda90) 应用 [mode1.patch](mode1.patch)。

工作流使用 Flutter Rust Bridge 1.80.1 生成绑定，通过 MSBuild 构建 Release x64 遮罩。准备好工作流中的工具链和依赖后，在上游目录运行以下命令。

```powershell
cargo build --release --lib --features flutter,hwcodec,vram --locked
cargo test --release --lib --features flutter,hwcodec,vram --locked -- privacy_mode:: virtual_display_manager:: --test-threads=1
```

构建时将 Rust 源路径映射到通用目录，让链接器只记录 PDB 文件名。打包时 [Test-BuildPaths.ps1](Test-BuildPaths.ps1) 检查 DLL 中的用户目录、构建目录和绝对 PDB 路径，命中即停止。随后检查导出接口、程序启动版本和压缩包摘要。自动测试无法验证实体屏是否真的被遮挡。

1.5.5 的两个公开 ZIP 沿用对应标签的原始 DLL，仅对只读数据段中的编译目录和 PDB 路径脱敏，可执行代码未改动。安装和更新脚本来自公开化修订，压缩包摘要随之变更。
