# 校园共享设备借还管理系统

Java Swing 桌面客户端，MySQL 存储设备数据和借还记录。借用、归还、权限检查及课程查询由数据库存储过程执行。日志发布进程将已提交的事件写入文件，系统管理员可在客户端运行 MapReduce。

> 说明：仓库中的账户、姓名、电话、邮箱与借还记录均为课程演示用合成数据；演示口令仅用于本机运行，请勿用于其他环境。

## 环境与初始化

- JDK 17 或以上、MySQL 5.7 或 8.0、MySQL Connector/J 8.0.33。演示在 MySQL 5.7.24 上验证。以下命令在 README 所在目录运行；Windows 请直接使用下方「Windows 运行说明」中的命令。
- MySQL 须监听本机 `127.0.0.1`。安装账号需能建库、建存储过程和触发器、创建数据库账号并授权。默认库名为 `campus_equipment`。
- `初始化.sql` 会重建课程专用数据库及其两个运行账号。初始化时依次建立关系表、导入样例、创建触发器和存储过程，再授予执行权限。

```sh
mysql --default-character-set=utf8mb4 -u root -p < SQL程序/初始化.sql
```

如果 MySQL 在其他端口运行，请在初始化命令中加相应的连接选项（如 `-P 3307`），并为启动客户端和日志进程的终端设置 `CAMPUS_DB_PORT`，默认 3306。

下载 [MySQL Connector/J 8.0.33](https://repo.maven.apache.org/maven2/com/mysql/mysql-connector-j/8.0.33/mysql-connector-j-8.0.33.jar)，本例将 JAR 放在 `lib` 下。编译时无需加载 JDBC 驱动。

```sh
javac --release 17 -encoding UTF-8 -d build 源代码/CampusApp.java 源代码/Database.java 源代码/Passwords.java 源代码/LogPublisher.java MapReduce/LogMapReduce.java
```

先在一个终端启动日志发布进程，看到“日志已发布”后，在另一终端启动客户端。

```sh
java -cp 'build:lib/mysql-connector-j-8.0.33.jar' LogPublisher
java -cp 'build:lib/mysql-connector-j-8.0.33.jar' CampusApp
```

客户端默认使用数据库账号 `campus_app`，日志进程使用 `campus_log`。运行密码在 `SQL程序/05_permissions.sql` 中配置。如改动，分别在启动终端设置 `CAMPUS_APP_PASSWORD` 和 `CAMPUS_LOG_PASSWORD`。日志默认写到 `运行数据/操作.log`，可用环境变量 `CAMPUS_LOG_PATH` 指定其他路径，两进程用同一路径。从客户端退出后，可用 Ctrl+C 停止发布进程。

## Windows 运行说明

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

## 演示账户

| 登录名 | 密码 | 登录时选择的角色或说明 |
| --- | --- | --- |
| `stu001`、`stu002` | `Campus2026!` | 借用人。王子明有历史，王小明初始无记录 |
| `stu026`、`stu029` | `Campus2026!` | 借用人。前者恰好到期，后者已有 3 件未还 |
| `stu030` | `Campus2026!` | 已停用的借用人。E019 仍可由所属单位办理归还 |
| `admin_lib01` | `Manage2026!` | 设备管理员，图书馆 |
| `admin_it01` | `Manage2026!` | 设备管理员，信息技术服务中心 |
| `admin_prac01` | `Manage2026!` | 设备管理员，学生实践中心 |
| `sysadmin` | `System2026!` | 系统管理员 |

样例共有 3 家管理单位、4 个类别、24 件设备、32 名借用人、3 名设备管理员、1 名系统管理员及 137 笔借用记录。其中 129 笔已归还、2 笔逾期未归还、6 笔当前未逾期。归还审计 129 条。

## 模拟时间

初始模拟北京时间为 `2026-12-21 12:00:00`，业务时间存为无时区转换的 MySQL `DATETIME`。用数据库安装账号执行以下语句可将时间向前调整一秒。刷新借还列表后，编号 128（E003）由未归还变为逾期未归还。

```sql
UPDATE campus_equipment.demo_clock
SET now_at = '2026-12-21 12:00:01'
WHERE clock_id = 1;
```

如需回到初始时间，先关闭客户端和日志发布进程，重新执行初始化命令，再启动发布进程。发布进程启动时从数据库重新生成日志文件。现场操作与日志均使用模拟时间，登录会话有效期用实际 UTC 时间计算。

同一时刻的跨单位限制按借用人核对，合并其借出、归还两类事件。每次归还仍由设备所属单位的管理员操作。对同一件设备，可在同一秒先归还再借出。

## 演示步骤

1. 用 `stu001` 登录，按类别、单位、名称筛选设备。尝试借维修中的 E007，页面会显示触发器返回的原因。也可用 `stu029` 尝试借任一空闲设备，验证三件上限。
2. 打开两个客户端窗口，分别用 `stu001`、`stu002` 登录。两边均选中空闲的 E001，打开借用确认对话框，再同时确认。先提交的一方借到设备，另一方收到“设备尚未归还”。用图书馆管理员归还后，可在同一模拟时刻再次借出。
3. 用学生实践中心管理员打开“借还记录”，选“仅未归还”，为停用借用人办理第 137 笔（E019）。在该记录的详情列可见归还时间和经办人。用安装账号查询 `SELECT * FROM campus_equipment.return_audit WHERE loan_id = 137;` 查看审计。
4. 用 `sysadmin` 打开“课程查询 Q1–Q7”。初始 Q1 中王小明为 0 次，王子明最近借的是 E002。Q4 中 E001、E002 均为 12 次，Q5 的 E017、E018 同为 26.0h。Q6 中人员编号 3 的归还次数为 0。Q7 返回 2026-12-19 的人员编号 24。在“日志统计”可看到历史区间借用 137 次、归还 129 次，12 月 21 日现场的操作不会计入此区间。

### 权限拒绝与事务回滚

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

第一次查询有一条触发器插入的审计，回滚后为空，第 128 笔仍未归还。

## 文件说明

- `E-R图.pdf` 与 `关系模式表.pdf` 说明概念设计、规范化、事务与查询优化。
- `SQL程序` 包含建表、触发器、过程、Q1–Q7 与授权。初始化入口是 `初始化.sql`。
- `示例数据/seed.sql` 包含初始化的资料、借还记录、审计和操作事件。
- `源代码` 包含桌面程序和日志发布程序；`MapReduce` 包含统计程序、历史日志、运行说明和结果。
