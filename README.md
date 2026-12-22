# 校园共享设备借还管理系统

Java Swing 桌面客户端，MySQL 存储设备数据和借还记录。借用、归还、权限检查及课程查询由数据库存储过程执行。日志发布进程将已提交的事件写入文件，系统管理员可在客户端运行 MapReduce。

> 开发环境：本项目在 macOS 上开发与调试（Apple Silicon，macOS 26.6.2，JDK 17）；业务演示在 MySQL 5.7.24 上验证，另于 MySQL 8.0.46 完成初始化、查询、权限与并发回归。Windows 运行说明是为跨平台使用补充的文档，未在 Windows 实机验证。

> 说明：仓库中的账户、姓名、电话、邮箱与借还记录均为课程演示用合成数据；演示口令仅用于本机运行，请勿用于其他环境。

## 1. 结果索引（按作业要求逐项）

> 本 README 所在目录即作业要求的提交根目录；以下路径均相对本目录。按作业 §5“需要提交的材料”和 §3.5、§3.6 逐项列出结果与材料所在位置；程序运行与现场演示步骤见第 2 节“环境与初始化”、第 6 节“演示步骤”等章节。

### 1.1 提交材料位置（作业 §5）

| 作业要求提交的材料 | 本提交中的位置 | 结果/内容 |
| --- | --- | --- |
| E-R 图 | [E-R图.pdf](E-R图.pdf)（第 1 页） | 9 个实体及主码、各实体间联系及基数（IE 读法，数字标在实体端）；图下注明基数与角色、借还与审计、会话/事件/时钟约束 |
| 关系模式表（含规范化分析及必要说明） | [关系模式表.pdf](关系模式表.pdf)（共 3 页） | **第 1 页**：9 个关系模式的主码/候选码/属性/外码，函数依赖与 1NF/2NF/3NF 取舍（`due_at`、审计快照、登录名快照等有说明的冗余）；**第 2 页**：借还事务与完整性、视图与授权边界、密码与会话安全、Q1–Q7 查询口径与初始样例；**第 3 页**：查询优化（Q6 定位、SQL 改写、覆盖索引、EXPLAIN、129,000 行性能对照、其他保留索引） |
| 使用的数据 | [示例数据/seed.sql](示例数据/seed.sql) | 3 家管理单位（第 5 行起）、4 个类别（第 10 行起）、36 个账户（第 16 行起）、24 件设备（第 54 行起）、137 笔借还（第 86 行起；第 80–85 行为 Q7 样例注释）、129 条审计（第 225 行起）、308 条事件（第 356 行起）；样例覆盖与初始结果见第 4 节“演示账户”、第 7 节“查询口径与答辩说明” |
| SQL 程序（含建表、初始化及 §3.5 对应内容） | [SQL程序/](SQL程序) 共 6 个文件 | 见 1.1.1 节“SQL 程序文件细分”；Q1–Q7、触发器、优化、权限的逐项位置见 1.2 节 |
| 用户程序代码 | [源代码/](源代码) 共 4 个 Java 文件；日志统计另见 [MapReduce/LogMapReduce.java](MapReduce/LogMapReduce.java) | `CampusApp.java`：Swing 三类角色界面与功能入口；`Database.java`：JDBC 连接/调用/错误提示；`Passwords.java`：PBKDF2 密码派生；`LogPublisher.java`：日志发布进程（文件锁、原子替换）；具体位置见 1.3 节 |
| MapReduce 日志、程序、运行命令及结果 | [MapReduce/](MapReduce) 共 4 个文件 | 日志 `历史操作.log`、程序 `LogMapReduce.java`、运行命令 `运行说明.md`、结果 `统计结果.tsv`；逐项位置见 1.4 节 |
| 小组分工情况 | [小组分工情况.md](小组分工情况.md) | 组长/组员姓名、学号、完成工作、组内商议给分占比（各 50%）、组长联系方式 |
| README 文档 | 本文件 `README.md`（顶层） | 结果索引（第 1 节）、环境与初始化（第 2 节）、Windows 运行说明（第 3 节）、演示账户（第 4 节）、模拟时间（第 5 节）、演示步骤（第 6 节，含 6.2 权限拒绝与事务回滚）、查询口径与答辩说明（第 7 节）、文件说明（第 8 节） |

#### 1.1.1 SQL 程序文件细分

| 文件 | 行数 | 对应内容/结果 |
| --- | --- | --- |
| [SQL程序/初始化.sql](SQL程序/初始化.sql) | 7 | 初始化入口：依次导入建表、样例数据、触发器、应用过程、报表过程、权限 |
| [SQL程序/01_schema.sql](SQL程序/01_schema.sql) | 129 | 9 张表（第 6–100 行）：`management_unit`、`equipment_category`、`account`、`equipment`、`loan`、`return_audit`、`demo_clock`、`app_session`、`operation_event`；`active_equipment` 生成列与唯一键（第 54–59 行）；索引（含第 63 行 `ix_loan_equipment_return`）；3 个视图 `v_account`/`v_equipment`/`v_loan`（第 102/108/117 行） |
| [SQL程序/02_integrity.sql](SQL程序/02_integrity.sql) | 76 | 6 个触发器：`clock_forward_only`（4–10）、`equipment_guard`（12–24）、`loan_before_insert`（26–38）、`loan_before_update`（40–59）、`loan_audit`（61–68）、`loan_no_delete`（70–74） |
| [SQL程序/03_application.sql](SQL程序/03_application.sql) | 494 | 认证/会话与角色校验（`require_actor` 4–18、`sp_salt` 44–49、`sp_login` 51–77、`sp_logout` 79–82）；注册/资料（84–138）；设备清单/记录（160–208）；时钟锁与同刻跨单位（20–23、210–221）；借用（223–251）、归还（253–279）、设备维护（281–340）、统计/账户/管理员/目录（342–482）；日志读取（484–492） |
| [SQL程序/04_reports.sql](SQL程序/04_reports.sql) | 157 | 查询视图 `v_library_usage`（6–15）、`v_practice_overdue`（17–25）；`sp_report`（27–155）内 Q1–Q7 七段 SQL 与只读一致性快照；仅 `SYSADMIN` 可调用 |
| [SQL程序/05_permissions.sql](SQL程序/05_permissions.sql) | 29 | 创建本机 `campus_app`/`campus_log` 账号（第 5–6 行）；给 `campus_app` 19 个过程 EXECUTE 授权（第 8–26 行）、给 `campus_log` 2 个日志读取过程授权（第 28–29 行）；无基表权限 |

### 1.2 第 3.5 节结果：Q1–Q7、优化、触发器、事务与权限

#### 1.2.1 Q1–Q7：计算口径、SQL 实现与初始结果

Q1–Q7 的 SQL 均在 [SQL程序/04_reports.sql](SQL程序/04_reports.sql) 的 `sp_report` 中（第 27–155 行）；系统管理员登录后在客户端“课程查询 Q1–Q7”页选择即可（也可以 `CALL sp_report(sysadmin_token, 题号)` 调用）。计算规则与样例同时写在 `关系模式表.pdf` 第 2 页“查询口径与样例”和本 README 第 7 节“查询口径与答辩说明”。

| 题号 | 计算规则与初始样例位置 | SQL 实现位置（`04_reports.sql`） | 初始结果摘要（全新初始化） |
| --- | --- | --- | --- |
| Q1 | `关系模式表.pdf` 第 2 页 Q1；README 查询口径/演示步骤 4 | 第 36–54 行（`WHEN 1`） | 3 行：王子明 4 次/最近 E002；王小明 0 次/NULL；王一明远 4 次/最近 E004 |
| Q2 | `关系模式表.pdf` 第 2 页 Q2；README 查询口径 | 第 55–69 行（`WHEN 2`） | 18 行，总体 4.8h；首行 1 号王子明 4.5h；2.8h 并列展示顺序 9→13→12 |
| Q3 | `关系模式表.pdf` 第 2 页 Q3；README 查询口径 | 第 70–81 行（`WHEN 3`） | 10 行：24 号沈浩辰 91.0h 第一、6 号刘嘉宁 84.6h 第二；第 10/11 名均 18.5h，按登录名取 11 号 |
| Q4 | `关系模式表.pdf` 第 2 页 Q4；README 查询口径 | 第 82–89 行（`WHEN 4`），使用第 6–15 行视图 `v_library_usage` | 2 行并列：E001 相机 12 次 42.0h；E002 投影仪 12 次 36.0h |
| Q5 | `关系模式表.pdf` 第 2 页 Q5；README 查询口径 | 第 90–99 行（`WHEN 5`），使用第 17–25 行视图 `v_practice_overdue` | 14 行：E017、E018 各 7 条历史，均逾期 26.0h；按设备编号、借用编号升序 |
| Q6 | `关系模式表.pdf` 第 2 页 Q6；README 查询口径；优化分析见 PDF 第 3 页 | 第 100–126 行（`WHEN 6`）；覆盖索引 `ix_loan_equipment_return` 见 `01_schema.sql` 第 63 行 | 28 行 = 25 条信息技术服务中心归还明细 + 3 名在该中心归还 0 次者（3、16、19 号）各 1 行；入选 11 人 |
| Q7 | `关系模式表.pdf` 第 2 页 Q7（12-19/24 为代表行）；README 查询口径（完整 3 行） | 第 127–150 行（`WHEN 7`） | 3 行：2026-12-16 10 号周筱婷（两笔合计 16.9h > 当日均值 16.5h，单笔均低于均值）；2026-12-19 6 号刘嘉宁 17.6h、24 号沈浩辰 43.0h（均 > 3.0h） |

> Q1–Q7 均为 `sp_report` 中实际执行的 SQL，结果由数据库实时计算，不是写死的常量；`sp_report` 先 `require_actor(...,'SYSADMIN',...)`，并在 `START TRANSACTION WITH CONSISTENT SNAPSHOT` 中完成七题查询。初始数值以全新初始化（未做现场借还）为准，现场操作后 Q2/Q4 会按真实数据变化，见第 6 节“演示步骤”第 4 步说明。

#### 1.2.2 查询优化、触发器、事务并发与权限

| 作业条目 | 实现/证明位置 | 说明与操作演示位置 |
| --- | --- | --- |
| 查询优化：最慢查询、优化手段与性能分析 | `关系模式表.pdf` 第 3 页“查询优化”（Q6 定位、SQL 改写、覆盖索引、EXPLAIN、129,000 行对照表、其他保留索引）；索引 `ix_loan_equipment_return (equipment_id, returned_at, borrower_id)` 在 `SQL程序/01_schema.sql` 第 63 行；最终 Q6 SQL 在 `SQL程序/04_reports.sql` 第 100–126 行 | 第 7 节“查询口径与答辩说明”的 Q6 证据边界：覆盖索引、25,003 行与约 21% 降幅可复核；原始 5.7.24 造数/计时脚本未随包 |
| 触发器 Q1：新增借用时检查设备维护状态，非正常拒绝并报错 | `SQL程序/02_integrity.sql` 第 26–38 行 `loan_before_insert`（还校验时间/48h/归还字段）；`03_application.sql` 第 223–251 行 `sp_borrow` 调用该插入 | `关系模式表.pdf` 第 2 页“借还事务与完整性”第 4 点；第 6 节“演示步骤”第 1 步（借维修中的 E007 报“设备不存在或维护状态不允许借出”） |
| 触发器 Q2：归还时间由空变非空时写审计，回滚不保留 | `SQL程序/02_integrity.sql` 第 40–59 行 `loan_before_update`、第 61–68 行 `loan_audit`；审计表 `return_audit` 在 `01_schema.sql` 第 67–75 行 | `关系模式表.pdf` 第 2 页“借还事务与完整性”第 4 点；6.2 节“权限拒绝与事务回滚”的 `START TRANSACTION … UPDATE loan 128 … ROLLBACK` 演示：回滚前审计 1 条、回滚后 0 条、loan 128 仍未还 |
| 借用、归还、设备状态变更使用事务；失败回滚；并发至多一方成功 | `SQL程序/03_application.sql`：`lock_clock` 20–23、`check_same_time` 210–221、`sp_borrow` 223–251、`sp_return` 253–279、`sp_save_equipment` 281–340；`01_schema.sql` 第 54–59 行在借唯一生成列/唯一键；`02_integrity.sql` 设备/借用守卫触发器 | `关系模式表.pdf` 第 2 页“借还事务与完整性”第 1–4 点；第 6 节“演示步骤”第 2 步（双窗口抢 E001，一方成功、另一方“设备尚未归还”）、第 5 节“模拟时间”（同刻先还后借）、6.2 节权限/回滚演示；完整演示流程与口径见后文 |
| 权限：借用人看他人记录被拒、管理员跨单位归还被拒、普通用户改角色被拒；数据库授权 + 应用检查 | `SQL程序/05_permissions.sql` 第 5–29 行（`campus_app` 仅 19 个过程 EXECUTE、`campus_log` 仅 2 个）；`03_application.sql` 第 4–18 行 `require_actor` 及 `sp_records`/`sp_return`/`sp_manage_account` 等角色与行范围校验 | `关系模式表.pdf` 第 2 页“视图与授权边界”；6.2 节“权限拒绝与事务回滚”给出可直接粘贴到 `campus_app` 客户端的三段 SQL 及三条预期拒绝信息 |

### 1.3 用户程序代码位置（作业 §3.4、§2.1）

客户端主程序 [源代码/CampusApp.java](源代码/CampusApp.java) 按角色装配页面，入口方法与功能对应如下：

| 功能 | 客户端方法/位置（`CampusApp.java` 当前行号） | 服务端配合 |
| --- | --- | --- |
| 登录、角色选择、退出 | `login`（140）、`showHome`（204）、`logout`（253） | `sp_salt`、`sp_login`、`sp_logout`、`require_actor` |
| 借用人注册（只创建借用人） | `register`（170） | `sp_register` |
| 设备查询/筛选、借用；管理员/系统管理员维护设备 | `addInventory`（286）、`editEquipment`（330） | `sp_inventory`、`sp_borrow`、`sp_save_equipment` |
| 借还记录（借用人本人 / 管理员本单位 / 系统管理员全局）与归还 | `addRecords`（361，“办理归还”按钮绑定 `sp_return`） | `sp_records`、`sp_return` |
| 使用统计 | `addSummary`（387） | `sp_summary` |
| 系统管理员：账户、管理员、单位/类别、设备 | `addAccounts`（393）、`createManager`（411）、`editAccount`（440）、`addCatalog`（463）、`editCatalog`（492） | `sp_accounts`、`sp_create_manager`、`sp_manage_account`、`sp_catalog` |
| 系统管理员：课程查询 Q1–Q7、日志统计（MapReduce） | `addReports`（501）、`addMapReduce`（510） | `sp_report`；`LogMapReduce.analyze` 读取 `LogPublisher.output()` |
| 个人信息与联系方式/密码修改 | `addProfile`（534）、`editProfile`（558） | `sp_profile`、`sp_salt`、`sp_save_profile` |

其他用户程序：`源代码/Database.java`（JDBC 连接与过程调用、错误码中文映射）、`源代码/Passwords.java`（PBKDF2-HMAC-SHA256，210,000 轮、16 字节随机盐）、`源代码/LogPublisher.java`（日志发布：独立 `campus_log` 账号、文件锁、同目录临时文件原子替换）；日志统计程序 `MapReduce/LogMapReduce.java` 见 1.4 节。

### 1.4 第 3.6 节 MapReduce 结果逐项索引

| 作业要求 | 位置 | 内容/结果 |
| --- | --- | --- |
| 历史日志：2026-12-14 至 12-20，借还操作与历史借还记录一致 | [MapReduce/历史操作.log](MapReduce/历史操作.log) | 308 行 = 137 BORROW + 129 RETURN + 42 LOGIN；由 `示例数据/seed.sql` 的 308 条 `operation_event` 按时间生成（`operation_event` 与借还/审计同事务） |
| MapReduce 程序 | [MapReduce/LogMapReduce.java](MapReduce/LogMapReduce.java) | `map` 保留 12-14～12-20 的 BORROW/RETURN，过滤 LOGIN，输出 `(TOTAL, -, 操作)` 与 `(USER, 登录名, 操作)`；`reduce` 按键求和；`report` 为等价并行流入口 |
| 运行命令与说明 | [MapReduce/运行说明.md](MapReduce/运行说明.md) | POSIX 两阶段命令 `map → LC_ALL=C sort → reduce`（`map` 与 `reduce` 用管道连接）；Windows/单进程 `report` 命令；输入格式、过滤/排名规则与日志发布一致性说明 |
| Q1：12-14～12-20 借、还操作各自总次数 | [MapReduce/统计结果.tsv](MapReduce/统计结果.tsv) 第 1–4 行 | 日期范围 `2026-12-14 至 2026-12-20`；**BORROW 137、RETURN 129** |
| Q2：每位用户借还次数、总操作数前十（每种操作次数） | [MapReduce/统计结果.tsv](MapReduce/统计结果.tsv) 第 6–16 行；规则见 `MapReduce/运行说明.md` | 列：排名/登录名/借用/归还/合计；按总操作数降序、登录名升序取前 10；初始第 1–3 为 admin_lib01（50）、admin_prac01（42）、admin_it01（37），第 10 为 stu010（8） |
| 日志与数据库历史记录一致 | `示例数据/seed.sql` 的 `operation_event`（第 356 行起）、`MapReduce/历史操作.log`；第 4 节“演示账户”、第 6 节“演示步骤”第 4 步 | 137 BORROW/129 RETURN 事件与 137 笔借还记录、129 条审计逐笔一致；12-21 现场事件在区间外，不计入历史统计（仍 137/129） |

### 1.5 数据、环境与演示说明位置（§3.3、§2.2、§3.7）

| 作业要求 | 位置 | 说明 |
| --- | --- | --- |
| 数据量、类别/单位/状态覆盖与查询样例 | `示例数据/seed.sql`（注释与数据）；第 4 节“演示账户”、第 7 节“查询口径与答辩说明” | 24 设备（4 类各 6、3 单位各 8，每家含借出/空闲/维修/停用）；32 借用人（含 5 人未借用）、3 设备管理员、1 系统管理员；137 借还（129 已还、2 逾期未还、6 未逾期、其中 1 笔恰好到期）；129 审计；Q1–Q7 有效样例（Q7 含同日两笔求和、多日期多借用人） |
| 环境配置、数据库初始化与运行方法 | 第 2 节“环境与初始化”、第 3 节“Windows 运行说明”；`SQL程序/初始化.sql` | JDK 17+、MySQL 5.7/8.0、Connector/J 8.0.33；`初始化.sql` 重建演示库；先启动 `LogPublisher`，再启动 `CampusApp` |
| 演示账户 | 第 4 节“演示账户” | 9 个常用账户；全部 32 名借用人演示口令均为 `Campus2026!` |
| 模拟时间配置 | 第 5 节“模拟时间” | 初始 `2026-12-21 12:00:00`；安装账号 `UPDATE demo_clock` 只能前进；128 在 +1 秒后由未归还变逾期未归还 |
| 现场演示步骤（借还、并发、停用归还、Q1–Q7、日志统计、权限拒绝、审计回滚） | 第 6 节“演示步骤”（6.1 演示流程、6.2 权限拒绝与事务回滚）、第 5 节“模拟时间” | 含每个场景的点击/命令、预期结果与初始数值说明；完整演示的推荐顺序见 6.1 开头及第 4 步说明 |

## 2. 环境与初始化

- JDK 17 或以上、MySQL 5.7 或 8.0、MySQL Connector/J 8.0.33。演示在 MySQL 5.7.24 上验证。以下命令在 README 所在目录运行；Windows 请直接使用下方「Windows 运行说明」中的命令。
- MySQL 须监听本机 `127.0.0.1`。安装账号需能建库、建存储过程和触发器、创建数据库账号并授权。默认库名为 `campus_equipment`。
- `初始化.sql` 会重建课程专用数据库及其两个运行账号。初始化时依次建立关系表、导入样例、创建触发器和存储过程，再授予执行权限。

```sh
mysql --default-character-set=utf8mb4 -u root -p < SQL程序/初始化.sql
```

如果 MySQL 在其他端口运行，请在初始化命令中加相应的连接选项（如 `-P 3307`），并为启动客户端和日志进程的终端设置 `CAMPUS_DB_PORT`，默认 3306。

下载 [MySQL Connector/J 8.0.33](https://repo.maven.apache.org/maven2/com/mysql/mysql-connector-j/8.0.33/mysql-connector-j-8.0.33.jar)，本例将 JAR 放在 `lib` 下。该 JAR 的 SHA-256 为 `e2a3b2fc726a1ac64e998585db86b30fa8bf3f706195b78bb77c5f99bf877bd9`，下载后可自行核对。编译时无需加载 JDBC 驱动。

```sh
javac --release 17 -encoding UTF-8 -d build 源代码/CampusApp.java 源代码/Database.java 源代码/Passwords.java 源代码/LogPublisher.java MapReduce/LogMapReduce.java
```

先在一个终端启动日志发布进程，看到“日志已发布”后，在另一终端启动客户端。

```sh
java -cp 'build:lib/mysql-connector-j-8.0.33.jar' LogPublisher
java -cp 'build:lib/mysql-connector-j-8.0.33.jar' CampusApp
```

客户端默认使用数据库账号 `campus_app`，日志进程使用 `campus_log`。运行密码在 `SQL程序/05_permissions.sql` 中配置。如改动，分别在启动终端设置 `CAMPUS_APP_PASSWORD` 和 `CAMPUS_LOG_PASSWORD`。日志默认写到 `运行数据/操作.log`，可用环境变量 `CAMPUS_LOG_PATH` 指定其他路径，两进程用同一路径。从客户端退出后，可用 Ctrl+C 停止发布进程。

## 3. Windows 运行说明

以下步骤适用于 Windows 10 / 11，命令在 `cmd.exe` 中执行。先在文件资源管理器打开仓库根目录（含 `README.md` 的目录），在地址栏输入 `cmd` 并回车，即可在该目录打开命令提示符。

1. 确认工具可用。安装 JDK 17 或以上（需包含 `javac`）和 MySQL 5.7 / 8.0，并确保 MySQL 服务已启动：

   ```bat
   java -version
   javac -version
   mysql --version
   ```

   如果提示找不到 `javac`，请安装 JDK（不是仅 JRE）并重新打开终端；如果提示找不到 `mysql`，请把 MySQL 的 `bin` 目录（例如 `C:\Program Files\MySQL\MySQL Server 8.0\bin`）加入 `PATH`，或在该终端用 `mysql.exe` 的完整路径代替下面的 `mysql`。也可以用 `where javac`、`where mysql` 检查实际调用的程序。若连接数据库失败，请确认 Windows 服务中的 MySQL 已启动（服务名通常为 `MySQL80`，MySQL 5.7 为 `MySQL57`）。

2. 准备驱动。可以从 [MySQL Connector/J 8.0.33](https://repo.maven.apache.org/maven2/com/mysql/mysql-connector-j/8.0.33/mysql-connector-j-8.0.33.jar) 手动下载并另存为 `lib\mysql-connector-j-8.0.33.jar`，也可以在 `cmd.exe` 中执行：

   ```bat
   if not exist lib mkdir lib
   curl.exe -L -o lib\mysql-connector-j-8.0.33.jar https://repo.maven.apache.org/maven2/com/mysql/mysql-connector-j/8.0.33/mysql-connector-j-8.0.33.jar
   ```

3. 初始化数据库（会重建 `campus_equipment`，需输入 MySQL root 密码）：

   ```bat
   mysql --default-character-set=utf8mb4 -u root -p < SQL程序\初始化.sql
   ```

   PowerShell 不支持 `<` 输入重定向，这一步请在 `cmd.exe` 中执行（在 PowerShell 里输入 `cmd` 进入命令提示符即可）。

   若提示 `Failed to open file 'SQL程序/...'`（少数 Windows MySQL 客户端无法解析中文相对路径），可改为逐文件重定向：在仓库根目录按 `初始化.sql` 中的顺序，分别对 `SQL程序\01_schema.sql`、`示例数据\seed.sql`、`SQL程序\02_integrity.sql`、`SQL程序\03_application.sql`、`SQL程序\04_reports.sql`、`SQL程序\05_permissions.sql` 执行同样带 `--default-character-set=utf8mb4 -u root -p` 的命令，例如 `mysql --default-character-set=utf8mb4 -u root -p < SQL程序\01_schema.sql`。

4. 编译：

   ```bat
   javac --release 17 -encoding UTF-8 -d build 源代码\CampusApp.java 源代码\Database.java 源代码\Passwords.java 源代码\LogPublisher.java MapReduce\LogMapReduce.java
   ```

5. 启动。打开两个 `cmd.exe` 窗口并都进入仓库根目录。先在窗口 A 启动日志发布进程，看到“日志已发布”后，再在窗口 B 启动客户端。

   窗口 A（日志发布进程，保持运行）：

   ```bat
   java -cp "build;lib\mysql-connector-j-8.0.33.jar" LogPublisher
   ```

   窗口 B（桌面客户端）：

   ```bat
   java -cp "build;lib\mysql-connector-j-8.0.33.jar" CampusApp
   ```

   Windows 的类路径分隔符是 `;`，与 macOS / Linux 的 `:` 不同；`-cp` 参数须加双引号。关闭客户端后，在窗口 A 按 `Ctrl+C` 停止发布进程。

6. 修改端口、账号密码或日志路径。在启动对应进程的终端中先 `set` 变量，再执行启动命令；每个新开的 `cmd.exe` 窗口都要重新设置。下面以非默认端口和自定义日志路径为例，若改过数据库密码，请把占位文字换成实际值：

   ```bat
   set "CAMPUS_DB_PORT=3307"
   set "CAMPUS_APP_PASSWORD=你的应用账号密码"
   set "CAMPUS_LOG_PASSWORD=你的日志账号密码"
   set "CAMPUS_LOG_PATH=D:\campus-data\operation.log"
   ```

   `CAMPUS_DB_PORT` 只影响 Java 客户端和日志进程，初始化 `mysql.exe` 时仍需另加 `-P 3307`；`CAMPUS_APP_PASSWORD` 供客户端使用，`CAMPUS_LOG_PASSWORD` 供日志进程使用，必须与 `SQL程序\05_permissions.sql` 中的密码一致。默认日志路径为当前目录下的 `运行数据\操作.log`，客户端和日志进程须使用相同的 `CAMPUS_LOG_PATH`。发布期间不要让其他程序占用日志文件；若路径不可写或被占用，发布进程会提示失败并自动重试，建议把日志放在本地磁盘。

**PowerShell 说明**：编译、启动和 `report` 命令与 cmd 相同；初始化请用 `cmd.exe`，或在 PowerShell 中执行 `cmd /c "mysql --default-character-set=utf8mb4 -u root -p < SQL程序\初始化.sql"`。环境变量改用 `$env:CAMPUS_DB_PORT = "3307"` 这样设置。日志统计请见 [MapReduce/运行说明.md](MapReduce/运行说明.md)。

## 4. 演示账户

| 登录名 | 密码 | 登录时选择的角色或说明 |
| --- | --- | --- |
| `stu001`、`stu002` | `Campus2026!` | 借用人。王子明有历史，王小明初始无记录 |
| `stu026`、`stu029` | `Campus2026!` | 借用人。前者恰好到期，后者已有 3 件未还 |
| `stu030` | `Campus2026!` | 已停用的借用人。E019 仍可由所属单位办理归还 |
| `admin_lib01` | `Manage2026!` | 设备管理员，图书馆 |
| `admin_it01` | `Manage2026!` | 设备管理员，信息技术服务中心 |
| `admin_prac01` | `Manage2026!` | 设备管理员，学生实践中心 |
| `sysadmin` | `System2026!` | 系统管理员 |

全部 32 名借用人的演示口令均为 `Campus2026!`，表中只列出演示常用的账户，其余借用人（如 `stu024` 沈浩辰、`stu018` 朱婉清等）可直接用对应登录名登录。借用人账户由登录页“借用人注册”创建；系统管理员负责现有借用人及管理员账户的维护（编辑、启用/停用、删除）。

样例共有 3 家管理单位、4 个类别、24 件设备、32 名借用人、3 名设备管理员、1 名系统管理员及 137 笔借用记录。其中 129 笔已归还、2 笔逾期未归还、6 笔当前未逾期。归还审计 129 条。

## 5. 模拟时间

初始模拟北京时间为 `2026-12-21 12:00:00`，业务时间存为无时区转换的 MySQL `DATETIME`。用数据库安装账号执行以下语句可将时间向前调整一秒。刷新借还列表后，编号 128（E003）由未归还变为逾期未归还。

```sql
UPDATE campus_equipment.demo_clock
SET now_at = '2026-12-21 12:00:01'
WHERE clock_id = 1;
```

如需回到初始时间，先关闭客户端和日志发布进程，重新执行初始化命令，再启动发布进程。发布进程启动时从数据库重新生成日志文件。现场操作与日志均使用模拟时间，登录会话有效期用实际 UTC 时间计算；会话失效（停用、改密或过期）后客户端会自动返回登录页并提示重新登录。

同一时刻的跨单位限制按借用人核对，合并其借出、归还两类事件。每次归还仍由设备所属单位的管理员操作。对同一件设备，可在同一秒先归还再借出。

## 6. 演示步骤

### 6.1 演示流程

以下各步共用同一套初始化数据。**Q1–Q7 的初始样例以全新初始化、尚未做现场借还的数据库为准**；推荐先以 `sysadmin` 核对第 4 步的初始查询与日志统计，再执行第 1–3 步的现场操作。现场借用/归还会使 Q2、Q4 等实时查询随数据变化，具体见第 4 步说明。

1. 用 `stu001` 登录，按类别、单位、名称筛选设备。尝试借维修中的 E007，页面会显示触发器返回的原因。也可用 `stu029` 尝试借任一空闲设备，验证三件上限。
2. 打开两个客户端窗口，分别用 `stu001`、`stu002` 登录。两边均选中空闲的 E001，打开借用确认对话框，再同时确认。先提交的一方借到设备，另一方收到“设备尚未归还”。用图书馆管理员归还后，可在同一模拟时刻再次借出。
3. 用学生实践中心管理员打开“借还记录”，在“状态范围”选择“仅未归还”（选择后自动刷新，也可点“刷新”），为停用借用人办理第 137 笔（E019）。归还成功后界面会自动把“状态范围”切回“全部”并刷新，第 137 笔在“归还时间”“归还办理人”两列显示 `2026-12-21 12:00:00` 和 `李宛`。用安装账号查询 `SELECT * FROM campus_equipment.return_audit WHERE loan_id = 137;` 查看审计。
4. 用 `sysadmin` 打开“课程查询 Q1–Q7”。**全新初始化、未做步骤 1–3 现场操作时**，Q1 中王小明为 0 次，王子明最近借的是 E002；Q4 中 E001、E002 均为 12 次；Q5 的 E017、E018 同为 26.0h；Q6 中人员编号 3 在信息技术服务中心的归还次数为 0（本人在其它单位有归还记录）；Q7 返回 3 行：2026-12-16 的 10 号周筱婷，以及 2026-12-19 的 6 号刘嘉宁、24 号沈浩辰（周筱婷当日两笔逾期归还合计才超过当日平均，详见第 7 节“查询口径与答辩说明”）。在“日志统计”可看到历史区间借用 137 次、归还 129 次，12 月 21 日现场的操作不会计入此区间。

   **初始样例与现场操作的关系**：Q2/Q4 是实时查询。初始 Q2 为 18 行、总体 4.8h。步骤 2 给 E001 新增一笔 12-21 12:00:00 的现场借还（时长 0h）并计入图书馆使用统计：若只做这一笔借还，Q4 只显示 E001 13 次 42.0h（不再与 E002 并列 12 次），Q2 仍为 18 行、4.8h；若按步骤 2 继续在同一模拟时刻再借一笔 E001，E001 累计 14 次 42.0h。步骤 3 归还第 137 笔后，Q2 为 18 行、总体 4.9h（若步骤 2 由 `stu002` 抢到，则因王小明有 0.0h 归还记录变为 19 行，总体仍为 4.9h）；若再推进时钟并归还逾期的 loan 128（完整演示流程），Q2 总体为 5.2h，A 抢到时仍 18 行，B 抢到时为 19 行（王小明 0.0h）。要核对初始样例或展示“并列最多”，请先做本步查询，或重新初始化并重启日志进程后再看；Q1/Q3/Q5/Q6/Q7 与“日志统计”的 137/129 不受上述现场操作影响。

### 6.2 权限拒绝与事务回滚

用 MySQL 客户端以受限运行账号连接数据库，演示各项权限检查。

```sh
mysql --default-character-set=utf8mb4 -h 127.0.0.1 -u campus_app -p campus_equipment
```

以下 SQL 中的登录名和摘要均来自演示数据。课程系统平时由 Java 使用用户输入的密码和数据库返回的盐计算摘要并登录。

```sql
SET @borrower = LOWER(HEX(RANDOM_BYTES(32)));
CALL sp_login('stu001', '915214a49629c7aa0a95c09ba8c7b3a709166fcfec94f33bf6a4d514c913f900',
              'BORROWER', @borrower);
CALL sp_records(@borrower, 2, FALSE);
UPDATE account SET role = 'SYSADMIN' WHERE account_id = 1;

SET @librarian = LOWER(HEX(RANDOM_BYTES(32)));
CALL sp_login('admin_lib01', '8391fd7f8c4d137b8915985dd531b49cee2adca03c0d6a77c6d435f1722bbe38',
              'MANAGER', @librarian);
CALL sp_return(@librarian, 137);
CALL sp_logout(@borrower);
CALL sp_logout(@librarian);
```

上述三处拒绝分别来自借用记录的本人范围检查、数据库的基表 UPDATE 授权检查、归还的单位范围检查。命令在交互式客户端逐条执行。角色由数据库中的账户记录确定，登录窗口的角色选择还须通过校验。

在初始模拟时间下，使用安装账号演示审计回滚。

```sql
USE campus_equipment;
START TRANSACTION;
UPDATE loan SET returned_at = '2026-12-21 12:00:00', returned_by = 101
WHERE loan_id = 128;
SELECT * FROM return_audit WHERE loan_id = 128;
ROLLBACK;
SELECT * FROM return_audit WHERE loan_id = 128;
```

第一次查询有一条触发器插入的审计，回滚后为空，第 128 笔仍未归还。该演示依赖模拟时钟仍为初始 `2026-12-21 12:00:00`；若已推进过时钟，请先重新初始化。

## 7. 查询口径与答辩说明

- **Q2（显示并列与排序）**：过滤与排序均使用未舍入的秒均值，仅展示列四舍五入保留一位小数。总体平均为 `17,342.7907s ≈ 4.82h`，展示为 `4.8h`，共 18 人低于总体均值；初始第一行为 1 号王子明 4.5h。显示同为 2.8h 的 9、13、12 号，原始均值依次降低，故输出顺序为 9→13→12；显示同为 2.3h 的 5、17 号输出为 5→17；显示同为 3.5h 的 7、18 号输出为 7→18。这是“展示时才舍入”的结果，并非按显示值排序。
- **Q3（前十与并列）**：按借出时间 12-15～12-20 统计，未归还设备的时长计算至模拟当前时间；按总时长降序、登录名升序，取满 10 行。初始第一为 24 号沈浩辰 91.0h，第二为 6 号刘嘉宁 84.6h；第 10/11 名均精确为 18.5h：`stu011`（7 次）与 `stu018`（5 次），按登录名升序取 `stu011`；题面只要求“前十”，未要求保留并列。若改为只统计已归还记录，入选者会变化，因此本实现采用与 Q4/Q7 一致的“未还算到当前”口径。
- **Q7（逾期归还口径）**：按**实际归还日** `DATE(returned_at)` 归日；同一借用人同日的逾期秒数求和，再与该中心按**借出日**分组的所有借出记录平均时长比较（平均值的分母是借出记录条数，同一设备多次借出各计一次；未归还时长算至模拟当前）。初始数据给出 3 笔逾期归还、聚成 3 行：
  - **2026-12-16：10 号周筱婷**。loan 14 逾期 `7h57m`、loan 16 逾期 `8h55m`，单笔均低于当日中心借出平均 `16h27m（16.46h）`；两笔同日合计 `16h52m（16.87h）` 才超过均值，只有按“同一借用人同日求和”才入选。
  - **2026-12-19：6 号刘嘉宁、24 号沈浩辰**。刘嘉宁 loan 101 逾期 `17.58h`；沈浩辰 loan 73 逾期 `43h`；当日中心借出平均 `3.0h`，两人均超过。
  - 结果按日期、人员编号升序；均值按全部实践中心借出记录计算，包含仍未归还、算到当前模拟时间的记录；逾期日期当天没有借出记录则不参加比较。`关系模式表.pdf` 中举出的 12-19 / 24 号是其中一条代表结果，完整初始结果为上述 3 行。
- **Q4–Q7 与目录改名**：Q4–Q7 按初始化字典的稳定编号定位：单位 1=图书馆、2=信息技术服务中心、3=学生实践中心；类别 1–4=相机、投影仪、笔记本电脑、录音设备。系统管理员修改单位/类别显示名称不会改变报表口径；新增的单位/类别不纳入课程查询。
- **E-R 图阅读**：E-R 图采用概念到关系表的实现级画法，基数标在实体端（IE 读法）。框内 `PK` 后的第一个属性为主码；设备类别、管理单位的“名称”是唯一候选码（UQ），不是主码组成。
- **完整性约束的分层**：主码、外码、唯一键、ENUM、在借唯一生成列 `active_equipment` 等由声明式约束保证；“归还时间与经办人成对”“每人最多 3 件在借”“同刻跨单位限制”“管理员所属单位”等由触发器、存储过程及初始化数据共同保证。应用账号只有过程的 EXECUTE 权限，正常业务写入全部经过这些约束；安装账号直接改基表不属于业务写入路径（例如直接 `UPDATE loan` 归还只触发审计，不会自动补写 `RETURN` 日志事件）。
- **Q6 性能数据边界**：`关系模式表.pdf` 第 3 页的毫秒计时与 EXPLAIN 取自 MySQL 5.7.24 下的 129,000 行临时性能库；仓库未附原始造数/计时脚本与初版 Q6 SQL，故这些毫秒值不可直接复跑。可复核的是：覆盖索引 `ix_loan_equipment_return (equipment_id, returned_at, borrower_id)` 已在 `01_schema.sql` 建立、最终 Q6 使用该改写、性能库结果行数 25,003 = 25×1000 + 3 名零归还者各 1 行，以及约 21% 的降幅算术。初始 137 行小库上优化器选择可能与性能库不同，现场可用 `EXPLAIN` 说明覆盖索引的 `Using index`。

## 8. 文件说明

- `E-R图.pdf` 与 `关系模式表.pdf` 说明概念设计、规范化、事务与查询优化。
- `SQL程序` 包含建表、触发器、过程、Q1–Q7 与授权。初始化入口是 `初始化.sql`。
- `示例数据/seed.sql` 包含初始化的资料、借还记录、审计和操作事件。
- `源代码` 包含桌面程序和日志发布程序；`MapReduce` 包含统计程序、历史日志、运行说明和结果。
