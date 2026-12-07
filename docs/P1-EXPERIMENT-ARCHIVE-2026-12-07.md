# P1 — 实验资料封存回执（2026-12-07）

状态：**E01–E03 已完成（含明确记录的历史缺失）；E04 实验资产退役待执行。** 产品 pin b72dc699430b870bc46cbc18933e64ab2e6c4360；验收统计、资格及生产门槛不变。P2 为长期专项研究；P3 尚待。参见 [P1 收口](P1-B-RETEST-AND-P1-CLOSE-2026-12-07.md)、[R12](R12-FREEZE-AND-QUALIFICATION.md)。

## 1. 封存范围与完整性

操作者在 Workspace01 管理工作区的仓库根目录下建立 `_archive_/P1-2026-12-07/`，通过本地 .git/info/exclude 排除，不提交原始档案至公开 GitHub。保留 workspace-logs/ 与 final-state/ 两套原始资料及独立 SHA256SUMS。E01 12目录、350原始文件、无符号链接、复制失败0、源目标 diff 通过；五份预期早期日志缺失，已记录。E02 三台机器各 state.tar/system.txt/journal.log，9/9采集 rc0、3/3 TAR 清单通过；R02 无 Observer 可选目录属预期。E03 两套 SHA256SUMS 校验通过、总占用 du -sh 4.2M（非精确字节数）。

| 清单相对路径 | 清单文件 SHA256 |
|---|---|
| workspace-logs/SHA256SUMS | a572fd474fbfa692b30287c3407ae020bf0b589fc27c4a9bd70e60ce85cb3898 |
| final-state/SHA256SUMS | 7c91be018102ab7b5132af5fed29f2d501d8156f869892a326ccbe1111c00fd2 |

证据来源为操作者 E01/E02 终端回执及 E03 上传文本 20261207-090830（11273字节，256个换行；SHA256 60f0fd94798105977f4f4f69b842584330226011c99ed9baeabd0175934976c6）。本次审核该文本，不直接读取操作者本地 TAR、全部日志或独立 hash 清单；采集非原子快照。清单校验说明归档内容与采集时生成的清单相符，不证明早期所有日志仍完整或业务历史原件全部存在。原始归档需纳入操作者独立持久备份，不以 Git 排除规则代替备份。

## 2. 历史保护与 audit

从 TAR 原件读取并验证九份 protection 字段；以下 resource ID、原因及镜像映射与历史回执对应。均 publish=yes；旧保护未解除。

| 容器 | Port | Resource ID | Protection / Reason |
|---|---:|---|---|
| nbd-test | 10922 | dd4e565ff0b546698e78ede6371e16d2 | blocked / server_exit_unconfirmed |
| nbd-test-r04 | 10935 | 036442c303fa474abbf7ed57128753d0 | blocked / close_timeout |
| nbd-test-r04 | 10936 | c17351ba978746f594e729c35e133a9e | blocked / server_exit_unconfirmed |
| nbd-test-r04 | 10937 | 25c059f1e4a24f08a85843347c7b5b31 | blocked / close_timeout |
| nbd-test-r04 | 11041 | e0c9b80e7b78441e9686d1bb74817798 | blocked / server_exit_unconfirmed |
| nbd-test-r04 | 11052 | 2a18e0bf47954847ba66b88c681087f5 | blocked / server_exit_unconfirmed |
| nbd-test-r04 | 11053 | 288d503fa20e458b8b8f29e9155725ec | blocked / close_timeout |
| nbd-test-r04 | 11078 | 9dd90409d91e407c882f53f0cfa96289 | blocked / server_exit_unconfirmed |
| nbd-test-r04 | 11085 | fab2f0351a2845739e6a0a2fa3473666 | held / - |

四份 audit 原件在 nbd-test-r04/state.tar 的 var/lib/nbd-server/resources/unlock/ 内；文件名对应 R11 11087–11090 的四个 Resource/Session 与审核 Epoch，计数4，整套 TAR 受归档清单校验。此次未单独复核每份 audit 内部所有字段或重算与历史 audit 的逐文件 hash。旧 /run 已随历史重启部分消失，本次仅保存现存运行事实。

## 3. Journal 与采集时原生状态

| 来源 | 日志行数 | 首条/末条（EST） |
|---|---:|---|
| nbd-test | 255 | 2026-12-06 03:43:21 至 03:52:02 |
| nbd-test-r04 | 33552 | 2026-12-06 05:01:01 至 2026-12-07 02:44:18 |
| Sandbox00 | 1306 | 2026-12-06 04:58:54 至 2026-12-07 04:05:25 |

合计35113行；项目相关现存 Journal 已导出，不保证全部历史 Boot 或原始终端记录可重建。R02 10922 的 late_client_facts 明确保留 failed/server_exit_unconfirmed/native=success/device=disconnected/qemu signal/killed/KILL/released=no。两服务器采集时无 qemu-nbd 报告，TCP 状态只有 LISTEN；nbd-test 仍有 11120 及 10922 listener（Recv-Q=0），nbd-test-r04 仅有 NBD control 11120 listener。Sandbox00 nbd0=0B、无 PID、holders 空、unit inactive/dead、Result=success、MainPID/ControlPID=0、Job 空。这是采集时证据，不代替退役时实时检查。

## 4. 已知缺失

- /tmp/R02-20261206-034029.vbkucJAf.log
- /tmp/R02-20261206-034300.lMxKHPBc.log
- /tmp/R02-resume-20261206-034732.khh5XqqY.log
- /tmp/R04-20261206-045846.EcbjHF2A.log
- /tmp/R05-20261206-120456.sNq7yiRo.log

上述五份在原预期路径未找到，已有 [R02](R02-LIVE-VALIDATION-2026-12-06.md)、[R04](R04-LIVE-VALIDATION-2026-12-06.md)、[R05](R05-LIVE-VALIDATION-2026-12-06.md) 回执及现存 Journal 部分补充，仍如实保留缺口。不补造、不重跑以替代历史、不声称永久丢失。所有七个主要 M2/P1 运行目录、两个明确部署调查目录以及三个额外目录已复制。E01 COMPLETE WITH DOCUMENTED GAPS；E02 CAPTURE PASS；E03 LOCAL CHECKS PASS。

## 5. 退役范围与约束

本次操作者决定永久退役专用实验容器及无业务价值的实验 QCOW2，不保留完整 rootfs 或镜像副本；保留原始配置/持久状态/运行期档案/日志作离线证据。历史保留要求不再意味着无限期保存已结束的实验环境；这是特定实验资产的退役决定，不是产品保护或 audit 保留政策的修改，不是对受保护镜像的重新授权。不得 Unlock、Remove、篡改权威档案或重用受保护镜像绕过保护。归档档案不是新环境的可直接导入权威。未来 P2 可重新制造独立样本，但不称恢复同一历史现场。

E04 尚未执行。须先核对实时全部设备、挂载/holders、原生 unit/进程、监听及队列、容器设备映射和独立存储卷使用者，排除任何生产或其他实验业务；核实归档确实不依赖待删除对象并有适当独立备份。旧 nbd-test 的 10922 listener 必须随安全停止实验实例关闭，不能以旧采集状态直接授权删除。先停止并核对专用容器，再删除；仅处置明确归属的实验镜像，不删除共享存储卷或其他实例数据。不操作生产容器，不删除 Sandbox00 主机。最后由操作者提供实际退役回执，未执行不记 PASS。全部 Q01–Q12 OPEN，E3/生产准入不变。
