# R10 — L1 补充边界实验（实施候选）

日期：2026-12-06。基准：产品 M1 c923c60050e419240ae24e6c3dd7ecede2d3fcac；R09 回执、M2 台账与 Unlock v0.3。状态：R10 实机 7 PASS，见 [正式回执](R10-LIVE-VALIDATION-2026-12-06.md)。七项新用例，不复跑 R07/R09 已证实的22项，八个原延期仍延期。R10 不实施产品 Unlock、transition 或原生 Socket Restart，也不裁定最终 Unlock 策略。

| ID | 范围 | 触发及断言 |
|---|---|---|
| Q03-NQ-NORMAL | device | 新 Managed/no；实际 Core、I/O；两个无协议数据的回环 TCP 探针；实际活跃原 QEMU、接受队列2；合法客户端停止；同 listener、原 service quiet/listening、明确 EOF/reset、0字节、队列0；原轮 normal/Clear，同 Publication 新轮实际 I/O/normal |
| Q03-NQ-FAULT | device | 同样实际 Core/I/O及探针，精确 original Run/PID/QEMU SIGKILL；同 listener、EOF/reset/0字节/队列0；同轮 failed、原 Blocked/occupied 保留，拒绝新 Admission |
| Q03-PUBLISH-RACE | server | 新资源三次并行 Unpublish 与 Admission；任一胜者合法，绝不同时成功；原生 socket 与权威状态核验；预约获胜则合法 not_started 收尾；记录实际胜者，不保证两类结果都出现；不等于完整 Acquire 竞争 |
| Q04-FOREIGN-FAULT | shared | 两个新资源 A/B；A Published/Clear/Idle，无 native 活动/等待队列；B 真实活跃。A 镜像仅同目录改名，核验 inode，A status unknown/reject，B 实际 I/O、normal/Clear；A 权威 hash 不变，精确恢复原文件名，两资源合法 Unpublish |
| Q08-LATE-HEARTBEAT | device | observe=yes，无常驻客户端 worker，真实两轮 Core；手工发送相同旧协议 heartbeat，旧 Session 被拒绝，不修改新 Core hash 或新 observation last_cs/source；当前 heartbeat 仍有效、真实 I/O 与正常收尾。非已经取得旧快照后迟到 H 写入竞态 |
| Q09-R-DEADLINE | server | 真30s预约，在 server 持 R 跨 deadline+12s，核验保护/owner/current/session hash 不变，释放后 Scan 裁定 not_started / admission_timeout / done，旧 SID 不可复用；不伪造时间，不等于已排队 Export 或真实 I/O 停滞 |
| Q06-COLD-HELD | shared，末项 | 新真实预约 Held，无启动 QEMU、设备空闲；暂时停 Scan timer/service，保持原期限及权威，重启前完整证据；受控容器 restart，新 Epoch、全部持久文件 hash 不变，旧运行期身份消失、无 Publication/socket、新 Admission 拒绝；恢复 Scan 基础设施，保留遗留 Held |

## 原生等待队列实验解释

helper live-queue.sh 只读原权威、原 QEMU PID/start/invocation，实际检查初始空队列、两个回环连接进入 Accept Queue，以及原 QEMU 消失后 systemd Service quiet 和 Socket listening/无 Job、同一监听 inode。两探针不发送 NBD 握手，不取得块设备；明确 EOF/reset 与超时区分。在原 QEMU 存活时队列掉落或探针读到字节，说明可能已经被 QEMU 接受，记录 INCONCLUSIVE 而不是宣称 FlushPending 清理通过。NBD greeting 并非实际块数据越权证明；完整独立客户端竞争仍延期。采样不是无间隙观测，不能排除所有纳秒级竞争，也不构造 FlushPending=no 对照；结论限当前已启用配置与实际触发。若未形成真实队列，先关闭探针，在身份可信时完成合法原轮正常退出，再报告 INCONCLUSIVE。若原轮已被触发退出但探针结果不足，保留失败事实；不得强制解除或重新发布。原生调用或共享状态不确定 SAFETY STOP。无合法新 Admission 直到探针结束。

## 共享窗口与保全

仅使用固定 Sandbox00 / ct:nbd-test-r04 及新分配 QCOW2；不操作生产、历史10930–37/11052/11053/11078，保护 hash guard 保留。镜像路径故障仅限新资源，恢复必须核对原 dev:ino 和权威；若提交结果不确定保留现场，停止后续变更。重启前独立采集必须 COMPLETE；重启未确认不得盲目恢复服务。COLD-HELD 是预约 Held 的合法受控容器重启，不是实际活跃写入中断、宿主冷启动或掉电。末项保留的新 legacy Held 会使当前 quiet_shared 拒绝后续共享用例；不能为使测试继续而清除，后续须按新底本及实际身份安排。异常样本及新 Held 均留证，不自动 Unlock、清除档案或镜像。

## 出口

CI 检查七项选择、共享分类、冷启动末项、全部已登记函数、Bash/远端 heredoc 语法与既有 E1 回归；这些不是实机结果。R10 实机后根据 NQ 两项是否实际形成队列及原生关闭结果，再审核直接利用 FlushPending 与主动 Restart 的必要性。其余延期和 E3 准入条件维持。不要以 Q03 两个 PASS 代替独立客户端、所有激活竞态或跨 Epoch 合法 Unlock。
