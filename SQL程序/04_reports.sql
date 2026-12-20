USE campus_equipment;

-- Q4–Q7 按初始字典的稳定编号定位口径：单位 1=图书馆、2=信息技术服务中心、3=学生实践中心；
-- 类别 1–4=相机、投影仪、笔记本电脑、录音设备。系统管理员修改显示名称不影响报表口径。

CREATE VIEW v_library_usage AS
SELECT e.equipment_id, e.name, c.name AS category,
       COUNT(l.loan_id) AS borrow_count,
       COALESCE(SUM(TIMESTAMPDIFF(SECOND, l.borrowed_at, COALESCE(l.returned_at, clk.now_at))), 0) AS total_seconds
FROM equipment e JOIN equipment_category c USING (category_id)
JOIN management_unit u USING (unit_id)
JOIN demo_clock clk ON clk.clock_id = 1
LEFT JOIN loan l ON l.equipment_id = e.equipment_id AND l.borrowed_at <= clk.now_at
WHERE u.unit_id = 1
GROUP BY e.equipment_id, e.name, c.name;

CREATE VIEW v_practice_overdue AS
SELECT l.equipment_id, e.name, l.due_at,
       TIMESTAMPDIFF(SECOND, l.due_at, clk.now_at) AS overdue_seconds
FROM loan l JOIN equipment e ON e.equipment_id = l.active_equipment
JOIN management_unit u USING (unit_id)
JOIN demo_clock clk ON clk.clock_id = 1
WHERE u.unit_id = 3 AND l.due_at < clk.now_at;

DELIMITER //

CREATE PROCEDURE sp_report(IN p_token CHAR(64), IN p_query INT)
BEGIN
    DECLARE v_actor INT;
    DECLARE v_now DATETIME;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION WITH CONSISTENT SNAPSHOT;
    CALL require_actor(p_token, 'SYSADMIN', v_actor);
    SELECT now_at INTO v_now FROM demo_clock WHERE clock_id = 1;
    CASE p_query
        WHEN 1 THEN
            SELECT b.account_id AS '人员编号', b.full_name AS '姓名',
                   COALESCE(t.n, 0) AS '借用次数',
                   l.equipment_id AS '最近设备编号', e.name AS '最近设备名称',
                   l.borrowed_at AS '最近借出时间'
            FROM account b
            LEFT JOIN (
                SELECT borrower_id, COUNT(*) AS n
                FROM loan WHERE borrowed_at < '2026-12-21' GROUP BY borrower_id
            ) t ON t.borrower_id = b.account_id
            LEFT JOIN loan l ON l.loan_id = (
                SELECT l2.loan_id FROM loan l2
                WHERE l2.borrower_id = b.account_id AND l2.borrowed_at < '2026-12-21'
                ORDER BY l2.borrowed_at DESC, l2.loan_id DESC LIMIT 1
            )
            LEFT JOIN equipment e ON e.equipment_id = l.equipment_id
            WHERE b.role = 'BORROWER' AND b.full_name LIKE '王_明%'
            ORDER BY b.account_id;

        WHEN 2 THEN
            SELECT b.account_id AS '人员编号', b.full_name AS '姓名',
                   CONCAT(ROUND(t.avg_seconds / 3600, 1), 'h') AS '个人平均时长',
                   CONCAT(ROUND(g.avg_seconds / 3600, 1), 'h') AS '总体平均时长'
            FROM account b JOIN (
                SELECT borrower_id, AVG(TIMESTAMPDIFF(SECOND, borrowed_at, returned_at)) AS avg_seconds
                FROM loan WHERE returned_at IS NOT NULL GROUP BY borrower_id
            ) t ON t.borrower_id = b.account_id
            CROSS JOIN (
                SELECT AVG(TIMESTAMPDIFF(SECOND, borrowed_at, returned_at)) AS avg_seconds
                FROM loan WHERE returned_at IS NOT NULL
            ) g
            WHERE t.avg_seconds < g.avg_seconds
            ORDER BY t.avg_seconds DESC, b.account_id;

        WHEN 3 THEN
            SELECT b.account_id AS '人员编号', b.full_name AS '姓名', b.phone AS '电话',
                   COUNT(*) AS '借用次数',
                   CONCAT(ROUND(SUM(TIMESTAMPDIFF(SECOND, l.borrowed_at,
                          COALESCE(l.returned_at, v_now))) / 3600, 1), 'h') AS '借用总时长'
            FROM loan l JOIN account b ON b.account_id = l.borrower_id
            WHERE l.borrowed_at >= '2026-12-15' AND l.borrowed_at < '2026-12-21'
            GROUP BY b.account_id, b.full_name, b.phone, b.login_name
            ORDER BY SUM(TIMESTAMPDIFF(SECOND, l.borrowed_at, COALESCE(l.returned_at, v_now))) DESC,
                     b.login_name ASC
            LIMIT 10;

        WHEN 4 THEN
            SELECT equipment_id AS '设备编号', name AS '名称', category AS '类别',
                   borrow_count AS '借用次数',
                   CONCAT(ROUND(total_seconds / 3600, 1), 'h') AS '借用总时长'
            FROM v_library_usage
            WHERE borrow_count = (SELECT MAX(borrow_count) FROM v_library_usage)
            ORDER BY equipment_id;

        WHEN 5 THEN
            SELECT p.equipment_id AS '设备编号', p.name AS '名称', p.due_at AS '当前应还时间',
                   CONCAT(ROUND(p.overdue_seconds / 3600, 1), 'h') AS '当前逾期时长',
                   l.loan_id AS '借用编号', l.borrower_id AS '人员编号', l.borrower AS '借用人',
                   l.borrowed_at AS '借出时间', l.due_at AS '应还时间',
                   l.returned_at AS '归还时间', l.returned_by AS '管理员编号', l.manager AS '办理人'
            FROM v_practice_overdue p JOIN v_loan l USING (equipment_id)
            WHERE p.overdue_seconds = (SELECT MAX(overdue_seconds) FROM v_practice_overdue)
            ORDER BY p.equipment_id, l.loan_id;

        WHEN 6 THEN
            SELECT b.account_id AS '人员编号', b.full_name AS '姓名', b.affiliation AS '所属单位',
                   COALESCE(n.n, 0) AS '信息技术服务中心归还次数',
                   r.loan_id AS '归还记录编号', er.name AS '归还设备',
                   r.returned_at AS '实际归还时间', m.full_name AS '办理人'
            FROM (
                SELECT l.borrower_id FROM loan l JOIN equipment e USING (equipment_id)
                JOIN equipment_category c USING (category_id)
                WHERE c.category_id IN (1, 2, 3, 4)
                GROUP BY l.borrower_id HAVING COUNT(DISTINCT c.category_id) = 4
            ) q
            JOIN account b ON b.account_id = q.borrower_id
            LEFT JOIN (
                SELECT t.borrower_id, COUNT(*) AS n
                FROM management_unit u JOIN equipment e USING (unit_id)
                JOIN loan t USING (equipment_id)
                WHERE u.unit_id = 2 AND t.returned_at IS NOT NULL
                GROUP BY t.borrower_id
            ) n ON n.borrower_id = q.borrower_id
            LEFT JOIN (
                loan r JOIN equipment er ON er.equipment_id = r.equipment_id
                JOIN management_unit ur ON ur.unit_id = er.unit_id
                JOIN account m ON m.account_id = r.returned_by
            ) ON r.borrower_id = q.borrower_id
               AND ur.unit_id = 2 AND r.returned_at IS NOT NULL
            ORDER BY b.account_id, r.loan_id;

        WHEN 7 THEN
            SELECT late.day_at AS '日期', b.account_id AS '人员编号',
                   b.full_name AS '姓名', b.affiliation AS '所属单位'
            FROM (
                SELECT DATE(l.returned_at) AS day_at, l.borrower_id,
                       SUM(TIMESTAMPDIFF(SECOND, l.due_at, l.returned_at)) AS late_seconds
                FROM loan l JOIN equipment e USING (equipment_id)
                JOIN management_unit u USING (unit_id)
                WHERE u.unit_id = 3 AND l.returned_at > l.due_at
                  AND l.returned_at >= '2026-01-01' AND l.returned_at < '2027-01-01'
                GROUP BY DATE(l.returned_at), l.borrower_id
            ) late
            JOIN (
                SELECT DATE(l.borrowed_at) AS day_at,
                       AVG(TIMESTAMPDIFF(SECOND, l.borrowed_at, COALESCE(l.returned_at, v_now))) AS avg_seconds
                FROM loan l JOIN equipment e USING (equipment_id)
                JOIN management_unit u USING (unit_id)
                WHERE u.unit_id = 3
                  AND l.borrowed_at >= '2026-01-01' AND l.borrowed_at < '2027-01-01'
                GROUP BY DATE(l.borrowed_at)
            ) daily ON daily.day_at = late.day_at
            JOIN account b ON b.account_id = late.borrower_id
            WHERE late.late_seconds > daily.avg_seconds
            ORDER BY late.day_at, b.account_id;
        ELSE
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '查询编号须在 1 到 7 之间';
    END CASE;
    COMMIT;
END//

DELIMITER ;
