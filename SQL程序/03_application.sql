USE campus_equipment;
DELIMITER //

CREATE PROCEDURE require_actor(IN p_token CHAR(64), IN p_role VARCHAR(10), OUT p_id INT)
BEGIN
    DECLARE v_actual_role VARCHAR(10);
    SET p_id = NULL;
    SELECT a.account_id, a.role INTO p_id, v_actual_role
    FROM app_session s JOIN account a USING (account_id)
    WHERE s.token_hash = SHA2(p_token, 256) AND s.expires_at > UTC_TIMESTAMP()
      AND a.enabled = 1;
    IF p_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 45001, MESSAGE_TEXT = '登录已失效，请重新登录';
    END IF;
    IF p_role IS NOT NULL AND v_actual_role <> p_role THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '没有此操作权限';
    END IF;
END//

CREATE PROCEDURE lock_clock(OUT p_now DATETIME)
BEGIN
    SELECT now_at INTO p_now FROM demo_clock WHERE clock_id = 1 FOR UPDATE;
END//

CREATE PROCEDURE check_contact(IN p_phone VARCHAR(30), IN p_email VARCHAR(120))
BEGIN
    IF p_phone IS NULL OR p_email IS NULL OR TRIM(p_phone) = '' OR
       p_email NOT REGEXP '^[^ @]+@[^ @]+[.][^ @]+$' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '请填写电话和有效的电子邮件';
    END IF;
END//

CREATE PROCEDURE check_credentials(
    IN p_login VARCHAR(30), IN p_salt CHAR(32), IN p_hash CHAR(64)
)
BEGIN
    IF p_login IS NULL OR CONVERT(p_login USING utf8mb4) COLLATE utf8mb4_bin NOT REGEXP '^[a-z0-9_]{3,30}$'
       OR p_salt IS NULL OR CONVERT(p_salt USING utf8mb4) COLLATE utf8mb4_bin NOT REGEXP '^[a-f0-9]{32}$'
       OR p_hash IS NULL OR CONVERT(p_hash USING utf8mb4) COLLATE utf8mb4_bin NOT REGEXP '^[a-f0-9]{64}$' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '登录名须为 3 到 30 位小写字母、数字或下划线';
    END IF;
END//

CREATE PROCEDURE sp_salt(IN p_login VARCHAR(30))
BEGIN
    -- 对不存在的登录名返回同长度的值，登录仍统一由 sp_login 校验。
    SELECT COALESCE((SELECT pwd_salt FROM account WHERE login_name = BINARY p_login),
                    SUBSTRING(SHA2(CONCAT('campus-salt:', p_login), 256), 1, 32)) AS salt;
END//

CREATE PROCEDURE sp_login(
    IN p_login VARCHAR(30), IN p_hash CHAR(64), IN p_role VARCHAR(10), IN p_token CHAR(64)
)
BEGIN
    DECLARE v_id INT;
    DECLARE v_now DATETIME;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    CALL lock_clock(v_now);
    SELECT account_id INTO v_id FROM account
    WHERE login_name = BINARY p_login AND pwd_hash = BINARY p_hash AND role = p_role;
    IF v_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '登录名、密码或角色错误';
    END IF;
    IF (SELECT enabled FROM account WHERE account_id = v_id) <> 1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '账户已停用';
    END IF;
    IF p_token IS NULL OR CONVERT(p_token USING utf8mb4) COLLATE utf8mb4_bin NOT REGEXP '^[a-f0-9]{64}$' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '登录凭据格式错误';
    END IF;
    DELETE FROM app_session WHERE account_id = v_id AND expires_at <= UTC_TIMESTAMP();
    INSERT INTO app_session VALUES (SHA2(p_token, 256), v_id, UTC_TIMESTAMP() + INTERVAL 12 HOUR);
    INSERT INTO operation_event (operated_at, login_name, operation)
    VALUES (v_now, p_login, 'LOGIN');
    COMMIT;
    SELECT * FROM v_account WHERE account_id = v_id;
END//

CREATE PROCEDURE sp_logout(IN p_token CHAR(64))
BEGIN
    DELETE FROM app_session WHERE token_hash = SHA2(p_token, 256);
END//

CREATE PROCEDURE sp_register(
    IN p_login VARCHAR(30), IN p_salt CHAR(32), IN p_hash CHAR(64),
    IN p_no VARCHAR(30), IN p_name VARCHAR(40), IN p_affiliation VARCHAR(80),
    IN p_phone VARCHAR(30), IN p_email VARCHAR(120)
)
BEGIN
    CALL check_credentials(p_login, p_salt, p_hash);
    CALL check_contact(p_phone, p_email);
    IF COALESCE(TRIM(p_no), '') = '' OR COALESCE(TRIM(p_name), '') = ''
       OR COALESCE(TRIM(p_affiliation), '') = '' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '学号或工号、姓名、所属单位均须填写';
    END IF;
    INSERT INTO account (login_name, role, campus_no, full_name, affiliation,
                         phone, email, pwd_salt, pwd_hash)
    VALUES (p_login, 'BORROWER', p_no, p_name, p_affiliation, p_phone, p_email, p_salt, p_hash);
END//

CREATE PROCEDURE sp_profile(IN p_token CHAR(64))
BEGIN
    DECLARE v_id INT;
    CALL require_actor(p_token, NULL, v_id);
    SELECT * FROM v_account WHERE account_id = v_id;
END//

CREATE PROCEDURE sp_save_profile(
    IN p_token CHAR(64), IN p_phone VARCHAR(30), IN p_email VARCHAR(120),
    IN p_old CHAR(64), IN p_salt CHAR(32), IN p_hash CHAR(64)
)
BEGIN
    DECLARE v_id INT;
    DECLARE v_now DATETIME;
    DECLARE v_role VARCHAR(10);
    DECLARE v_email VARCHAR(120);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    CALL lock_clock(v_now);
    CALL require_actor(p_token, NULL, v_id);
    SELECT role, email INTO v_role, v_email FROM account WHERE account_id = v_id;
    IF v_role = 'MANAGER' AND p_email IS NOT NULL AND BINARY p_email <> BINARY v_email THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '设备管理员不能修改电子邮件';
    END IF;
    CALL check_contact(p_phone, COALESCE(p_email, v_email));
    IF p_hash IS NOT NULL THEN
        IF p_old IS NULL OR NOT EXISTS (
            SELECT 1 FROM account WHERE account_id = v_id AND pwd_hash = BINARY p_old
        ) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '当前密码不正确';
        END IF;
        CALL check_credentials('profile', p_salt, p_hash);
        UPDATE account SET pwd_salt = p_salt, pwd_hash = p_hash WHERE account_id = v_id;
        DELETE FROM app_session WHERE account_id = v_id AND token_hash <> SHA2(p_token, 256);
    END IF;
    UPDATE account SET phone = p_phone, email = COALESCE(p_email, v_email) WHERE account_id = v_id;
    COMMIT;
END//

CREATE PROCEDURE sp_clock(IN p_token CHAR(64))
BEGIN
    DECLARE v_id INT;
    CALL require_actor(p_token, NULL, v_id);
    SELECT now_at FROM demo_clock WHERE clock_id = 1;
END//

CREATE PROCEDURE sp_lists(IN p_token CHAR(64), IN p_kind VARCHAR(12))
BEGIN
    DECLARE v_id INT;
    CALL require_actor(p_token, NULL, v_id);
    IF p_kind = 'UNIT' THEN
        SELECT unit_id, name FROM management_unit ORDER BY unit_id;
    ELSEIF p_kind = 'CATEGORY' THEN
        SELECT category_id, name FROM equipment_category ORDER BY category_id;
    ELSE
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '未知目录类型';
    END IF;
END//

CREATE PROCEDURE sp_inventory(
    IN p_token CHAR(64), IN p_unit INT, IN p_category INT, IN p_name VARCHAR(80)
)
BEGIN
    DECLARE v_id INT;
    DECLARE v_unit INT;
    DECLARE v_role VARCHAR(10);
    CALL require_actor(p_token, NULL, v_id);
    SELECT role, unit_id INTO v_role, v_unit FROM account WHERE account_id = v_id;
    SELECT equipment_id AS '设备编号', name AS '名称', model AS '型号',
           category AS '类别', unit AS '管理单位', location AS '存放地点',
           purchased_on AS '购入日期',
           CASE maintenance WHEN 'NORMAL' THEN '正常' WHEN 'REPAIR' THEN '维修' ELSE '停用' END AS '维护状态',
           CASE availability WHEN 'AVAILABLE' THEN '空闲' WHEN 'ON_LOAN' THEN '借出'
                WHEN 'REPAIR' THEN '维修' ELSE '停用' END AS '借用状态',
           category_id, unit_id, maintenance
    FROM v_equipment
    WHERE (v_role <> 'MANAGER' OR unit_id = v_unit)
      AND (p_unit IS NULL OR unit_id = p_unit)
      AND (p_category IS NULL OR category_id = p_category)
      AND (p_name IS NULL OR LOCATE(p_name, name) > 0)
    ORDER BY equipment_id;
END//

CREATE PROCEDURE sp_records(IN p_token CHAR(64), IN p_borrower INT, IN p_open BOOLEAN)
BEGIN
    DECLARE v_id INT;
    DECLARE v_unit INT;
    DECLARE v_role VARCHAR(10);
    CALL require_actor(p_token, NULL, v_id);
    SELECT role, unit_id INTO v_role, v_unit FROM account WHERE account_id = v_id;
    IF v_role = 'BORROWER' AND p_borrower IS NOT NULL AND p_borrower <> v_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '借用人只能查看自己的借还记录';
    END IF;
    SELECT l.loan_id AS '借用编号', l.equipment_id AS '设备编号', l.equipment AS '设备名称',
           l.unit AS '管理单位', l.borrower_id AS '人员编号', l.borrower AS '借用人',
           l.borrowed_at AS '借出时间', l.due_at AS '应还时间',
           l.returned_at AS '归还时间', l.manager AS '归还办理人',
           CASE l.loan_status WHEN 'OPEN' THEN '未归还' WHEN 'OVERDUE' THEN '逾期未归还'
                WHEN 'RETURNED' THEN '已归还' ELSE '逾期后归还' END AS '状态',
           CASE WHEN v_role <> 'BORROWER' THEN b.phone END AS '联系电话',
           CASE WHEN v_role <> 'BORROWER' THEN b.email END AS '电子邮件'
    FROM v_loan l JOIN account b ON b.account_id = l.borrower_id
    WHERE (v_role <> 'BORROWER' OR l.borrower_id = v_id)
      AND (v_role <> 'MANAGER' OR l.unit_id = v_unit)
      AND (p_borrower IS NULL OR l.borrower_id = p_borrower)
      AND (COALESCE(p_open, 0) = 0 OR l.returned_at IS NULL)
    ORDER BY l.borrowed_at DESC, l.loan_id DESC;
END//

CREATE PROCEDURE check_same_time(IN p_id INT, IN p_unit INT, IN p_now DATETIME)
BEGIN
    IF EXISTS (
        SELECT 1 FROM loan l JOIN equipment e USING (equipment_id)
        WHERE l.borrower_id = p_id AND l.borrowed_at = p_now AND e.unit_id <> p_unit
    ) OR EXISTS (
        SELECT 1 FROM loan l JOIN equipment e USING (equipment_id)
        WHERE l.borrower_id = p_id AND l.returned_at = p_now AND e.unit_id <> p_unit
    ) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '同一借用人在同一时刻不能跨单位办理借还';
    END IF;
END//

CREATE PROCEDURE sp_borrow(IN p_token CHAR(64), IN p_equipment VARCHAR(20))
BEGIN
    DECLARE v_id INT;
    DECLARE v_loan BIGINT;
    DECLARE v_unit INT;
    DECLARE v_now DATETIME;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    CALL lock_clock(v_now);
    CALL require_actor(p_token, 'BORROWER', v_id);
    SELECT unit_id INTO v_unit FROM equipment WHERE equipment_id = p_equipment;
    IF v_unit IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '设备不存在';
    END IF;
    IF EXISTS (SELECT 1 FROM loan WHERE active_equipment = p_equipment) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '设备尚未归还';
    END IF;
    IF (SELECT COUNT(*) FROM loan WHERE borrower_id = v_id AND returned_at IS NULL) >= 3 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '未归还设备已达 3 件';
    END IF;
    CALL check_same_time(v_id, v_unit, v_now);
    INSERT INTO loan (borrower_id, equipment_id, borrowed_at, due_at)
    VALUES (v_id, p_equipment, v_now, v_now + INTERVAL 48 HOUR);
    SET v_loan = LAST_INSERT_ID();
    INSERT INTO operation_event (operated_at, login_name, operation, loan_id)
    SELECT v_now, login_name, 'BORROW', v_loan FROM account WHERE account_id = v_id;
    COMMIT;
    SELECT v_loan AS loan_id, v_now + INTERVAL 48 HOUR AS due_at;
END//

CREATE PROCEDURE sp_return(IN p_token CHAR(64), IN p_loan BIGINT)
BEGIN
    DECLARE v_id INT;
    DECLARE v_unit INT;
    DECLARE v_device_unit INT;
    DECLARE v_borrower INT;
    DECLARE v_now DATETIME;
    DECLARE v_returned DATETIME;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    CALL lock_clock(v_now);
    CALL require_actor(p_token, 'MANAGER', v_id);
    SELECT unit_id INTO v_unit FROM account WHERE account_id = v_id;
    SELECT e.unit_id, l.borrower_id, l.returned_at INTO v_device_unit, v_borrower, v_returned
    FROM loan l JOIN equipment e USING (equipment_id) WHERE l.loan_id = p_loan;
    IF v_device_unit IS NULL OR v_device_unit <> v_unit THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '只能办理本单位设备的归还';
    END IF;
    IF v_returned IS NOT NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '这笔借用已办理归还';
    END IF;
    CALL check_same_time(v_borrower, v_unit, v_now);
    UPDATE loan SET returned_at = v_now, returned_by = v_id WHERE loan_id = p_loan;
    INSERT INTO operation_event (operated_at, login_name, operation, loan_id)
    SELECT v_now, login_name, 'RETURN', p_loan FROM account WHERE account_id = v_id;
    COMMIT;
END//

CREATE PROCEDURE sp_save_equipment(
    IN p_token CHAR(64), IN p_action VARCHAR(8), IN p_id VARCHAR(20), IN p_name VARCHAR(80),
    IN p_model VARCHAR(60), IN p_category INT, IN p_unit INT, IN p_location VARCHAR(100),
    IN p_purchased DATE, IN p_state VARCHAR(8)
)
BEGIN
    DECLARE v_actor INT;
    DECLARE v_actor_unit INT;
    DECLARE v_unit INT;
    DECLARE v_role VARCHAR(10);
    DECLARE v_now DATETIME;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    CALL lock_clock(v_now);
    CALL require_actor(p_token, NULL, v_actor);
    SELECT role, unit_id INTO v_role, v_actor_unit FROM account WHERE account_id = v_actor;
    SELECT unit_id INTO v_unit FROM equipment WHERE equipment_id = p_id;
    IF v_role = 'BORROWER' OR (v_role = 'MANAGER' AND
          (p_action <> 'EDIT' OR v_unit IS NULL OR v_unit <> v_actor_unit)) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '没有维护这件设备的权限';
    END IF;
    IF p_action IN ('EDIT','DELETE') AND v_unit IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '设备不存在';
    END IF;
    IF p_action = 'DELETE' THEN
        IF EXISTS (SELECT 1 FROM loan WHERE equipment_id = p_id) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '有借还历史的设备不可删除，可以停用';
        END IF;
        DELETE FROM equipment WHERE equipment_id = p_id;
    ELSEIF p_action IN ('ADD','EDIT') THEN
        IF COALESCE(TRIM(p_name), '') = '' OR COALESCE(TRIM(p_location), '') = ''
           OR p_state IS NULL OR p_state NOT IN ('NORMAL','REPAIR','DISABLED') THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '请填写名称、地点并选择维护状态';
        END IF;
        IF v_role = 'MANAGER' THEN
            IF p_model IS NOT NULL OR p_category IS NOT NULL OR p_unit IS NOT NULL OR p_purchased IS NOT NULL THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '设备管理员仅可修改名称、地点和状态';
            END IF;
            UPDATE equipment SET name = p_name, location = p_location, maintenance = p_state
            WHERE equipment_id = p_id;
        ELSE
            IF p_id IS NULL OR CONVERT(p_id USING utf8mb4) COLLATE utf8mb4_bin NOT REGEXP '^[A-Z0-9_-]{1,20}$'
               OR COALESCE(TRIM(p_model), '') = '' OR p_category IS NULL OR p_unit IS NULL
               OR p_purchased IS NULL THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '请填写设备编号、型号、购入日期、类别和单位';
            END IF;
            IF p_action = 'ADD' THEN
                INSERT INTO equipment VALUES
                    (p_id, p_name, p_model, p_category, p_unit, p_location, p_purchased, p_state);
            ELSE
                UPDATE equipment SET name = p_name, model = p_model, category_id = p_category,
                       unit_id = p_unit, location = p_location, purchased_on = p_purchased,
                       maintenance = p_state WHERE equipment_id = p_id;
            END IF;
        END IF;
    ELSE
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '未知设备维护操作';
    END IF;
    COMMIT;
END//

CREATE PROCEDURE sp_summary(IN p_token CHAR(64))
BEGIN
    DECLARE v_id INT;
    DECLARE v_unit INT;
    DECLARE v_role VARCHAR(10);
    CALL require_actor(p_token, NULL, v_id);
    SELECT role, unit_id INTO v_role, v_unit FROM account WHERE account_id = v_id;
    IF v_role = 'BORROWER' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '没有统计查询权限';
    END IF;
    SELECT u.name AS '管理单位', COALESCE(t.devices, 0) AS '设备数',
           COALESCE(s.borrowed, 0) AS '累计借出', COALESCE(s.returned, 0) AS '累计归还',
           COALESCE(s.open_count, 0) AS '未归还', COALESCE(s.overdue, 0) AS '逾期未归还'
    FROM management_unit u
    LEFT JOIN (SELECT unit_id, COUNT(*) AS devices FROM equipment GROUP BY unit_id) t USING (unit_id)
    LEFT JOIN (
        SELECT unit_id, COUNT(*) AS borrowed, COUNT(returned_at) AS returned,
               SUM(returned_at IS NULL) AS open_count, SUM(loan_status = 'OVERDUE') AS overdue
        FROM v_loan GROUP BY unit_id
    ) s USING (unit_id)
    WHERE v_role = 'SYSADMIN' OR u.unit_id = v_unit ORDER BY u.unit_id;
END//

CREATE PROCEDURE sp_accounts(IN p_token CHAR(64))
BEGIN
    DECLARE v_id INT;
    CALL require_actor(p_token, 'SYSADMIN', v_id);
    SELECT account_id AS '人员编号', login_name AS '登录名', full_name AS '姓名',
           CASE role WHEN 'BORROWER' THEN '借用人' WHEN 'MANAGER' THEN '设备管理员'
                ELSE '系统管理员' END AS '角色',
           campus_no AS '学号或工号', affiliation AS '所属单位',
           phone AS '电话', email AS '电子邮件',
           IF(enabled = 1, '正常','停用') AS '账户状态', role, unit_id, enabled
    FROM v_account ORDER BY account_id;
END//

CREATE PROCEDURE sp_create_manager(
    IN p_token CHAR(64), IN p_login VARCHAR(30), IN p_salt CHAR(32), IN p_hash CHAR(64),
    IN p_name VARCHAR(40), IN p_unit INT, IN p_phone VARCHAR(30), IN p_email VARCHAR(120)
)
BEGIN
    DECLARE v_id INT;
    DECLARE v_now DATETIME;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    CALL lock_clock(v_now);
    CALL require_actor(p_token, 'SYSADMIN', v_id);
    CALL check_credentials(p_login, p_salt, p_hash);
    CALL check_contact(p_phone, p_email);
    IF COALESCE(TRIM(p_name), '') = '' OR p_unit IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '请填写管理员姓名和所属单位';
    END IF;
    INSERT INTO account (login_name, role, full_name, unit_id, phone, email, pwd_salt, pwd_hash)
    VALUES (p_login, 'MANAGER', p_name, p_unit, p_phone, p_email, p_salt, p_hash);
    COMMIT;
END//

CREATE PROCEDURE sp_manage_account(
    IN p_token CHAR(64), IN p_action VARCHAR(8), IN p_target INT, IN p_name VARCHAR(40),
    IN p_campus VARCHAR(30), IN p_affiliation VARCHAR(80), IN p_phone VARCHAR(30),
    IN p_email VARCHAR(120), IN p_enabled BOOLEAN
)
BEGIN
    DECLARE v_id INT;
    DECLARE v_now DATETIME;
    DECLARE v_role VARCHAR(10);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    CALL lock_clock(v_now);
    CALL require_actor(p_token, 'SYSADMIN', v_id);
    SELECT role INTO v_role FROM account WHERE account_id = p_target;
    IF v_role IS NULL OR v_role = 'SYSADMIN' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '只能维护借用人和设备管理员账户';
    END IF;
    IF p_action = 'DELETE' THEN
        IF EXISTS (SELECT 1 FROM loan WHERE borrower_id = p_target OR returned_by = p_target) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '有借还历史的账户不可删除，可以停用';
        END IF;
        DELETE FROM account WHERE account_id = p_target;
    ELSEIF p_action = 'EDIT' THEN
        CALL check_contact(p_phone, p_email);
        IF COALESCE(TRIM(p_name), '') = '' OR p_enabled IS NULL OR p_enabled NOT IN (0, 1) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '请填写姓名和账户状态';
        END IF;
        IF v_role = 'BORROWER' AND
            (COALESCE(TRIM(p_campus), '') = '' OR COALESCE(TRIM(p_affiliation), '') = '') THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '请填写学号或工号及所属单位';
        END IF;
        UPDATE account SET full_name = p_name, phone = p_phone, email = p_email, enabled = p_enabled,
               campus_no = IF(v_role = 'BORROWER', p_campus, campus_no),
               affiliation = IF(v_role = 'BORROWER', p_affiliation, affiliation)
        WHERE account_id = p_target;
        IF p_enabled = 0 THEN
            DELETE FROM app_session WHERE account_id = p_target;
        END IF;
    ELSE
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '未知账户维护操作';
    END IF;
    COMMIT;
END//

CREATE PROCEDURE sp_catalog(
    IN p_token CHAR(64), IN p_kind VARCHAR(12), IN p_action VARCHAR(8),
    IN p_id INT, IN p_name VARCHAR(80)
)
BEGIN
    DECLARE v_actor INT;
    DECLARE v_now DATETIME;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    CALL lock_clock(v_now);
    CALL require_actor(p_token, 'SYSADMIN', v_actor);
    IF p_kind IS NULL OR p_kind NOT IN ('UNIT','CATEGORY')
       OR p_action IS NULL OR p_action NOT IN ('ADD','EDIT','DELETE') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '未知目录维护操作';
    END IF;
    IF p_action <> 'DELETE' AND COALESCE(TRIM(p_name), '') = '' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '请输入名称';
    END IF;
    IF p_action IN ('EDIT','DELETE') THEN
        IF p_kind = 'UNIT' AND NOT EXISTS (SELECT 1 FROM management_unit WHERE unit_id = p_id) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '管理单位不存在，请刷新后重试';
        ELSEIF p_kind = 'CATEGORY' AND NOT EXISTS (SELECT 1 FROM equipment_category WHERE category_id = p_id) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '设备类别不存在，请刷新后重试';
        END IF;
    END IF;
    IF p_kind = 'UNIT' THEN
        CASE p_action
            WHEN 'ADD' THEN INSERT INTO management_unit (name) VALUES (p_name);
            WHEN 'EDIT' THEN UPDATE management_unit SET name = p_name WHERE unit_id = p_id;
            WHEN 'DELETE' THEN DELETE FROM management_unit WHERE unit_id = p_id;
        END CASE;
    ELSE
        CASE p_action
            WHEN 'ADD' THEN INSERT INTO equipment_category (name) VALUES (p_name);
            WHEN 'EDIT' THEN UPDATE equipment_category SET name = p_name WHERE category_id = p_id;
            WHEN 'DELETE' THEN DELETE FROM equipment_category WHERE category_id = p_id;
        END CASE;
    END IF;
    COMMIT;
END//

CREATE PROCEDURE sp_log_snapshot()
BEGIN
    SELECT event_id, operated_at, login_name, operation FROM operation_event ORDER BY event_id;
END//

CREATE PROCEDURE sp_log_version()
BEGIN
    SELECT COALESCE(MAX(event_id), 0) AS version FROM operation_event;
END//

DELIMITER ;
