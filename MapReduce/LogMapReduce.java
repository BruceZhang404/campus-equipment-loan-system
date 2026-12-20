import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.io.PrintWriter;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Stream;

public final class LogMapReduce {
    static final LocalDate START = LocalDate.of(2026, 12, 14);
    static final LocalDate END = LocalDate.of(2026, 12, 20);

    record Key(String login, String action) {
        String fields() {
            return (login.isEmpty() ? "TOTAL\t-" : "USER\t" + login) + "\t" + action;
        }
    }
    record Ranking(String login, long borrow, long returned) {
        long total() { return borrow + returned; }
    }
    record Report(long borrow, long returned, List<Ranking> top) {}

    private static List<Key> map(String line) {
        String[] fields = line.strip().split("\\s+");
        if (fields.length != 4 || !fields[1].matches("[0-9]{2}:[0-9]{2}:[0-9]{2}")) {
            return List.of();
        }
        if (!fields[3].equals("BORROW") && !fields[3].equals("RETURN")) {
            return List.of();
        }
        try {
            LocalDate date = LocalDate.parse(fields[0]);
            LocalTime.parse(fields[1]);
            if (date.isBefore(START) || date.isAfter(END)) {
                return List.of();
            }
        } catch (DateTimeParseException ex) {
            return List.of();
        }
        return List.of(new Key("", fields[3]), new Key(fields[2], fields[3]));
    }

    private static Report summarize(Map<Key, Long> reduced) {
        Map<String, long[]> byUser = new HashMap<>();
        for (var entry : reduced.entrySet()) {
            Key key = entry.getKey();
            if (!key.login().isEmpty()) {
                long[] counts = byUser.computeIfAbsent(key.login(), login -> new long[2]);
                counts[key.action().equals("BORROW") ? 0 : 1] = entry.getValue();
            }
        }
        List<Ranking> top = new ArrayList<>();
        byUser.forEach((login, c) -> top.add(new Ranking(login, c[0], c[1])));
        top.sort(Comparator.comparingLong(Ranking::total).reversed().thenComparing(Ranking::login));
        return new Report(reduced.getOrDefault(new Key("", "BORROW"), 0L),
                          reduced.getOrDefault(new Key("", "RETURN"), 0L),
                          List.copyOf(top.subList(0, Math.min(top.size(), 10))));
    }

    static Report analyze(Path path) throws Exception {
        try (Stream<String> lines = Files.lines(path, StandardCharsets.UTF_8)) {
            // 各分片先并行映射并局部计数；合并时按键归组，对各组求和。
            Map<Key, Long> totals = lines.parallel().flatMap(line -> map(line).stream())
                .collect(HashMap::new,
                         (counts, key) -> counts.merge(key, 1L, Long::sum),
                         (left, right) -> right.forEach((k, n) -> left.merge(k, n, Long::sum)));
            return summarize(totals);
        }
    }

    private static void write(Report report, PrintWriter out) {
        out.println("日期范围\t" + START + " 至 " + END);
        out.println("操作\t总次数");
        out.println("BORROW\t" + report.borrow());
        out.println("RETURN\t" + report.returned());
        out.println();
        out.println("排名\t登录名\t借用\t归还\t合计");
        int rank = 1;
        for (Ranking row : report.top()) {
            out.printf("%d\t%s\t%d\t%d\t%d%n", rank++, row.login(), row.borrow(), row.returned(), row.total());
        }
        out.flush();
    }

    private static void reduce(BufferedReader in, PrintWriter out) throws Exception {
        Map<Key, Long> grouped = new HashMap<>();
        Key previous = null;
        long total = 0;
        String line;
        while ((line = in.readLine()) != null) {
            String[] f = line.split("\t", -1);
            if (f.length != 4 || !(f[0].equals("TOTAL") || f[0].equals("USER"))) {
                throw new IllegalArgumentException("中间记录格式错误：" + line);
            }
            Key next = new Key(f[0].equals("TOTAL") ? "" : f[1], f[2]);
            if (previous != null && !previous.equals(next)) {
                grouped.put(previous, total);
                total = 0;
            }
            total += Long.parseLong(f[3]);
            previous = next;
        }
        if (previous != null) {
            grouped.put(previous, total);
        }
        write(summarize(grouped), out);
    }

    public static void main(String[] args) throws Exception {
        if (args.length < 1 || args.length > 2) {
            throw new IllegalArgumentException("用法：LogMapReduce map 日志 | reduce | report 日志");
        }
        PrintWriter out = new PrintWriter(System.out, false, StandardCharsets.UTF_8);
        if (args.length == 2 && args[0].equals("map")) {
            try (Stream<String> lines = Files.lines(Path.of(args[1]), StandardCharsets.UTF_8)) {
                lines.forEach(line -> map(line).forEach(key -> out.println(key.fields() + "\t1")));
            }
            out.flush();
        } else if (args.length == 1 && args[0].equals("reduce")) {
            try (BufferedReader in = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8))) {
                reduce(in, out);
            }
        } else if (args.length == 2 && args[0].equals("report")) {
            write(analyze(Path.of(args[1])), out);
        } else {
            throw new IllegalArgumentException("用法：LogMapReduce map 日志 | reduce | report 日志");
        }
    }
}
