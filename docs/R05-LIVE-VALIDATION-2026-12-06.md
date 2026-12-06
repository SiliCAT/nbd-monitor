# NBD v0.1.0 — R05 定向收尾实机验收回执

- 日期：2026-12-06（EST，UTC−05:00）
- 分支：iteration/v0.1.0；VERSION=0.1.0
- R04 底本：1534f9a3fe89f302ba9141e514d4c32169656300
- R05 实测底本：[c923c60050e419240ae24e6c3dd7ecede2d3fcac](https://github.com/SiliCAT/nbd-monitor/commit/c923c60050e419240ae24e6c3dd7ecede2d3fcac)
- 确定性回归：[Actions 47676387145](https://github.com/SiliCAT/nbd-monitor/actions/runs/47676387145)
- 依据：[实施与验收计划](IMPLEMENTATION-AND-VALIDATION.md)、[R02 回执](R02-LIVE-VALIDATION-2026-12-06.md)、[R04 回执](R04-LIVE-VALIDATION-2026-12-06.md)
- 结论：**7/7 PASS，EXIT=0；R05 结束，支持 M1 冻结，不构成生产准入。**

## 1. 证据来源、环境及边界

操作者提交的 2914 行终端记录，主日志 `R05-20261206-120456.sNq7yiRo.log`。本文 L 行号均指该原始记录。原始日志及测试脚本 R05-resume.sh 由操作者保存，本文为关键事实及索引，不复制全部重复 Journal。实际运行约 12:04:56–12:22:33。服务端 ct:nbd-test-r04（172.19.19.38），客户端 Sandbox00（管理地址 172.16.16.190），单一 Sandbox01 管理终端。复用 R04 的八个独立 128 MiB 实验 QCOW2，目录 /srv/images.nbd/R04.E9t3Ymh1（ext4 独立卷）；客户端 /dev/nbd0，原配置备份 /etc/nbdtab.R04.D1TBcOwz。R02 ct:nbd-test 及既有镜像不动。不创建新镜像、不缩短期限、不使用生产资源、不解锁、不删保护记录。R05 原生读写使用预留偏移原始块，文件系统挂载/卸载证据复用 R04。

| 阶段 | 判定 | 原始证据 |
|---|---|---|
| RECOVERY | PASS | L27–65、68–185、282–293、359–368 |
| UPDATE | PASS | L374–388 |
| T-O-H | PASS | L389–421、479–482、485–737 |
| T-R | PASS | L822–858、901–924、1009–1051 |
| T-L | PASS | L1052–1109、1112–1343 |
| T-D | PASS | L1344–1379、1382–1525、1603–1613 |
| T-K | PASS | L1614–1630、日志尾 AFTER_RESTART 至 SUMMARY |

## 2. RECOVERY：近七小时同轮存续

| 时间 | 事实 |
|---|---|
| 05:06:28 | 10932 原生 NBD 连接建立 |
| 05:07:03 | 首次缺失 Gap，elapsed_cs=3516，last_source=export |
| 05:07:15 | 启动 Observer，首次 Recovery 与 binding |
| 05:07:18 | 人工停止 Observer |
| 05:08:44 | 再次 Gap，elapsed_cs=8872 |
| 12:06:03–04 | 启动 Observer，原轮 Recovery |
| 12:06:12 | 原生正常释放 |
| 12:06:14 | 双端正常退出，随后撤销发布 |

连接历时 6h59m44s；Observer 停止约 6h58m45s。全过程原 Resource/Publication/Session/Run 不变。不是七小时连续 I/O 压测；实际中断前及恢复后有独立读写校验，期间未见连接换轮。恢复后的 SHA256 写读一致：eecf75e2687223bafe7d628340a804018a8f3ac0edb9546142ab650b61e7bd95。

| 身份 | 值 |
|---|---|
| Resource ID | d5fc18b07dca4061a16d0b9087838627 |
| Boot | 5f8a9ca6142540dfbfcfdf5647b97a74 |
| Epoch | e906ae3975b44474a6b87a50aa50bf84 |
| Publication | c4f7d532d913414481b62c59d97b3ef2 |
| Session | a5a1a37d93174ee8a6ccc130a65ce5bf |
| Run | 40bda994a24e485a915de2f9159245cf |
| Client Invocation | e56733d5358540ef9d113e710b9004e1 |

Run success/exited/0/released=yes；Session finished/normal/handoff=done；持久 Clear receipt_kind=normal，receipt_session/run 同上；client final normal/success/disconnected。Observer 在原生停止后仍独立存在，12:06:38 才人工停止。完成 R04 T-O 遗留的第二次 Recovery 和正常退出。上述样本运行于 R04 底本，不能冒称为 R05 更新后七小时测试。

## 3. UPDATE：静态窗口的四文件修订

在 10932、10933 正常撤销发布、所有原生数据服务静止之后，审核四个文件并更新：nbd-server、nbd-resource.sh、nbd-observer.sh、nbd-observer-scan.service。配置、持久保护档案与 /run/nbd-server/boot 更新前后 SHA256 一致。客户端未更新（R05 不修改客户端代码）。systemd show 证明 observer-scan After 包含 nbd-scan.service；Core Wants observer-scan、Before observer-scan，没有反向 Requires/After。保留临时旧代码备份，不进行自动回滚。R05 只对 R/H 非阻塞锁竞争区别返回码 75、真实锁错误诊断及上述时序做最小修订，不改变协议、状态结构、保护阈值。前置 Actions 原 R01/R03 冒烟和新增 R busy/invalid lock 均通过。

## 4. T-O-H：真实持续观察锁隔离

10932 新 Publication=11e7e8ec95324eae9a33a98b492f3006，Session=d43d9270e64f4c2f8486196e7b8f37b8，Run=84a771c196d84bfbb0acdf0b343be3c8，Client Invocation=be945e1d67f14a348659bf15ca3feb02。连接后 observation=healthy；以 ready/release 握手持续占有该 Run H 锁，前后非阻塞探测均确认竞争、观察记录 hash 不变（脚本断言）。同时在 10933 建立独立预约 a1756b9915854e8f886cbe9046585d5d，真实到期并 Clear。

| 样本 | deadline_cs | ended_cs | 到期后裁定延迟 |
|---|---:|---:|---:|
| R04 10933 | 103759 | 105963 | 22.04s |
| R05 10933 | 2637242 | 2637265 | 0.23s |

R05 核心在 H 锁仍占用时完成 not_started/admission_timeout/receipt/handoff=done。10932 同轮 held/occupied/active 不变，观察显示 unknown；释放 H 后回到 healthy，真实读写 SHA256=bcd38cebc12d6cd6a7546eb6574831bfe7a128d6ae28c02d2043276ea4e44ec0；正常退出、Clear、receipt、done，双端身份一致。新旧 binding 并存且不覆盖。旧锁噪声出现在 UPDATE 之前（最后所示 12:07:25），更新后采集窗口未见同类重复噪声；不能由有限日志证明永久无争用。0.23s 为代表性样本，不是统计基准、时限承诺或延迟根因的完全证明。观察缺口仍可能晚于阈值被主动记录；本轮 gap elapsed_cs=8001，含人为 H 锁占用。保留 Q08/Q09。

## 5. T-R：预约竞争和自主期限审核

10934 两并发真实控制请求：233e638f375d4ca899470f8cd4a7b624 获 admitted，b691b4cfd3c6432b815d2e438524396c 被拒 unavailable。另一资源 10933 获 4ded0ffaf88943da86c36f896b92bec3。停止 Scan，等待真实 30s 截止，不篡改时间。Status 返回 unavailable/reserved，10934 权威状态仍 held/reserved，未主动裁定。对过期预约发起实际原生连接：

```text
Negotiation: Error: INIT_PASSWD bad
EXPIRED_EXPORT_RC=1
event=admission_expired ... result=not_started reason=admission_timeout
export_without_current_admission
event=unassociated_finish
```

未获得合法 Run，预约通过 not_started receipt 和 done 释放；旧 Session 再 Admit 返回 session_used。另一资源无后续业务请求仍 held/reserved，恢复 Scan 后主动释放。两者最后均 No/Clear/Idle。

| 资源 | 触发 | deadline_cs | ended_cs | 延迟 |
|---|---|---:|---:|---:|
| 10934 | 过期 Export | 2652895 | 2654930 | 20.35s |
| 10933 | 恢复 Scan | 2653045 | 2656257 | 32.12s |

延迟含实验主动停 Scan 及操作耗时，不是正常周期性能。过期 Export 对应原生 service failed 是有意拒绝，不是新合法数据连接故障。并发 Admission 证实单一获准，不等于已覆盖双原生连接或全部队列竞争（Q03）。

## 6. T-L：120s Closing/Ready，释放不等于 Clear

使用真实原生连接和 detach、手工控制协议 Close，刻意缺失 Confirm；不伪造原生事实。两份 Run 均 success/exited/0/released=yes，Client native=success、device=disconnected，ownership=idle。Ready 后仍 held，暂停 Scan 到真实 120s 截止，再比较事务触发与主动触发。

| Port | Session | Run | deadline_cs | ended_cs | 触发 |
|---|---|---|---:|---:|---|
| 10935 | d575b58add0946e39643e075ea6e4461 | 31a6fd87fbe84b19b922cba22de903b7 | 2675001 | 2678930 | 迟到 Confirm |
| 10937 | e93920c3cb1c4f4ba7165addf9e099b9 | 62d4b813bdaa416a93c0457eb8a07e56 | 2678410 | 2679792 | 恢复 Scan |

两份最终 protection=blocked、protect_reason=close_timeout、phase=blocked、result=failed、handoff=pending，receipt_kind=-。Confirm 返回 failed/close_timeout；Unpublish 均拒绝 resource_in_use。没有因物理释放而授权。延迟 39.29s/13.82s 包含主动停 Scan。本实验不是实际网络丢包或全部客户端自动 Finalize 超时矩阵，Q05/Q09/Q10 保持开放。

## 7. T-D：异常保护与 F04

10936 专用 fault.qcow2；Resource ID=c17351ba978746f594e729c35e133a9e，Publication=07d55be149624fdead5bd23bafcb7c56，Session=e56f916c12b94c129197ea0e2ae91a3d，Run=e6ad91779fad4d6c8089b540cdb22da1，Client Invocation=78f8cbcfa43c4179bc1d47710b7a4514。12:18:32 连接；12:18:45 有意 SIGKILL 专用 QEMU MainPID 267064；native_finish signal/killed/KILL/released=no；业务 final failed/server_exit_unconfirmed。新 Admission rejected/unavailable，Unpublish 拒绝。客户端 12:18:53 ExecStop=0、ExecStopPost=1，FAULT_STOP_RC=0、nbd0=0B，但最终档案：

```text
78f8cbcfa43c4179bc1d47710b7a4514
e56f916c12b94c129197ea0e2ae91a3d
e6ad91779fad4d6c8089b540cdb22da1
failed
server_exit_unconfirmed
success
disconnected
```

F04 修订实机通过：合法 failed 回复保留可信 Run，与服务端身份匹配；未依赖 Observer。F05 保留业务结果独立于 systemctl stop 返回值的既定机制。原生归属 occupied 保守保留到旧 Epoch 结束，持久 Blocked 不变。

## 8. T-K：受控容器重启及新 Epoch

重启前确保没有实际活跃导出；10931 合法 Publish（Clear），10930 保持未发布；10935/36/37 保持 Blocked。旧 Epoch=e906ae3975b44474a6b87a50aa50bf84，新 Epoch=24ac86dd2d6342fd9364849f83f5224e。12:21:06–09 Initialize 成功。登记册和八个持久档案重启前后 SHA256 完全一致：

| 路径 | SHA256（前后相同） |
|---|---|
| /etc/nbd-server.conf | 972e83ba62c633c10f09d99b5181c84f0d8a639f21cec5cee2d1609b1e5ae3d5 |
| 10930.state | 5f66af6273449d2f508f06fd562422c283af3c13cf21e28a261d67fdece112f5 |
| 10931.state | e4a3649fd8600e7c8774c62f2a7586828dff0f01e236861dac0804cc272f052e |
| 10932.state | 274bd864d0b0d2d595946979553bd4bacd3ce3102f059356825611763914c989 |
| 10933.state | 8f04b0a93e864145bf2fb25775cabdf49dd546b12cd2761235d145563bb17453 |
| 10934.state | aa9c1f546b94e20b7e0ed761458c4c599bfaf25df1b3ccdd800fc5b0c55acb62 |
| 10935.state | a024460eb59440a5b55e1033373eef4d5bc0d2fe2eb1828a01553568f22081c8 |
| 10936.state | 1b73c51003b3d3a27c9f9fefd365bb901cb0206f51a8b9875240a4a48f503a6e |
| 10937.state | 104df5128571a37a11fa47c17915c9775eadf88ae3ee2c9d1155dbd3da71e118 |

state 文件均在 /var/lib/nbd-server/resources。以上是重启后、后续正常业务开始前的比较，不是实验结束后所有文件不变。10931 恢复发布且新 Publication=8cc7365116f84ffda6bd00e39f0bf72f；10930 保持关闭；三个 Blocked 资源均未开放数据 Socket，Initialize 记录 legacy_protection；实际对 10936 Admit 返回 rejected/not_published。10936 运行期 ownership 从旧 occupied 变成新 idle，但原保护身份/原因保持，未产生授权。未恢复旧 Session。新轮 10931 Session=a472780087fd4aa9868bcba512cc8be4，Run=dc5c52e67bf944119460f6a2ea8eeee0，Client Invocation=49a88f94c7264dbfae8d4bbb54058cbd；写读 hash=f0044bcac98ef18ab7e8f7030b4c0407bb8933bef253ed4af980e56624e863da，normal、success、disconnected，Clear、Idle，最后 Unpublish。仅证实受控容器重启及遗留 Blocked；宿主重启、活跃 Held 突然中断、断电及持久设备故障未验收。

## 9. 最终现场与出口

| 端口 | 模式 | publish（持久意图） | protection | ownership（新 Epoch） | 实际开放 |
|---|---|---|---|---|---|
| 10930 | native | no | clear | idle | no |
| 10931–10934 | managed | no | clear | idle | no |
| 10935 | managed | yes | blocked / close_timeout | idle | no |
| 10936 | managed | yes | blocked / server_exit_unconfirmed | idle | no |
| 10937 | managed | yes | blocked / close_timeout | idle | no |

客户端 nbd0=0B、原生 unit inactive/dead；最后 final 属于 10931 新轮，不能用其 normal 覆盖早期 10936 的 failed。Initialize active(exited)，Scan timer active(waiting)。保留所有镜像、持久状态、原始日志与客户端备份；不得 Unlock、Remove、重登记、回滚或删除状态来绕过保护。旧运行期证据已在重启前输出，不能再假定旧 /run 档案存在。R02 10922 与 R05 三个 Blocked 样本供后续 Q07 审核，不再使用受保护镜像。

R05 原始 SUMMARY：RECOVERY/UPDATE/T-O-H/T-R/T-L/T-D/T-K 全 PASS，EXIT=0。**Exit decision: M1 freeze**（累积出口见 [M1 冻结声明](M1-WORKING-PROTOTYPE.md)）。没有新增 R06；M2 所有未验收部分见 [准入台账](M2-QUALIFICATION-BACKLOG.md)。本回执不声称 E3、正式版本发布或生产升级。
