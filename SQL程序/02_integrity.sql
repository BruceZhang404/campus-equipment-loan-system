USE campus_equipment;
DELIMITER //

CREATE TRIGGER clock_forward_only BEFORE UPDATE ON demo_clock
FOR EACH ROW
BEGIN
    IF NEW.clock_id <> OLD.clock_id OR NEW.now_at < OLD.now_at THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '模拟时间只可向前调整';
    END IF;
END//

CREATE TRIGGER equipment_guard BEFORE UPDATE ON equipment
FOR EACH ROW
BEGIN
    IF NEW.maintenance <> 'NORMAL' AND EXISTS (
        SELECT 1 FROM loan WHERE active_equipment = OLD.equipment_id
    ) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '设备尚未归还，不能维修或停用';
    END IF;
    IF (NEW.unit_id <> OLD.unit_id OR NEW.category_id <> OLD.category_id)
        AND EXISTS (SELECT 1 FROM loan WHERE equipment_id = OLD.equipment_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '有借还历史的设备不能变更类别或管理单位';
    END IF;
END//

CREATE TRIGGER loan_before_insert BEFORE INSERT ON loan
FOR EACH ROW
BEGIN
    IF NOT EXISTS (SELECT 1 FROM equipment
                   WHERE equipment_id = NEW.equipment_id AND maintenance = 'NORMAL') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '设备不存在或维护状态不允许借出';
    END IF;
    IF NEW.returned_at IS NOT NULL OR NEW.returned_by IS NOT NULL
       OR NEW.due_at <> NEW.borrowed_at + INTERVAL 48 HOUR
       OR NEW.borrowed_at <> (SELECT now_at FROM demo_clock WHERE clock_id = 1) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '新增借用记录的时间或归还字段不合法';
    END IF;
END//

CREATE TRIGGER loan_before_update BEFORE UPDATE ON loan
FOR EACH ROW
BEGIN
    IF OLD.returned_at IS NOT NULL OR OLD.returned_by IS NOT NULL
       OR NEW.returned_at IS NULL OR NEW.returned_by IS NULL
       OR NEW.loan_id <> OLD.loan_id OR NEW.borrower_id <> OLD.borrower_id
       OR NEW.equipment_id <> OLD.equipment_id OR NEW.borrowed_at <> OLD.borrowed_at
       OR NEW.due_at <> OLD.due_at THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '借用记录只可补录一次归还信息';
    END IF;
    IF NEW.returned_at < OLD.borrowed_at
       OR NEW.returned_at <> (SELECT now_at FROM demo_clock WHERE clock_id = 1)
       OR NOT EXISTS (
           SELECT 1 FROM account a JOIN equipment e ON a.unit_id = e.unit_id
           WHERE a.account_id = NEW.returned_by AND a.role = 'MANAGER'
             AND a.enabled = 1 AND e.equipment_id = NEW.equipment_id
       ) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '归还时间或办理管理员不合法';
    END IF;
END//

CREATE TRIGGER loan_audit AFTER UPDATE ON loan
FOR EACH ROW
BEGIN
    IF OLD.returned_at IS NULL AND NEW.returned_at IS NOT NULL THEN
        INSERT INTO return_audit (loan_id, equipment_id, manager_id, returned_at)
        VALUES (NEW.loan_id, NEW.equipment_id, NEW.returned_by, NEW.returned_at);
    END IF;
END//

CREATE TRIGGER loan_no_delete BEFORE DELETE ON loan
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '借还历史不能删除';
END//

DELIMITER ;
