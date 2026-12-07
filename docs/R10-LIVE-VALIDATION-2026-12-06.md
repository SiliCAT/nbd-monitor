# R10 — 补充边界实机验收成果（2026-12-06）

状态：7/7 PASS，8/8 COMPLETE，全部 guard PASS，E2 代表性证据；所有 Q 仍 OPEN，不构成 E3 或生产准入。累计 R07/R09/R10 33 次 PASS、29 个不同用例。

## 来源及现场保全

产品 c923c60050e419240ae24e6c3dd7ecede2d3fcac，工具 467bacc7ad87f513de4bc316c38e850b00680244，CI 47738316310/job146363457582 全部成功，16 项 E1。用户上传终端文本 20261207-033250（603 个换行、604 行），SHA256 30e2481aead7b23baa6a10f347f644fcf65068c7a7cabd96af03cf42e8630ccf。固定 Sandbox00/ct:nbd-test-r04；ext4 镜像卷、btrfs rootfs、tmpfs /run。原始目录 /tmp/NBD-M2-20261206-220059.qInYdmJ0，镜像 /srv/images.nbd/M2.h6e9JRQE；仅归档终端回执，未读取远端独立文件，操作者须另行持久保全。COMPLETE 是采集回执，不是对每份独立文件的内容审核。

| Case | Port | Seconds | Receipt | Result |
|---|---|---:|---|---|
| Q03-NQ-NORMAL | 11040 | 233 | 1/1 | PASS |
| Q03-NQ-FAULT | 11041 | 146 | 1/1 | PASS |
| Q03-PUBLISH-RACE | 11080 | 212 | 1/1 | PASS |
| Q04-FOREIGN-FAULT | 11081/82 | 249 | 2/2 | PASS |
| Q08-LATE-HEARTBEAT | 11083 | 299 | 1/1 | PASS |
| Q09-R-DEADLINE | 11084 | 163 | 1/1 | PASS |
| Q06-COLD-HELD | 11085 | 316 | 1/1 | PASS |

累计1618s（26m58s，不含前置准备）；全部 server_rc=client_rc=0。

## 原生队列实测

| 退出 | 原 Session / Run | QEMU PID/start | listener inode 前后 | 队列 / 探针 |
|---|---|---|---|---|
| 正常 11040 | 86f4d191bdee407c9bb52fbe9f07e74f / 09640ce94f4740d0a234fcb1b9f090ca | 570965/145022976 | 18714479→18714479 | 2→0，EOF/EOF，0B |
| SIGKILL 11041 | 92cc425fb71843ceb39e7e5dfb062d09 / 62cc80ad45ed4f4b9f451e39663cad2d | 585888/145045693 | 18740394→18740394 | 2→0，EOF/EOF，0B |

ss 真实显示一个合法业务连接由 qemu-nbd fd9 持有，另两个回环 ESTAB 无 QEMU accepted fd，监听 Recv-Q=2；systemd 与 QEMU 共享原监听。采样未报告活跃期间队列下降。原 Service 完成退出，原监听保持，队列清零。11040 同 Publication 780048efcb94416098097a445cabcbec 下新 Session a1c64e8e66774855a0b5d87a160818cb / Run 32d720db6d21453088b8529e0c6b36d3，I/O hash 一致，normal/Clear 后 Unpublish。11041 原 Blocked/occupied 保持、客户端 stop rc0、新 Admission rejected unavailable。回环探针原始目录 /tmp/M2-liveq.dqkdwjdB 和 /tmp/M2-liveq.SI0IYTT9（远端 /tmp，冷启动后是否仍存未核实）。

结合 R09 拒绝激活及 Stop/Start/Restart 对照，支持直接利用现有 FlushPending。没有 FlushPending=no 对照，不宣称完整因果证明或绝对并发屏障；新连接/重连及原生数据连接无 Session 绑定仍属 Q03。R11 采用被动审核，不实现主动 Restart/transition，封存主动候选；外部旧客户端停止重连仍由管理员负责。

## 其他边界

- 11080 三次竞争均 Admission 获胜、Unpublish rc1 resource_in_use，随后合法 not_started Clear/Unpublish；未捕获反向获胜，不能称双方向完成。
- 11081 镜像原路径不可用，status unknown、Admission rejected not_published；11082 同时实际 I/O、normal/Clear，恢复原路径后11081自然可用，两者 Unpublish。权威 hash 断言通过。
- 11083 旧 8ecd2f5d4c8d4a9fa5a835569bb02b3a / 54615ed1adb144c5bc19dfb8c3d87bcd，新的 df246f4e72a14fa290165a742b5811c1 / df33d375e27347b2a2d42b76ed3d238b；旧 heartbeat invalid_session、新 Core hash 及 last_cs/source 不变，合法当前心跳/I/O/normal 通过。非旧快照迟到 H 写入竞态。
- 11084 真实 R start=1090648cs deadline=1093338cs release=1094551cs；持锁39.03s、越期12.13s，权威不变；释放后 admission_timeout/not_started/done、Clear、旧 SID session_used。
- 11085 Held/Reserved 无 QEMU，暂停 Scan 后受控容器重启，Epoch 68fb98acaed342caafed712353227c36→7a126cc473134d84a783af01266d4705；55份登记/持久文件 hash 一致。旧 current/Session/Publication 不恢复，Held/Idle、Socket inactive、Admission rejected not_published；Scan 恢复。不是活跃 I/O 突断或真实 Boot/断电。

## 现场

11040、11080–84（不含11085）No/Clear/Idle；新11041、11085遗留保护，与10935–37/11052/11053/11078共同保留。最后客户端映射11083，设备空闲由末项预检确认。禁止未经单独授权解除历史样本。

- 11041：Resource e0c9b80e7b78441e9686d1bb74817798；旧 Publication ce0b9843c3c64ffa99f5c81d2a0a6520；旧 Session/Run 如上；server_exit_unconfirmed；新 Epoch Yes/Blocked/Idle；SHA256 a6228a0e1f39848519200e0e26495df0c8d5ce35e0a5fbb9ccfb2f9c3be93745。
- 11085：Resource fab2f0351a2845739e6a0a2fa3473666；旧 Publication b692419891544d2c995f2f68edce809c；Session 011196e7a047447597344be7ff006354，Run未建立；新 Epoch Yes/Held/Idle；SHA256 e766aced83ca9614d9cbf5e971905ca13cc9913e6ce6979b89c52e75fdea83f1。

两份新样本纳入固定 guard。原 quiet_shared 拒绝任何 Held，下一轮共享实验需限定经过核验的遗留 Held 样本并明确授权，不自动解除。原8个延期、独立客户端/真实持久I/O/断电/网络/中央日志/安装迁移/平台条件不变。