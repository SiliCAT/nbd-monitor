# P1-B — 定向复验及 P1 收口（2026-12-07）

状态：**P1-A/P1-B 原定现有 L1 工作完成；M2 资格 OPEN；非生产准入。**

产品 pin b72dc699430b870bc46cbc18933e64ab2e6c4360；工具 8a9ba9a0a5a42bd3e8619caa696abe8ee0f335f2。CI [47772995370](https://github.com/SiliCAT/nbd-monitor/actions/runs/47772995370) completed/success，head 与实机一致。操作者终端文本 20261207-074610，300行，31179 bytes，SHA256 7507c88023c340251c3ba657a4a89886a3cada80fd18a3227b18242bdad57cf7。来源为提交的终端回执；未直接取得远端独立原始日志及 hash 清单，须保全原件。

## 1. 定向实机

固定 Sandbox00 / ct:nbd-test-r04，--case Q08-LATE-SNAPSHOT --execute，shared=0。预检 exact product / historical protection / idle device PASS，前后 guard PASS，证据 1/1 COMPLETE、server_rc=0/client_rc=0，282s，RESULT PASS assertions_satisfied。产品与已安装业务未变。证据 /tmp/NBD-M2-20261207-023749.OJvkRf6T，镜像 /srv/images.nbd/M2.vvLC9N5Z，端口11096，resource f1c02fc1709346948277836941369fcd，publication 4d3384392ea04dc9b1302df232e49222，boot 6e86013ca55f43f3878349202c050333，epoch 00b47405a2104eb9941198cb6a86921f。

| 事实 | 旧轮 | 新轮 |
|---|---|---|
| Session | 86a4c8970b7b4f4f86d0484698b0e004 | 5694de8e71b64220a3c01c63769feeaa |
| Run | aacc3c129e8945d2ab63ab1b4cb18e8c | 2b8a8100e053498aa54e85f8ee6896e0 |
| Native Invocation | 45dc21f714704ab5a6f1d4580e243c1b | f01388c231b14d50b030bc52438c157c |
| 实际前置 Heartbeat | attempt=1, baseline=-, last_cs=953576 | attempt=1, baseline=-, last_cs=961646 |
| I/O SHA256（各自写/读一致） | e0084c519eeae3fa467393ca1af455f26e81887bd91d15cff38aedf5b1b40a6d | 2af5e231755c614952407f911b8b125321eacba27bfd72c77c25b8d90f40c91b |

旧真实 request handler 已回复 active，且在同一旧 Run 的 H flock 前暂停（token /tmp/M2-p1b.KL8rNUMY）。旧轮正常退出，Clear/Idle/finished；同一 Publication 真实新轮建立、Held/Occupied/Active，真实客户端 TCP Heartbeat 建立新 H 后才恢复旧 handler。P1B_PAUSE uptime=9554.92，RESUME=9639.27，暂停84.35s；P1B_LATE_WRITE old_last_cs=953576 → new_old_last_cs=963928，实际旧 H 前进103.52s，比新 H 建立时间晚22.82s。旧身份的 heartbeat_gap/recovered 日志 elapsed_cs=10352，仅归旧轮，不能当作当前 Run 健康变化。不是旧 TCP 网络迟到，而是直接 stdin 调用真实 installed handler 的受控时序。

原断言新 Core hash、新 H last_cs/source 不变且两份观察身份正确，真实旧写入已发生；上述比较通过由 RESULT PASS 及代码断言支持，终端没有输出逐项原 hash 清单。新轮后续真实 heartbeat healthy、实际 I/O、双端 normal/success/disconnected、Clear/Idle/finished，正常 Unpublish 最终 No/Clear/Idle、not_published。11094/11095 在预检仍退役。未自动清理/Unlock。

## 2. P1 收口与证据边界

P1-A 4/4 PASS；P1-B Q03 reverse（11094）及 Q08 late snapshot（11096）两项均已取得代表性 E2。Q08 首次 FAIL（11095）与[调查回执](P1-B-LIVE-VALIDATION-2026-12-07.md)保留，不能改写历史；原单次未写入根因仍未知。复验旧/新前置均首尝试成功，有界重试分支由 CI 离线夹具覆盖，并非本次实机触发。累计43 PASS、35不同通过用例（跨产品底本），当前 pin 10项实机；32项既有 E1 产品/确定性矩阵，工具回归不重复计为产品 E1。P1 原定工作无需机械重跑，不宣称现有平台全部可能边界都已测。

全部 Q01–Q12 OPEN，原延期保留；无 E3 或生产准入，不合并 main、不 tag、不部署生产。P2 先确认目标组合及独立可牺牲平台、双客户端/网络故障/真实冷启动与持久性/ARM64/中央日志等剩余适用范围，具体故障动作须操作者授权；P3 干净安装、迁移、回退及 SOP/最终矩阵。历史保护及 audit、原始日志和实验镜像保留，当前不再增加产品功能。
