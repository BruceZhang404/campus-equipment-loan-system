-- 客户端与发布进程使用独立的本机 TCP 账户。
-- 重置会重建这两个课程专用账户，使旧授权不会残留。
DROP USER IF EXISTS 'campus_app'@'127.0.0.1';
DROP USER IF EXISTS 'campus_log'@'127.0.0.1';
CREATE USER 'campus_app'@'127.0.0.1' IDENTIFIED BY 'CampusApp_2026!';
CREATE USER 'campus_log'@'127.0.0.1' IDENTIFIED BY 'CampusLog_2026!';

GRANT EXECUTE ON PROCEDURE campus_equipment.sp_salt TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_login TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_logout TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_register TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_profile TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_save_profile TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_clock TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_lists TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_inventory TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_records TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_borrow TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_return TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_save_equipment TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_summary TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_accounts TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_create_manager TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_manage_account TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_catalog TO 'campus_app'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_report TO 'campus_app'@'127.0.0.1';

GRANT EXECUTE ON PROCEDURE campus_equipment.sp_log_snapshot TO 'campus_log'@'127.0.0.1';
GRANT EXECUTE ON PROCEDURE campus_equipment.sp_log_version TO 'campus_log'@'127.0.0.1';
