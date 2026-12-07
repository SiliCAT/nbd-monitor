# R11 — 极简 Unlock 候选部署与定向实机验收

状态：产品候选 b72dc699430b870bc46cbc18933e64ab2e6c4360（仅两个服务端业务脚本变更），32 项确定性夹具 CI 47744796633 PASS，R11 已取得 E2（见正式回执），未获生产资格。R10 7 PASS 原现场与历史8份保护固定守卫；[设计 v0.4](M2-UNLOCK-DESIGN-DRAFT.md)。R11 不是重复 R07/R09/R10 全量；不实施 Restart/transition。

## 1. 四项新实机候选

| Case | Scope | 新资源 | 业务 |
|---|---|---:|---|
| Q07-REFUSE | device | 1 | 活动 Held、未启动预约 Held、正常 Clear、旧 CLI 参数拒绝；原权威不变，真实 I/O 及正常退出 |
| Q07-UNLOCK-IDLE | device | 1 | 真实 close_timeout、native released=yes，人工 Clear，同一 publication/listener、原 Run/失败不变，不经 Publish 建新实际轮 |
| Q07-UNLOCK-OCCUPIED | device | 1 | 真 SIGKILL 后旧 occupied、released=no，管理员已确认测试设备释放/无其他写入，人工独立 Release、Clear，raw Run 保留，直接新轮；旧 Confirm 及新 Held 下 Unlock 拒绝 |
| Q07-LEGACY | shared，末项 | 2 | 新真 Blocked + 预约 Held，受控新 Epoch，持久档案/audit hash 不变，分别合法 Unlock，旧 Session 不复活、原 publish=yes 保持但监听不开放，显式 B02 Publish 后真实 I/O/normal/Unpublish |

仅允许当前 case allocation ledger 及新建 IMG 中对象。历史 10935–37/11041/11052/11053/11078/11085 一律不授权解除。11085 的精确固定历史 Held 是旧共享预检的唯一窄例外：可信 legacy、Idle、无 current/publication/listener、hash 固定，仍不允许其他 Held。仍须专用环境独占、所有原生服务安静。原生审核不成立拒绝，保留现场，不自动等待重试、不自动重置 Socket；非零不能假称释放成功。E2 仅正负真实产品流程，存储同步注入由 E1 验证，独立客户端及真实跨 Boot/掉电等仍延期。

## 2. 部署窗口（管理员显式执行；不是运行器自动升级）

只允许固定 ct:nbd-test-r04；Sandbox00 客户端 172.16.16.190 的 nbd0 必须已释放，无 mount/holder，其他设备空闲，observer 停止。核对 R10 原始证据已持久保全。不可用于 rpi:nbd-monitor 或任何生产。须最终 CI 全部成功，工作树干净。以下命令从仓库根目录运行；任何失败立即停止，调查现场，不盲目回退/启动。

先执行只读预检：
    
    git pull --ff-only
    git status --short
    git log -1 --oneline
    git diff --exit-code b72dc699430b870bc46cbc18933e64ab2e6c4360 HEAD -- server/ client/ VERSION
    incus exec ct:nbd-test-r04 -- hostname
    incus exec ct:nbd-test-r04 -- /usr/local/libexec/nbd-server list
    incus exec ct:nbd-test-r04 -- systemctl list-units --all 'nbd-export@*.service' 'nbd-export@*.socket' 'nbd-control@*.service'
    ssh silicat@172.16.16.190 sudo -n lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINTS /dev/nbd0
    ssh silicat@172.16.16.190 sudo -n systemctl show nbd@nbd0.service nbd-monitor@nbd0.service -p ActiveState -p MainPID -p Job

要求全部数据 socket 非 active、全部服务 inactive/failed 无 Main/ControlPID/Job；R10 8份遗留保护及其他资源为 idle，不存在未知状态。以下只替换两个业务脚本，现有 unit、客户端、配置、/run、持久资源档案一律不改。旧脚本哈希必须与 M1 pin 一致。保留 staged/backup 路径；若替换中断，不启动控制/Scan 直到人工确认两个文件都属于同一底本。

    bash tests/qualification/deploy-r11-lab.sh

默认只读检查及计划；通过后由管理员明确执行：

    bash tests/qualification/deploy-r11-lab.sh --execute

完成后运行器将再次完整核验所有 server/client 文件、loaded unit、历史固定保护与设备。产品版本字符串仍为 0.1.0，以精确 Git 文件 hash 区分 M1/R11。

## 3. 运行计划与验收

    CASES=Q07-REFUSE,Q07-UNLOCK-IDLE,Q07-UNLOCK-OCCUPIED,Q07-LEGACY
    bash tests/qualification/run.sh --case "$CASES"

预期 Selected=4 execute=0 shared=0。审核预检、产品版本、窗口及计划后：

    bash tests/qualification/run.sh --case "$CASES" --execute --shared

如前采集 allocations/results/evidence.tsv、每端口原始事实、原始日志、审核记录与跨 Epoch 前快照。保留完整结果，失败不机械重跑，不操作旧样本；任何新故障/不确定优先按原始证据分析。中央日志实际交付、真实 Boot/掉电及全矩阵仍延期。

## 4. R12 部署异常收口

历史部署目录 `/tmp/NBD-R11-DEPLOY.n2ULPn7m` 保留：两脚本已替换、authority.before/after 一致，Control/Scan 暂停，STOP 约240秒后出现。实际失败命令及 rc 未保存，不断言根因；管理员核对后手动启动两单元，R11 全部通过。R12 增加阶段/退出码记录及只读 `bash tests/qualification/deploy-r11-lab.sh --verify-current`，验证当前已安装候选、历史守卫和空闲共享窗口；不声称补造原部署成功回执，不重用旧目录，不自动启动或回退。此次无需重新部署。