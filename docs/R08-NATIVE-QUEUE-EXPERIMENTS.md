# R08 — 原生队列清理研究与 R09 实验资产

日期 2026-12-06；状态：R09 两项实机 PASS，范围及限制见 [R09 回执](R09-LIVE-VALIDATION-2026-12-06.md)；完整 Unlock 仍未实施。产品底本 c923c60 不变。依据 [Unlock v0.3](M2-UNLOCK-DESIGN-DRAFT.md)、K-U-04、K-G-06、K-P-06。目标是在写 Unlock 产品之前比较被动 FlushPending 和有限原生监听重置；不能从本研究推出完整双客户端身份隔离或生产准入。

## 1. 两个集成用例

| Case | 准备 | 受控操作 | 成功证据 |
|---|---|---|---|
| Q03-NQ-FLUSH | 新 Managed/no，Published/Clear/Idle，无预约 | 真实持 R，建立两条本容器回环 TCP，不发 NBD 数据；确认监听接受队列 >=2、实际 export wrapper 等 R；释放 R | 无 Admission 的 wrapper 被拒绝；两探针收到 EOF/reset、无数据；原 listener inode 不变；权威 hash 不变、队列空；随后同资源真实 Core I/O 和 normal 退出 |
| Q03-NQ-RESET | 新 Managed/no，复用真实 QEMU SIGKILL 和客户端 failed 的 R07 case_fault | 同样构造两条等待 TCP；持 R 时仅提交非阻塞 native stop 或 restart 请求，立即释放 R；Stop/Start 分开观测中间 down，再启动原 socket；另一次 Restart | 两探针明确关闭、原 listener inode 更换、服务/Job 安静、队列空；完整原保护/Publication/ownership/Session/Run hash 不变；新 Admission 继续拒绝 |

NQ 操作在固定专用实验服务器内执行，使用已分配端口、精确镜像路径及模式、原生 unit 身份和 G→R 锁。无合法活跃导出或预约时才发起；仅人为制造尚未取得归属的 wrapper，绝不停止有合法占用的 QEMU。无客户端协议注入、不使用 Python 或新软件包；Bash /dev/tcp、GNU dd/timeout、flock、ss、systemctl、/proc/net/tcp。服务等 R 期间从 ss 观察已完成握手的接受队列；不将 SYN 半连接或 TIME-WAIT 当成同一事实。所有外部命令超时仍按原运行器安全停止。探针只收一字节，不发送 NBD 握手；EOF/reset 与超时、未知错误区分，收到数据视为安全停止，不能把超时当作断开证明。接收结束后实际原生状态重新核验。对 G/R 释放及 native Job 的观测不等于完整事务原子性证明。

## 2. NQ 证据映射

| ID | 本批可取得的证据 | 仍缺少 |
|---|---|---|
| NQ01 | 拒绝激活时 FlushPending 清理实际接受队列 | 真实活跃 QEMU 期间第二数据连接、正常/异常退出组合 |
| NQ02 | 有等待连接的 Stop/Start，中间 down、恢复及 inode | 完整生产网络与合法活动竞争 |
| NQ03 | 同一 Blocked 样本的 Restart 与 NQ02 对照 | inode 只是本实验的辅助身份，不证明所有系统版本 |
| NQ04 | R 持锁时仅非阻塞提交，释放 R 后 native Job/Finish 可结束，G 保持 | 产品 Unlock 跨锁重取、其他管理竞争、超时 Job 等完整矩阵 |
| NQ05 | 观察 Stop 成功但未 Start 的真实中间事实，原保护 hash 不变 | 尚未实施 transition，不能声称实际命令中断诊断/重试或注入 Start 失败验收 |
| NQ06 | FlushPending 后同资源真实新 Core；Reset 后原 Blocked 不允许 Admission | 合法 Unlock 后同 Publication 直接连接与两个独立客户端旧连接竞争 |

不建立合成 transition 到部署环境，不通过直接编辑 Protection/Ownership/Session 测试解锁。NQ05 的真正故障/诊断/重试以及 NQ06 的 Unlock 正向路径等待产品实现之后，在新样本上实施。若 Stop/Restart 失败，保留 Blocked 和实际 Socket，不盲目恢复。已经提交原生状态变更而不能核实 Job/原生状态已收敛时，以 SAFETY STOP 阻断后续变更；已知安静边界上的证据不足记 INCONCLUSIVE。测试脚本的 probe fd 由进程退出关闭，不杀旧 QEMU；原生 Job 可能仍在处理，因此不可把本地退出视为远端停止的证明。R09 不解除此样本；随后若执行已批准冷启动，原持久保护必须保持，冷启动前证据另存。

## 3. 策略裁定

先收集真实结果，不提前认定 C (Restart) 与 B (Stop/Start) 等价。若原生残留清理可证且收益明确，才在 Unlock v0.3 下采用有限重置 + 既有 transition 路径。若未取得有意义的安全收益或无法证实，优先被动审核；不会把主动清理扩展为自建队列系统。任何策略均不能替代外部旧客户端停止重连及 Q03 独立客户端身份边界。产品代码仍冻结，Unlock 入口仍拒绝，Q07 OPEN。

R09 实测：11077 FlushPending 保持 inode 17877298，两个 EOF；11078 Stop/Start inode 17894608→17900393，两个 EOF；Restart inode 17900393→17902228，两个 reset；均 2→0、0字节、权威不变。候选 Restart 有主动监听更新边界，但不是已证实全面优于被动方案；具体选型进入 R10 实施审核。
