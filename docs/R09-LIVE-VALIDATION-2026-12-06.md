# R09 — M2 第二次综合实机验收成果（2026-12-06）

状态：10/10 代表性实机用例 PASS（E2）；20/20 逐端口采集回执 COMPLETE；无 FAIL/INCONCLUSIVE/BLOCKED/SAFETY STOP。所有 Q 仍 OPEN，不构成 E3 或生产准入。

## 1. 来源、版本及保全

- 产品冻结 c923c60050e419240ae24e6c3dd7ecede2d3fcac；工具 c493ae408a58f337fe3d640cd3e8e5714a176600。CI 47717721056 / job 146297842882 全部成功，包括16项 E1 部分提交夹具、R01/R03 和运行器离线检查。
- 用户终端文本 20261207-002600，952个换行、953行，SHA256 cce241d6522812522fcce481bdd8a0abf676459dc88acc059bd0ce9c7f216fc8。固定 Sandbox00 / ct:nbd-test-r04；ext4 镜像卷、btrfs rootfs、tmpfs /run；预检通过。
- 原始证据目录 /tmp/NBD-M2-20261206-184422.scHANapp；镜像 /srv/images.nbd/M2.Tbl66IzJ。仅归档核对后的终端回执，未直接读取远端逐端口、Journal、round/guard 独立文件，也未复制原始目录。操作者须从 /tmp 归档到持久审计位置；不提交未脱敏原始日志。COMPLETE 是采集回执，不是对每份远端内容的独立审核。

## 2. 实机结果

| Case | Port | Seconds | 回执 | 已证范围 |
|---|---|---:|---|---|
| Q01-ADD-RACE | 11040/41 | 71 | 2/2 PASS | 并发 Add rc0,0，独立 ID，合法退役 |
| Q08-H-LOCK | 11042/43 | 237 | 2/2 PASS | H 锁下另一预约真实到期，原 Core 不变，恢复 I/O 与正常退出 |
| Q09-SCALE | 11044,11065–71 | 316 | 8/8 PASS | 八个新增同时发布（非同时活跃），开销样本 |
| Q09-HISTORY-RETIRE | 11072 | 310 | 1/1 PASS | 真150s 后当前仍可 Confirm；新轮触发旧 L3/Run 删除；旧请求拒绝且新 Held 不变 |
| Q09-REPEAT | 11073 | 465 | 1/1 PASS | 同 Resource/Publication 六次实际 I/O、独立三重身份、正常退出及按需退役 |
| Q04-UNRELATED-R | 11074/75 | 195 | 2/2 PASS | A 的 R 锁持续持有，B 实际 I/O 与 normal/Clear |
| Q10-CONTROL-RETRY | 11076 | 174 | 1/1 PASS | 真实控制 listener 拒绝/恢复，同 Invocation/Session 的 Admission 及 Close 重试 |
| Q03-NQ-FLUSH | 11077 | 139 | 1/1 PASS | 真实接受队列清理、原 listener 不变、随后实际合法连接 |
| Q03-NQ-RESET | 11078 | 153 | 1/1 PASS | 新 Blocked，Stop/Start 与 Restart 清理对照，原权威不变 |
| Q06-COLD | 11079 | 241 | 1/1 PASS | 容器受控重启，47份登记/持久文件 hash 一致，六个 Blocked 不开放，新正常轮 |

累计2301s（38m21s，包含用例工具及采集耗时，不含预检等）。十项均 server_rc=client_rc=0，前后 guard PASS。R07 的16 PASS 及 R09 的10 PASS 是两轮执行结果，四项重复，累计22个不同实机用例已获代表性证据，不是26个独立验收维度。Q07 合法解除仍未实现。

## 3. 原生队列研究

| 模式 | Port | 接受队列 | 两探针结果 | listener inode | 权威档案 |
|---|---|---|---|---|---|
| FlushPending | 11077 | 2→0 | EOF / EOF，0 bytes | 17877298→17877298 | 不变 |
| Stop/Start | 11078 | 2→0 | EOF / EOF，0 bytes | 17894608→17900393 | 不变 |
| Restart | 11078 | 2→0 | reset / reset，0 bytes | 17900393→17902228 | 不变 |

真实 TCP 回环探针不发送 NBD 握手；持 R 观察实际 wrapper 与两条等待连接。FlushPending 样本没有 Admission，拒绝激活后等待连接关闭，随后正常新轮 Session 290ebab5cbf24a8bbb3a95277a108148 / Run 711dc96be0824edbbf2c1838e8b9cd8c，4KiB 写读 hash 一致。Stop/Start 中间 listener absent、Protection blocked；Restart 后原保护仍阻断 Admission。两种主动操作均换 listener；不是 B02 重新发布。三组均未收到数据，不能外推实际活跃 QEMU 的多客户端竞争、所有 TCP 半连接、远端重连或身份绑定。无 FlushPending=no 对照，不把本次结果称为对其独立因果效应的完整证明。主动实验采用非阻塞原生提交后释放 R，不是已经完成的 Unlock 实现，未测试 transition 写入、故障重试或真正合法解除。

NQ01–04 取得上述有限 E2，NQ05 仅真实停止中间事实，NQ06 仅被动清理后合法新轮和主动重置后仍拒绝。候选 Restart 有明确 listener 更新边界，三种受测策略均清队列；额外安全收益及最终选择须按 Unlock 实施设计审核，不宣称 Restart 在所有场景优于 FlushPending。独立客户端、旧重连与新 Admission 竞争仍属 Q03。

## 4. 其他业务及性能证据

- 11072 旧 Session 0f25dd0732534cc6b949590f0c4df3e5、Run 04363d74bde04e8b9a1cecd53a6702e4；新 Session 5f9986622c014062b082a296555a28ba。旧 Confirm 先 complete，后 invalid_session；新预约合法 not_started Clear。实际退役断言 PASS，未直接回读远端删除前后独立文件。
- 11073 六轮累计63/122/189/251/312/378s，各轮写读 hash 一致、normal、Clear、独立 Session/Run/native；剩3 Session/3 Run，资源目录36KiB。非长期规模上限。
- 11076 Session f48364fe2d6a4286a6a94cc881b950f8 / native ef9c43cbbacc474ab489dbaa4a4feffd / Run b30c555fbaf44d448383dd57c258e7f6；admit_retry_recovered attempts=5，close_retry_recovered attempts=4，native success/disconnected、最终 normal。不是网络黑洞或丢失末次回复实验。
- 八个新增发布 setup 206s（R07 205s），List 9s（R07 5s，均含远程工具），Scan 样本1065762us、MemoryPeak3555328B、CPUUsageNSec1008607000；free used16MiB 非进程 RSS；/run/nbd-server 220KiB、observer4KiB、持久152KiB、/run 360KiB。R07 Scan 744309us；登记量不同，不作 SLA 或性能归因。继续 Q09 观察。

## 5. F02/F03/F06 收敛

| ID | 裁定 | 证据及剩余边界 |
|---|---|---|
| R07-F02 | 修订 E2 回归通过，关闭本工具缺陷 | R07 15/25→R09 20/20 COMPLETE，含2端口及8端口批量；不补造 R07 缺失10个快照 |
| R07-F03 | 主体 E2 回归通过，局部输出收敛 | 3587→953行（不同用例数，不作同量基准），独立 guard/采集回执及预重启采集路径已用；Q10 控制恢复重复打印同 Invocation Journal，纯输出修订保留断言及原始 collector，待例行回归，不单独重跑 |
| R07-F06 | 代表性 E2 回归通过，关闭本工具改进项 | ADD-RACE 117→71s、H-LOCK 298→237s、SCALE 368→316s、COLD 296→241s；合计1079→865s，-19.8%；不是严格控制变量，不能分离工具和平台差异 |

F01 不重复研究。F04 原生 unit 警告、F05 Scan 裁定延迟仍按 Q10/Q09 处理。没有证据要求修改产品主体。输出修订不改变产品时限、测试断言、守卫或采集范围。

## 6. 现场

20个新 QCOW2 保留；11040/41 已合法退役；11042–44、11065–77、11079 No/Clear/Idle。11078 Resource 9dd90409d91e407c882f53f0cfa96289、旧 Publication 3ae4243a790241ef9dc3e18521d79f06、Session dd384ff3dbf04603aacf77782db1a20f、Run f8c3a522336741d9bf76cb4edd3b1cb6，server_exit_unconfirmed、旧 ownership occupied；客户端 native ab163ee2735648479f6a6dbbd04051cb，failed/server_exit_unconfirmed/success/disconnected。持久 SHA256 33efde0c1e9f580ce980e0243aa6b3755ee4bd5e6a8b17fbc77eb4035e5b820d，纳入后续固定历史 guard。

重启前 Epoch 3fc2c43105d44ef69388c8c604bf12e5；新 Epoch 不同由用例断言证明，终端未打印新值，不推造。47份（登记+46资源）hash 比较通过。11078 及历史10935–37、11052/53 为 Yes/Blocked/Idle、gate unknown、不可用，均无旧运行档案；新 idle 不证明旧 Release。10935 为迟到 Confirm，10937 为主动 Scan close_timeout（沿用 R05 归档）。11079 新正常 Session 76ddc7e2e92a4f9e919a89f1120822f2 / Run cc3d40c94ce449e8a424c3ce45b65c99，已 Unpublish。客户端最后映射11079，不自动恢复配置。历史样本未经单独批准不解锁、删除或回退。

## 7. 下一阶段

R09 本轮通过，不机械重复已通过用例。R10 进入 Unlock 实施审核、最小人工 Release、可靠 Clear、跨 Epoch、transition 与 E1 失败矩阵；候选 Restart 尚待明确裁定与完整业务验收。保持现有产品 pin，直到正式实施及新底本部署验收。所有 Q OPEN，完整独立客户端、真实持久 I/O/断电、网络、中央日志、迁移、目标平台等剩余条件不变。
