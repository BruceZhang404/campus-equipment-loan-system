-- 本文件用于全新安装或重置课程演示库。
DROP DATABASE IF EXISTS campus_equipment;
CREATE DATABASE campus_equipment CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE campus_equipment;

CREATE TABLE management_unit (
    unit_id INT AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(80) NOT NULL UNIQUE
) ENGINE=InnoDB;

CREATE TABLE equipment_category (
    category_id INT AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(60) NOT NULL UNIQUE
) ENGINE=InnoDB;

CREATE TABLE account (
    account_id INT AUTO_INCREMENT PRIMARY KEY,
    login_name VARCHAR(30) CHARACTER SET ascii COLLATE ascii_bin NOT NULL UNIQUE,
    role ENUM('BORROWER','MANAGER','SYSADMIN') NOT NULL,
    campus_no VARCHAR(30) UNIQUE,
    full_name VARCHAR(40) NOT NULL,
    affiliation VARCHAR(80),
    unit_id INT,
    phone VARCHAR(30) NOT NULL,
    email VARCHAR(120) NOT NULL,
    pwd_salt CHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    pwd_hash CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    enabled TINYINT NOT NULL DEFAULT 1,
    FOREIGN KEY (unit_id) REFERENCES management_unit(unit_id)
) ENGINE=InnoDB;

CREATE TABLE equipment (
    equipment_id VARCHAR(20) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
    name VARCHAR(80) NOT NULL,
    model VARCHAR(60) NOT NULL,
    category_id INT NOT NULL,
    unit_id INT NOT NULL,
    location VARCHAR(100) NOT NULL,
    purchased_on DATE NOT NULL,
    maintenance ENUM('NORMAL','REPAIR','DISABLED') NOT NULL DEFAULT 'NORMAL',
    FOREIGN KEY (category_id) REFERENCES equipment_category(category_id),
    FOREIGN KEY (unit_id) REFERENCES management_unit(unit_id),
    INDEX ix_equipment_unit_category (unit_id, category_id)
) ENGINE=InnoDB;

CREATE TABLE loan (
    loan_id BIGINT AUTO_INCREMENT PRIMARY KEY,
    borrower_id INT NOT NULL,
    equipment_id VARCHAR(20) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    borrowed_at DATETIME NOT NULL,
    due_at DATETIME NOT NULL,
    returned_at DATETIME,
    returned_by INT,
    active_equipment VARCHAR(20) CHARACTER SET ascii COLLATE ascii_bin
        GENERATED ALWAYS AS (IF(returned_at IS NULL, equipment_id, NULL)) STORED,
    FOREIGN KEY (borrower_id) REFERENCES account(account_id),
    FOREIGN KEY (equipment_id) REFERENCES equipment(equipment_id),
    FOREIGN KEY (returned_by) REFERENCES account(account_id),
    UNIQUE KEY uq_loan_active_equipment (active_equipment),
    INDEX ix_loan_borrower_out (borrower_id, borrowed_at, loan_id),
    INDEX ix_loan_borrower_return (borrower_id, returned_at),
    INDEX ix_loan_equipment_out (equipment_id, borrowed_at, loan_id),
    INDEX ix_loan_equipment_return (equipment_id, returned_at, borrower_id),
    INDEX ix_loan_return (returned_at, equipment_id)
) ENGINE=InnoDB;

CREATE TABLE return_audit (
    loan_id BIGINT PRIMARY KEY,
    equipment_id VARCHAR(20) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    manager_id INT NOT NULL,
    returned_at DATETIME NOT NULL,
    FOREIGN KEY (loan_id) REFERENCES loan(loan_id),
    FOREIGN KEY (equipment_id) REFERENCES equipment(equipment_id),
    FOREIGN KEY (manager_id) REFERENCES account(account_id)
) ENGINE=InnoDB;

CREATE TABLE demo_clock (
    clock_id TINYINT PRIMARY KEY,
    now_at DATETIME NOT NULL
) ENGINE=InnoDB;

CREATE TABLE app_session (
    token_hash CHAR(64) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
    account_id INT NOT NULL,
    expires_at DATETIME NOT NULL,
    FOREIGN KEY (account_id) REFERENCES account(account_id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- 事务内写入操作事件，日志发布进程在事务提交后读取。
CREATE TABLE operation_event (
    event_id BIGINT AUTO_INCREMENT PRIMARY KEY,
    operated_at DATETIME NOT NULL,
    login_name VARCHAR(30) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    operation ENUM('BORROW','RETURN','LOGIN') NOT NULL,
    loan_id BIGINT,
    FOREIGN KEY (loan_id) REFERENCES loan(loan_id),
    UNIQUE KEY uq_event_loan_operation (loan_id, operation)
) ENGINE=InnoDB;

INSERT INTO demo_clock VALUES (1, '2026-12-21 12:00:00');

CREATE VIEW v_account AS
SELECT a.account_id, a.login_name, a.role, a.campus_no, a.full_name,
       COALESCE(u.name, a.affiliation) AS affiliation,
       a.unit_id, a.phone, a.email, a.enabled
FROM account a LEFT JOIN management_unit u ON u.unit_id = a.unit_id;

CREATE VIEW v_equipment AS
SELECT e.equipment_id, e.name, e.model, e.category_id, c.name AS category,
       e.unit_id, u.name AS unit, e.location, e.purchased_on, e.maintenance,
       CASE WHEN e.maintenance <> 'NORMAL' THEN e.maintenance
            WHEN l.loan_id IS NOT NULL THEN 'ON_LOAN' ELSE 'AVAILABLE' END AS availability
FROM equipment e JOIN equipment_category c USING (category_id)
JOIN management_unit u USING (unit_id)
LEFT JOIN loan l ON l.active_equipment = e.equipment_id;

CREATE VIEW v_loan AS
SELECT l.loan_id, l.borrower_id, b.full_name AS borrower, b.login_name,
       e.equipment_id, e.name AS equipment, e.unit_id, u.name AS unit,
       l.borrowed_at, l.due_at, l.returned_at, l.returned_by, m.full_name AS manager,
       CASE WHEN l.returned_at > l.due_at THEN 'RETURNED_LATE'
            WHEN l.returned_at IS NOT NULL THEN 'RETURNED'
            WHEN clk.now_at > l.due_at THEN 'OVERDUE'
            ELSE 'OPEN' END AS loan_status
FROM loan l JOIN account b ON b.account_id = l.borrower_id
JOIN equipment e ON e.equipment_id = l.equipment_id
JOIN management_unit u ON u.unit_id = e.unit_id
LEFT JOIN account m ON m.account_id = l.returned_by
JOIN demo_clock clk ON clk.clock_id = 1;
