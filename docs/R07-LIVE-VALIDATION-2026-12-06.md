# R07 — M2 第一次广覆盖实机验收成果（2026-12-06）

状态：16 个代表性实机用例 PASS（E2，限定各自已证明的范围），8 个 DEFERRED。所有 Q 保持 OPEN；不构成 E3 或生产准入。

## 1. 证据来源及底本

- 产品：M1 冻结 c923c60050e419240ae24e6c3dd7ecede2d3fcac；工具：57084cc9e36a7e4a2cb43b43622b2f461db72a8f。
- 用户提交的完整终端文本：20261206-204726；3586 个换行（末行无换行，3587 行）；原文件 SHA256 6f4443488b6461e1d6f529ef75c9d5531b2fd2d42711b1675b9ca8d6d809da1f。
- 原始运行器目录 /tmp/NBD-M2-20261206-144949.sDJPREl9；实验镜像 /srv/images.nbd/M2.ezsSyvyX。原始目录仍由操作者保全，本仓库仅归档核对后的回执，不宣称已复制远端原始文件或补齐缺失证据。
- 固定 Sandbox00 与 ct:nbd-test-r04；镜像卷 ext4，登记/持久目录在容器 btrfs rootfs，/run 为 tmpfs。预检 PASS：代码 hash、历史保护、原生模板、空闲设备；原生 .device Before 警告仍存在。
- 首次 execute 算术错误在远程预检前发生，57084cc 修复及离线 selftest 通过。此次完整执行未改产品。

## 2. 结果

| Case | Port | Result | Seconds | 已证事实 |
|---|---|---|---:|---|
| Q01-STATIC | 11040 | PASS | 136 | Add/Modify 同身份、Publish、拒绝非静态修改/删除及 Native Admission、Unpublish/Remove；镜像保留 |
| Q01-ADD-RACE | 11041/42 | PASS | 117 | 并发 Add rc=0,0；独立 Resource ID；合法退役 |
| Q04-ALIAS | 11043/44 | PASS | 120 | 同 inode 硬链接 image_conflict，未生成第二持久档案 |
| Q03-RESERVE-RACE | 11045 | PASS | 147 | 两个 Session 一 admitted 一 rejected；同轮重试 hash 不变、Held 拒绝 Unpublish、not_started receipt |
| Q09-EXPIRY | 11046 | PASS | 179 | 真实预约、Scan 到期、同 SID 重放拒绝 |
| Q05-CORE | 11047 | PASS | 179 | observe=no、实际 4KiB I/O、同轮 normal / Clear / done / released=yes |
| Q05-REPLAY | 11048 | PASS | 313 | 旧 Confirm 不改变新 Held；超过 150s 仍存在的旧档案失去重放资格 |
| Q08-OBSERVER | 11049 | PASS | 219 | 真 worker SIGKILL、Gap、I/O、Recovery、Core 正常退出、观察者独立停止 |
| Q08-H-LOCK | 11050/51 | PASS | 298 | H 持锁前后冲突码75、独立预约到期、原 Core hash 不变、恢复 I/O 及 normal |
| Q03-FAULT | 11052 | PASS | 160 | 真 QEMU SIGKILL、Blocked、拒绝新 Admission/Unpublish/Unlock、同轮客户端 failed |
| Q05-CLOSING | 11053 | PASS | 260 | 原生真实 attach/detach + 手工协议 Close，不 Confirm，真120s 后 Blocked |
| Q10-READONLY | 11054 | PASS | 142 | Status/show/check 不改预约档案 |
| Q09-SCALE | 11055–62 | PASS | 368 | 八个新增同时发布（非同时活跃）、初步开销 |
| Q06-INIT-RESTART | — | PASS | 136 | 普通 Initialize restart 保持 Epoch 与持久 hash |
| Q09-EVENT-EXPIRY | 11063 | PASS | 197 | 停 Scan、过期 Status 仍只读、真实 Export 拒绝 rc1、恢复 Scan |
| Q06-COLD | 11064 | PASS | 296 | 受控容器重启、新 Epoch、29 份权威文件 hash 一致、五个 Blocked socket 关闭、新正常轮 |

累计用例 3267s（54m27s，含运行器及证据开销，不含预检）。DEFERRED：Q02-POWERLOSS、Q03-INDEPENDENT、Q07-RECOVERY、Q09-IO、Q10-NETWORK、Q10-CENTRAL、Q11-INSTALL、Q12-NATIVE。无 FAIL/INCONCLUSIVE/BLOCKED/SAFETY STOP 测试结果；产品 Blocked 是预期负向结果，不是测试失败。

## 3. 关键证据与限制

- 11045 winner a563924ca5ac434a9f24b7342a6faedb，loser 836e351832d94abfb284cb23e8e2e830；receipt not_started。并发控制不等于两个独立客户端同时原生连接。
- 11046 deadline=968238cs，ended=968816cs，超期 5.78s。11053 deadline=1113014cs，ended=1113411cs，超期3.97s。11063 deadline=1195856cs；Export 在人为停 Scan 后主动审核，连接 rc1；延迟含工具发起操作时间，不作 SLA。
- 11047 Session dcce49caab1e4fc0876682f48f82586f / Run 97918f8aafac4099895d870c385c555a；写读 SHA256 e50513a895efe367ff0888d3a2be96d462ad209974ca5f2c0ad6a5c7393d9061 一致。
- 11048 旧 Session c5e465e57ac94f26976e135b699b13eb / Run ea243eec2a474d529f82932fd75a7cd0；新 Session 09d0c92a756c4136a63fafe38d137305；旧 Confirm 先 complete，150s 后 invalid_session，旧文件仍存在。未验证完整按需退役矩阵或精确等号时刻。
- 11049 Session 92a47b83981742aebfe6f3a69684ad6e / Run 0b177d5b6a094ba68e048b23f056277a；15:13:29 observer SIGKILL，15:13:58 gap elapsed_cs=3549，15:14:11 recovered elapsed_cs=4873；Gap 期间实际 I/O hash 一致，15:14:16 normal，15:14:41 单独停止 observer。
- 11050 Session 703ff0db441445ecb949c0a0d6fc8efd / Run 49b9cf30bf6448dfabe0569a0fd45327；11051 Session db0ecb6b66074c9bbbe3cfd22a5b5553；独立预约到期日志存在，但 F02 导致第二端口详细 state 未采集，不推断 ended 数值。
- 11052 Resource 2a18e0bf47954847ba66b88c681087f5 / Session 4c346ae1e8be41a1b256a1347e489921 / Run f1f6c79dd3b2474b8a752d9bf98badaa；server_exit_unconfirmed、released=no、旧 ownership occupied；客户端 Invocation 938e547f03074340b9962ebcd50f07e7，stop rc0 但 final failed/server_exit_unconfirmed/success/disconnected。
- 11053 Resource 288d503fa20e458b8b8f29e9155725ec / Session 6aec79bd8f60404fb77be18b12ec1a07 / Run 7e87816ccfd247ab8aeb2ff2a7c83822；close_timeout，released=yes、旧 ownership idle；手工协议不代表完整自动 Finalize 故障矩阵。
- 规模：8 个新增发布，setup205s，List5s（含远程调用）；Scan 单次样本744309us，MemoryPeak3719168B，CPUUsageNSec735170000；free 显示容器 used16MiB（非进程 RSS），/run/nbd-server 268KiB、observer8KiB、持久104KiB、/run 412KiB。非性能上限及长周期结论。
- 重启前 Epoch 24ac86dd2d6342fd9364849f83f5224e，受控容器重启后 Epoch 不同；29 份（登记册+28个资源持久文件）hash 比较通过，五个 Blocked listener inactive；11064 新正常轮 Session 9bfd622d1d5643de884e2973ab1fb4df / Run ef7b000bb84a43a8ada9aced6f85f1c4。非宿主失电或活跃 Held 冷启动。

## 4. 现场处置

11040–44 退役/拒绝，25 个新 QCOW2 与一个硬链接保留；11045–51、11054–64 No/Clear/Idle；11052/53 与历史10935–37 Yes/Blocked/Idle（新 Epoch 的 idle 不代表旧 Release）。历史10930–34 No/Clear/Idle。客户端 nbd0 0B、最后一轮11064正常，Observer 未安排；不清除档案、镜像或保护，不自动恢复配置。R02 10922 不动。原始证据需从 /tmp 外部归档，避免重启丢失；不提交完整未脱敏 Journal。

## 5. 问题台账与 R08 范围

| ID | 分类 | 事实 / 后续 |
|---|---|---|
| R07-F01 | 工具 | execute 算术错误；57084cc 已修 |
| R07-F02 | 工具/证据 | 25 个分配端口仅15个详细 evidence 段；缺11042/44/51、11056–62。远程调用继承 while read stdin 是可复现的机制；独立 FD、逐端口完整性、采集失败显式标记。已重启丢失的 /run 不补造 |
| R07-F03 | 工具/输出 | 重复 List 与跨用例 Journal 尾部；按用例及双端时间窗口归档，避免丢弃事件，完整快照独立存放 |
| R07-F04 | 既知原生 unit | Before=dev-nbd0.device ignored；随 Q10 审核，不修改发行版 unit |
| R07-F05 | 性能研究 | Scan 裁定延迟波动；样本非 SLA，不改期限 |
| R07-F06 | 工具/效率 | 多次独立 Incus/SSH 调用，端口分配重复扫描；合并只读检查并测量调用数量，保持每用例前后 guard 及实际业务断言 |

没有已证实需要立即修改产品主体的安全缺陷。R08 先归档及修 F02/F03/F06；Unlock、历史退役、网络及新故障矩阵另行实施；不为工具改动机械重复16个已通过用例，R09 选择代表性工具回归并扩充覆盖。全部 Q 仍 OPEN。
