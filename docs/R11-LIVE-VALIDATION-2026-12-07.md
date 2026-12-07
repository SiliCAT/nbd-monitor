# R11 — 极简 Unlock 实机验收成果（2026-12-07）

状态：4/4 PASS、5/5 COMPLETE、四种合法人工解除；E2，非最终生产准入。产品 b72dc699430b870bc46cbc18933e64ab2e6c4360；工具 c3e3d9623fd61123bb187cd37ba791803a09837c。CI 47745967798/job146387722259 success（原16+新增16项 E1，含非root拒绝）。源：用户终端文本 20261207-051128，711行；前轮审核 SHA256 0f5408ecdccc2a7789db195cdf29baebc5ee359a94f1149084fc20255ef3527e（本次回读文本，未重新取得原始字节计算）。原始目录 /tmp/NBD-M2-20261206-233958.DcvCJcRG；镜像 /srv/images.nbd/M2.yXY1fEAn；仅归档终端回执，未取得远端独立证据文件。操作者需持久保全原目录与此前部署现场。

| Case | Port | seconds | 采集 | Result |
|---|---|---:|---|---|
| Q07-REFUSE | 11086 | 200 | 1/1 | PASS |
| Q07-UNLOCK-IDLE | 11087 | 438 | 1/1 | PASS |
| Q07-UNLOCK-OCCUPIED | 11088 | 326 | 1/1 | PASS |
| Q07-LEGACY | 11089/90 | 685 | 2/2 | PASS |

累计1649s（27m29s）；全部采集 server_rc=client_rc=0，guard PASS。合法解除之后真实 I/O 和 normal/Unpublish。R07/R09/R10/R11 累计37次 PASS、33个不同用例；旧29项来自 M1，不当成新底本全量。

## 原保护身份及解除证据

| Port | Resource | 旧 Session | 旧 Run | basis |
|---|---|---|---|---|
| 11087 | 2b0fa2c9f7ad4cfa90ac936b7d332b16 | 81ab27471de24748a1c02855a4166f32 | be4fe51e922a46b99dbd460d630e2bf7 | native_released |
| 11088 | ede74627250a4223b16d69ee02ae07f8 | f39b76d35b6d4fa1b3c7e4a75a98ffa2 | 39509366f6244b5394963e4c83295139 | manual_native_release |
| 11089 | bd2ec586c5f940ff9da4e19ef4f8345f | cc8a1163abe1451f9508c6630a33bc93 | - (legacy receipt) | legacy_idle |
| 11090 | ed246351c48f4308aa46ee29f72270ea | de3e7c12caca41538dcd862c637f028e | - | legacy_idle |

11087 close_timeout、Blocked/Idle、raw success/exited/0/released=yes；11088 server_exit_unconfirmed、Blocked/Occupied、raw signal/killed/KILL/released=no。两者原 Service MainPID/ControlPID=0、Job空、ControlGroup空、Accept=no/FlushPending=yes、Socket listening/Recv-Q0。原 Publication 及 raw Run hash、原失败字段不变；listener inode 19238856→19238856、19288462→19288462；可靠 Clear/handoff done，原发布直接合法新轮。拒绝正常 Clear、活动/预约 Held、旧 CLI 参数及旧失败 Confirm；新 Held hash 不变。

遗留实验受控容器重启，旧 boot 3d51dab1fcab41478fc07c2cf1c381a1 / epoch 7a126cc473134d84a783af01266d4705 → boot 6e86013ca55f43f3878349202c050333 / epoch 00b47405a2104eb9941198cb6a86921f。62份（1登记+59状态+2人工依据）hash 断言一致。原两份 audit hash 130c7fddbe0389333fefbfc55276e089343f85206cadce076394dba3008ec62f、61fa009bcd50285cfe6a1a0d38c7aee05a9cb7c6d7b01d4400507cdb5bdb2eb4。11089 Blocked、11090 Held 进入新 epoch 后 Idle，无旧 Session/Publication；Unlock 后保持 publish=yes 但无监听，Admission not_published，显式 Publish 后真实新轮 I/O、normal、Unpublish。四份 audit 均校验通过；后两份未另行实测跨重启。旧保护原因与 raw 事实独立保存。遗留 Clear 未发布时 show reason=unknown 仅为可读性观察，不修改冻结代码。

## 部署工具 F01

首次部署在 FILES_REPLACED 后未收到 DEPLOY_PASS；首次四项实机均因共享预检 BLOCKED，未执行。现场目录 /tmp/NBD-R11-DEPLOY.n2ULPn7m，备份 /usr/local/libexec/.nbd-r11.ldh4kTyh。用户随后确认 authority.before/after diff 无输出，两脚本新 hash 验收通过，Control/Scan inactive、Job空；23:24 after 与23:28 STOP 相差约240s，疑似远端超时，未捕获确切命令或退出码，不能断言根因。管理员手动启动 Control/Scan，随后本轮预检及四项实机通过。R12 仅工具诊断/只读复核，保留旧 STOP，不重新部署。

## 保全与裁定

既有8份保护 10935/36/37、11041、11052/53、11078、11085 固定守卫全部通过；前7 Blocked、末 Held，不得擅自解除。另有独立 R02 10922 不动。本轮5资源正常退役发布；四份人工审核凭据保留。原始终端末尾有完整回执，但不将其当成全部远端文件审核。用户于 R12 确认方案 A：Unlock 不恢复遗留发布；主动 Restart/transition 不实施。未证实真实断电、跨宿主 Boot、独立客户端竞争、实际网络黑洞、中央日志、生产迁移或目标平台；Q07 主要业务 E1/E2 已证，完整适用矩阵 OPEN。