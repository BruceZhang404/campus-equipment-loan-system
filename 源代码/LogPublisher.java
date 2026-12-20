import java.io.BufferedWriter;
import java.io.IOException;
import java.nio.channels.FileChannel;
import java.nio.channels.FileLock;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;
import java.sql.Connection;
import java.sql.SQLException;
import java.util.List;

public final class LogPublisher {
    static Path output() {
        return Path.of(Database.setting("CAMPUS_LOG_PATH", "运行数据/操作.log")).toAbsolutePath().normalize();
    }

    private static String publish(Database database, Connection connection, Path path)
            throws IOException, SQLException {
        Database.Data data = database.call(connection, "sp_log_snapshot");
        Path pending = Files.createTempFile(path.getParent(), "campus-", ".log");
        try {
            String version = "0";
            try (BufferedWriter writer = Files.newBufferedWriter(pending, StandardCharsets.UTF_8)) {
                for (List<String> row : data.rows()) {
                    writer.write(row.get(1) + " " + row.get(2) + " " + row.get(3));
                    writer.write('\n');
                    version = row.get(0);
                }
            }
            Files.move(pending, path, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
            return version;
        } finally {
            Files.deleteIfExists(pending);
        }
    }

    public static void main(String[] args) throws Exception {
        boolean once = args.length == 1 && args[0].equals("--once");
        if (args.length != 0 && !once) {
            throw new IllegalArgumentException("用法：LogPublisher [--once]");
        }
        Path path = output();
        Files.createDirectories(path.getParent());
        Path control = path.resolveSibling(path.getFileName() + ".lock");
        try (FileChannel channel = FileChannel.open(control, StandardOpenOption.CREATE, StandardOpenOption.WRITE);
             FileLock lock = channel.tryLock()) {
            if (lock == null) {
                throw new IOException("此日志已有发布进程：" + path);
            }
            Database database = new Database(true);
            String published = null;
            boolean ready = false;
            while (true) {
                try (Connection connection = database.connect()) {
                    String latest = database.call(connection, "sp_log_version").first().get(0);
                    if (!latest.equals(published) || !Files.isRegularFile(path)) {
                        published = publish(database, connection, path);
                    }
                    if (!ready) {
                        System.out.println("日志已发布：" + path);
                        ready = true;
                    }
                } catch (SQLException | IOException ex) {
                    if (once) {
                        throw ex;
                    }
                    if (ready || published == null) {
                        System.err.println("日志发布暂时失败：" + ex.getMessage());
                    }
                    ready = false;
                }
                if (once) {
                    return;
                }
                Thread.sleep(1000);
            }
        }
    }
}
