import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.ResultSetMetaData;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

final class Database {
    static final int SESSION_EXPIRED = 45001;

    record Data(List<String> headers, List<List<String>> rows) {
        List<String> first() throws SQLException {
            if (rows.isEmpty()) {
                throw new SQLException("数据库未返回所需数据");
            }
            return rows.get(0);
        }
    }

    private final String user;
    private final String password;

    Database(boolean publisher) {
        user = publisher ? "campus_log" : "campus_app";
        password = publisher ? setting("CAMPUS_LOG_PASSWORD", "CampusLog_2026!")
                             : setting("CAMPUS_APP_PASSWORD", "CampusApp_2026!");
    }

    static String setting(String name, String fallback) {
        return System.getenv().getOrDefault(name, fallback);
    }

    Connection connect() throws SQLException {
        String port = setting("CAMPUS_DB_PORT", "3306");
        String url = "jdbc:mysql://127.0.0.1:" + port
                + "/campus_equipment?characterEncoding=UTF-8&sslMode=DISABLED"
                + "&allowPublicKeyRetrieval=true&connectTimeout=4000&socketTimeout=15000";
        return DriverManager.getConnection(url, user, password);
    }

    Data call(String name, Object... args) throws SQLException {
        try (Connection connection = connect()) {
            return call(connection, name, args);
        }
    }

    Data call(Connection connection, String name, Object... args) throws SQLException {
        String command = "CALL " + name + "(" + String.join(",", Collections.nCopies(args.length, "?")) + ")";
        try (PreparedStatement statement = connection.prepareStatement(command)) {
            for (int i = 0; i < args.length; i++) {
                statement.setObject(i + 1, args[i]);
            }
            if (!statement.execute()) {
                return new Data(List.of(), List.of());
            }
            try (ResultSet set = statement.getResultSet()) {
                ResultSetMetaData metadata = set.getMetaData();
                List<String> headers = new ArrayList<>();
                for (int i = 1; i <= metadata.getColumnCount(); i++) {
                    headers.add(metadata.getColumnLabel(i));
                }
                List<List<String>> rows = new ArrayList<>();
                while (set.next()) {
                    List<String> row = new ArrayList<>();
                    for (int i = 1; i <= metadata.getColumnCount(); i++) {
                        row.add(set.getString(i));
                    }
                    rows.add(row);
                }
                return new Data(headers, rows);
            }
        }
    }

    static String errorMessage(SQLException error) {
        if (error.getErrorCode() == SESSION_EXPIRED) {
            return "登录已失效，请重新登录";
        }
        if (error.getErrorCode() == 1045) {
            return "数据库账号或密码不正确，请检查运行账号配置";
        }
        if (error.getSQLState() != null && error.getSQLState().startsWith("08")) {
            return "无法连接数据库，请确认 MySQL 已启动并检查端口配置";
        }
        return switch (error.getErrorCode()) {
            case 1062 -> "编号、登录名或名称已存在";
            case 1451 -> "仍有设备、账户或借还记录引用此项，无法删除";
            case 1452 -> "所选类别或管理单位不存在，请刷新后重试";
            case 1406 -> "输入过长，请缩短后重试";
            case 1292, 1525 -> "日期格式不正确，请使用 YYYY-MM-DD";
            default -> error.getMessage();
        };
    }

    static boolean isSessionExpired(SQLException error) {
        return error.getErrorCode() == SESSION_EXPIRED;
    }
}
