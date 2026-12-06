# R04 综合实测回执与 R05 定向收尾
实测日期 2026-12-06；代码 1534f9a3fe89f302ba9141e514d4c32169656300；操作者原始 R04-20261206-045846.EcbjHF2A.log（提交的 1720 行记录）。保留原日志、镜像及权威档案；本回执不替代原证据。

| 项目 | 结果 |
|---|---|
| T-A / T-B / CORE / T-C / OBS | PASS |
| T-O | PARTIAL（脚本 FAIL/INCONCLUSIVE） |
| T-R / T-L / T-D / T-K | DEFERRED |

实机新增证据：12 个服务端文件正确安装、Initialize 成功、Native ext4 写读卸载及重连、无 Observer Managed 正常、状态只读、旧 Confirm 重放保持新 Held（L265–366、L575–597）。真实 Observer 首次 awaiting→gap→healthy、binding 与当前 Session/Run 一致，人工 stop Observer 后原生服务仍 active、128 MiB 设备及数据校验成立；第二次 gap 已出现（L853–865、L986–1007、L1588–1623）。尚未完成第二次 Recovery 及该轮 normal。10933 预约自然结束：deadline=103759cs、ended=105963cs、not_started/admission_timeout、Clear、handoff done；迟 22.04s，不能证明 H 锁一直占用（L1068–1091）。测试脚本持锁 sleep 60 最终探测 rc=0（L881）；不足以支持隔离断言，不能判为产品故障。Core 与 Observer 周期非阻塞 R 竞争反复产生日志（L1472–1587），延迟根因尚未完全确定。

R05 最小代码范围：Observer Scan After=nbd-scan.service，Core 仍只 Wants；区分非阻塞 flock 竞争（75）与真实错误，忙时正常跳过，不改变任何 deadline 或授权；观察服务日志等级与 Core Scan 一致。补确定性 R 竞争/无效锁断言。真实单元顺序及延迟仍需复测。续测先核验当前 10932 原轮，Recovery、正常退出；只在双端已释放且无活跃原生服务时替换审核过的四个服务端文件，不覆盖配置/档案。再真实 H 锁持续隔离、预约竞争/到期、Closing 到期与迟到 Confirm、异常保护/F04、容器冷启动。R02 容器与镜像不动。T-A/T-B/T-C 已通过证据复用。M1 暂不冻结，Q 专项仍开放。
