# P1-B — 首次实机及故障调查回执（2026-12-07）

产品 pin b72dc699430b870bc46cbc18933e64ab2e6c4360，实机工具 f34933247b93d2fa930cc42399dbbb725482e07e。固定 Sandbox00 / ct:nbd-test-r04。证据 /tmp/NBD-M2-20261207-010306.dUWmUiKi，镜像 /srv/images.nbd/M2.yscQzYb2。来源为操作者提交的控制台输出、server/client 原始采集文本及后续定向回执；未直接访问远端完整证据目录，原件须保全。

| Case | Port | seconds | Result | Evidence |
|---|---|---:|---|---|
| Q03-PUBLISH-REVERSE | 11094 | 183 | PASS | COMPLETE 1/1，双端 rc0 |
| Q08-LATE-SNAPSHOT | 11095 | 304 | FAIL rc10 | COMPLETE 1/1，双端 rc0 |

Preflight 及四份逐项 guard PASS。Q03 publication 6b2e818ca9d7475da64b26bef8d6e7cc，Gate=closed、持久 publish=yes、native socket=active；真实 Admission not_published，Core hash 不变（断言回执）；真实暂停 3848.20→3888.31 uptime；正常 No，独立 republish publication 20895b551a334471a79970bb880596ed，新预约/未启动释放，最终 No/Clear/Idle。代表性受控 E2，不等于完整 Q03/Q04。

Q08 资源 2bc0612427034b3d99eef8bcd2ad5faf，publication bd806b82c30a4e9c89ade56820400fee，Session 5b93755fa2e749fdb2a96ced7e974ee7，Run e074e1658ec5469ebf07c5474b35305e，native invocation 0000046f98174b40bf90c60a1cdfae74。Core Held/Occupied/Active，128MiB；读写 SHA256 40ba6a6d38657dbf016f8e45585f19369b063359db40aa95f1052718d0b12aa4 一致。单次真实 TCP heartbeat 返回 active，但 H last_cs=-、last_source=export，awaiting→gap；01:09:45 export_start，01:10:17 gap elapsed_cs=3274。客户端 Observer 停止符合实验设计。原 FAIL 为 old observation not established；未到 H 暂停/新 Core 阶段，不能宣称迟到写隔离 PASS。

定向调查：同一现场，服务端容器内真实 TCP control socket（非 Sandbox00 路径），五次 Heartbeat 实际更新 last_cs=855143,855375,855614,855858,856102，均 gap=no/source=heartbeat/healthy；02:25:10 heartbeat_recovered elapsed_cs=452513（自 Export 基准 75m25.13s，不是严格 Gap 状态持续时间）。两次采集间身份及 Active/Held/Occupied 一致；不是连续 I/O 压测或逐时全档案 hash。R/H 非阻塞采样允许跳过，active 不保证 H 写入；原单次未写入的确切原因未知，不能确认哪一锁竞争。产品持续性观察故障未复现；工具依赖单次成功的前置条件缺陷成立。保留产品冻结，修订工具。

后续正常 systemctl stop nbd@nbd0，设备 0B、inactive/dead/success，客户端 final 当前 Invocation/Session/Run normal/-/success/disconnected；服务端 finished/Clear/Idle，持久 receipt_kind=normal 且 Boot/Epoch/Publication/Session/Run 对应。随后正常 unpublish 11095，No/Clear/Idle、gate=unknown/status=unavailable/reason=not_published。未 Remove/删除镜像/Unlock。历史保护及 audit 不操作；后续手工操作未另有全局 guard 回执，复验 preflight 再核对。

累计42 PASS、34不同通过用例；当前产品9项实机。故障调查不另计 PASS；Q08 原 FAIL 保留，待单项复验，P1-B 未收口，所有 Q OPEN，P2/P3 与生产门槛不变。
