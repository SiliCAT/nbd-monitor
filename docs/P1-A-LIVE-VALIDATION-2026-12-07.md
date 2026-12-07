# P1-A — 冻结产品定向回归（2026-12-07）

产品 b72dc699430b870bc46cbc18933e64ab2e6c4360，工具 2c382e6c52edc1304b12e6720c89fecd815f3cd3；R12 CI 47756025005/job146419467624 success。终端文本 20261207-055156，517行（516换行），实算 SHA256 edcf4f04610c9cbf783fa606a3d075a5d9a945e52411b3c892e0be3fe083b71a。仅终端回执，不直接取得远端独立原始档案，需操作者保全。

| Case | Port | seconds | Result |
|---|---|---:|---|
| Q09-EXPIRY | 11091 |139|PASS|
| Q05-CORE |11092|154|PASS|
| Q05-REPLAY |11093|278|PASS|
| Q06-INIT-RESTART |—|118|PASS|

689s（11m29s），4 COMPLETE（3/3逐端口，1项0/0共享），全 guard PASS。11091 sid 5b18a26af26044f1b7c8380278fde347，deadline221299 now219094 remaining2205cs；not_started/admission_timeout/done receipt 断言，旧 sid session_used。11092 sid 8e8ecbabd8f74c6ca758efe3eca2c899/run9848485ccefa4a049b677bb8a8e41a88，实际 I/O SHA256 3b73a1075874dc6ac7ac27633400354cbf90de0f486b2c95b159c6af769e88fa 读写一致，normal/success/disconnected、可靠 Clear。11093 old b8489fe5ea944417b38b5339ee3770c1/run eb028a7ac3ae415baf222bc711278c00，新预约 08eda60404f44f469e944e34ed268c67，历史 Confirm complete/new Held hash 不变，新 Close export_not_started，old ended250628 now255640 remaining9988cs；150s后 invalid_session、Core hash不变。三资源均 No/Clear/Idle。普通 Initialize restart 同 Epoch 00b47405a2104eb9941198cb6a86921f，全持久文件与四份 audit hash 比较通过（断言回执，未输出全清单）。历史八份保护不变。

R12 F01 只读复核 /tmp/NBD-R11-DEPLOY.RDDfVkis：00:31:50→00:34:50，180s；verify_current_complete rc0 stop=no，当前安装 pin 与权威验证 PASS。实际替换异常路径尚未再次实机触发，历史超时根因未知，不补造原部署回执。

证据 /tmp/NBD-M2-20261207-003541.m33NamUj；镜像 /srv/images.nbd/M2.qn8fZyR3。累计41 PASS、33不同用例，当前产品8项实机（R11+P1-A），32 E1；四种 commit_clear receipt 均有当前底本代表性 E2，不等于全矩阵。P1-B 两项待验收，P2/P3及原八延期保留。不关闭 Q、不生产发布。