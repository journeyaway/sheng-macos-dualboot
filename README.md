# sheng macOS 27.3 dual-boot build

这是小米平板 6S Pro 12.4（`sheng`，SM8550，16 GB RAM）的 macOS 27.3
（`26C5035r`）双系统构建仓库。它基于 UniXNU-sheng **v1.0.1**，在构建时加入
四个补丁：

| 补丁 | 作用 |
| --- | --- |
| `patches/core.patch` | 允许 `[userdata] target_partition = "unixnu"`；把 `unixnu` 分区名传给 ShengUfs；检查根镜像 + Data + 日志区是否放得下 |
| `patches/device.patch` | 把 macOS 根镜像目标改为 `unixnu`，Data 卷设为 450 GiB，boot 镜像上限 192 MiB |
| `patches/sheng-ufs.patch` | ShengUfs 按编译期宏查找 `unixnu` GPT 分区，而不是写死 `userdata` |
| `patches/gopframebuffer.patch` | 去掉 GopFramebuffer 对已移除的 `sheng_display_standby_mmio_ready` 弱导入，改用无该符号时的回退路径；避免 arm64e 内核链接失败 |

构建输入固定在：

- UniXNU `e839161d2405ef2fcb4bea26ba72e6203aabc1bf`
- UniXNU-sheng `9214e84fac52828652912210aa9cd185063a399b`（v1.0.1）
- GopFramebuffer `526b52c107b3ed530683c0ae14dde0e400f4d24b`（UniXNU 的子模块）
- uefi-sheng `f8cd5789f33614fabee0901fbb512b050efbaa58`
- NativeMetal `6e484f522ef620d1fa93a58a32f3f27ea054b43e`
- ShengUfs `d9cdb02ce0f9a601224612cbbc791dc71c101801`

## 使用方法

1. 把本目录推送到你自己的 GitHub 仓库（建议 public，macOS runner 不消耗私有额度）。
2. 在 **Settings → Secrets and variables → Actions** 中设置：
   - Secret `UNIXNU_UNIQUE_CHIP_ID`：8～16 位非零十六进制平台种子。
   - Secret `UNIXNU_LAB_PASSWORD`：初始管理员 `unixnu` 的密码。
   - Variable `UNIXNU_ARTIFACT_RECIPIENT`：`age` 公钥（以 `age1` 开头）。
3. 确认 **Settings → Actions → General → Workflow permissions** 为
   **Read and write permissions**（工作流末尾要创建 draft release）。
4. 运行 **Actions → sheng macOS dual boot → Run workflow**。
5. 构建成功后，产物在一个 **draft release** 里，文件名形如
   `sheng-macos-<run-id>-<attempt>`。用私钥 `age -d` 解密，再拼接
   `unixnu-root.img.zst.age.part-*`、解压得到 `unixnu-root.img`。

产物：

| 文件 | 内容 |
| --- | --- |
| `boot-16gb.img.age` | 16 GB RAM / 16 KiB CPU 页的启动镜像 |
| `unixnu-root.img.zst.age.part-*` | 分卷加密的根镜像（刷入 `unixnu` 分区） |
| `unixnu-root.json.age` | 根镜像 SHA-256、所需容量、目标分区、刷写命令 |
| `data.dbr.age` | 450 GiB Data 种子，升级时保留 |
| `package.manifest.json.age` | 构建来源与产物哈希 |
| `SHA256SUMS` | 加密文件校验和 |

## 运行方式

工作流在 `macos-26` 上创建独立的构建工作区，检出上述输入并逐个应用补丁，
然后执行 `build-macos.sh`。脚本会拒绝以下构建：

- 平台种子不是 8～16 位非零十六进制；
- `NativeUfs.command.json` 中没有 `-DUNIXNU_SHENG_ROOT_PARTITION="unixnu"`；
- `boot-16gb.img` 超过 201,326,592 字节（192 MiB）；
- `unixnu-root.json` 的目标分区不是 `unixnu`，或 root + Data + 日志区超过配置容量。

## 许可

上游补丁与脚本遵循 UniXNU 的 BSD-2-Clause-Patent。Apple 的 IPSW 与本仓库无关，
不随仓库分发；构建时从 Apple 官方地址按需读取。
