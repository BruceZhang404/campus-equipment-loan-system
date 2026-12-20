import java.awt.BorderLayout;
import java.awt.CardLayout;
import java.awt.Color;
import java.awt.Component;
import java.awt.Dimension;
import java.awt.FlowLayout;
import java.awt.Font;
import java.awt.GridBagConstraints;
import java.awt.GridBagLayout;
import java.awt.Insets;
import java.awt.event.WindowAdapter;
import java.awt.event.WindowEvent;
import java.nio.file.Files;
import java.sql.Date;
import java.sql.SQLException;
import java.time.LocalDate;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutionException;
import java.util.function.Consumer;
import javax.swing.BorderFactory;
import javax.swing.JButton;
import javax.swing.JComboBox;
import javax.swing.JComponent;
import javax.swing.JFrame;
import javax.swing.JLabel;
import javax.swing.JOptionPane;
import javax.swing.JPanel;
import javax.swing.JPasswordField;
import javax.swing.JScrollPane;
import javax.swing.JTabbedPane;
import javax.swing.JTable;
import javax.swing.JTextField;
import javax.swing.ListSelectionModel;
import javax.swing.SwingUtilities;
import javax.swing.SwingWorker;
import javax.swing.UIManager;
import javax.swing.border.EmptyBorder;
import javax.swing.table.DefaultTableCellRenderer;
import javax.swing.table.DefaultTableModel;

public final class CampusApp extends JFrame {
    private static final String TITLE = "校园共享设备借还管理";
    private static final Color INK = new Color(29, 47, 67);
    private static final Color MUTED = new Color(79, 101, 123);
    private static final Color BRAND = new Color(25, 76, 112);
    private static final Color BACKGROUND = new Color(242, 246, 249);
    private static final Color GRID = new Color(224, 231, 236);
    private static final Role[] ROLES = {
        new Role("BORROWER", "借用人"), new Role("MANAGER", "设备管理员"), new Role("SYSADMIN", "系统管理员")
    };
    private static final String[] STATES = {"NORMAL", "REPAIR", "DISABLED"};
    private static final String[] STATE_LABELS = {"正常", "维修", "停用"};
    private static final String[] REPORTS = {
        "Q1  姓名筛选与最近借用", "Q2  低于总体平均时长", "Q3  借用总时长前十",
        "Q4  图书馆借用次数最多", "Q5  学生实践中心最长逾期",
        "Q6  借过四类设备的借用人", "Q7  单日逾期归还时长比较"
    };

    private record Role(String code, String label) {
        @Override public String toString() { return label; }
    }
    private record Option(Integer id, String name) {
        @Override public String toString() { return name; }
    }
    private record Session(String token, Role role, List<String> profile,
                           List<Option> units, List<Option> categories) {}
    private record Snapshot(Database.Data data, String clock) {}

    private final Database database = new Database(false);
    private final CardLayout cards = new CardLayout();
    private final JPanel root = new JPanel(cards);
    private final JTextField loginName = new JTextField(22);
    private final JPasswordField loginPassword = new JPasswordField(22);
    private final JComboBox<Role> loginRole = new JComboBox<>(ROLES);
    private final JLabel loginStatus = new JLabel(" ");
    private final JLabel status = new JLabel(" ");
    private final JLabel clock = new JLabel(" ");
    private final List<Runnable> refreshers = new ArrayList<>();
    private JPanel home;
    private JTabbedPane tabs;
    private Session session;
    private List<Option> units = List.of();
    private List<Option> categories = List.of();
    private boolean busy;

    private CampusApp() {
        super(TITLE);
        setContentPane(root);
        root.add(loginPage(), "login");
        setSize(1160, 720);
        setMinimumSize(new Dimension(875, 600));
        setLocationRelativeTo(null);
        setDefaultCloseOperation(DO_NOTHING_ON_CLOSE);
        addWindowListener(new WindowAdapter() {
            @Override public void windowClosing(WindowEvent event) {
                if (session != null) {
                    String token = session.token();
                    Thread logout = new Thread(() -> {
                        try { database.call("sp_logout", token); }
                        catch (SQLException ignored) { }
                    });
                    logout.start();
                }
                dispose();
            }
        });
    }

    private JPanel loginPage() {
        JPanel page = new JPanel(new GridBagLayout());
        page.setBackground(BACKGROUND);
        JPanel card = new JPanel(new BorderLayout(0, 22));
        card.setBackground(Color.WHITE);
        card.setBorder(BorderFactory.createCompoundBorder(BorderFactory.createLineBorder(GRID),
                                                          new EmptyBorder(28, 30, 20, 30)));
        JLabel title = new JLabel(TITLE);
        title.setFont(title.getFont().deriveFont(Font.BOLD, 26));
        title.setForeground(INK);
        card.add(title, BorderLayout.NORTH);
        Form form = new Form();
        form.row("登录名", loginName);
        form.row("密码", loginPassword);
        form.row("角色", loginRole);
        card.add(form, BorderLayout.CENTER);
        JButton enter = button("登录", this::login);
        JPanel bottom = new JPanel(new BorderLayout());
        bottom.setOpaque(false);
        bottom.add(bar(enter, button("借用人注册", this::register)), BorderLayout.NORTH);
        bottom.add(loginStatus, BorderLayout.SOUTH);
        card.add(bottom, BorderLayout.SOUTH);
        loginPassword.addActionListener(e -> login());
        page.add(card);
        return page;
    }

    private void login() {
        if (busy) return;
        String login = loginName.getText().strip();
        char[] password = loginPassword.getPassword();
        Role role = (Role) loginRole.getSelectedItem();
        if (login.isEmpty() || password.length == 0) {
            Arrays.fill(password, '\0');
            loginStatus.setText("请输入登录名和密码");
            return;
        }
        loginPassword.setText("");
        perform(() -> {
            String token = Passwords.randomHex(32);
            try {
                String salt = database.call("sp_salt", login).first().get(0);
                List<String> profile = database.call("sp_login", login, Passwords.hash(password, salt),
                                                     role.code(), token).first();
                try {
                    return new Session(token, role, profile, list(token, "UNIT"), list(token, "CATEGORY"));
                } catch (SQLException failure) {
                    try { database.call("sp_logout", token); }
                    catch (SQLException ignored) { }
                    throw failure;
                }
            } finally {
                Arrays.fill(password, '\0');
            }
        }, this::showHome);
    }

    private void register() {
        Form f = new Form();
        JTextField login = f.text("登录名", "");
        JTextField campus = f.text("学号或工号", "");
        JTextField name = f.text("姓名", "");
        JTextField unit = f.text("所属单位", "");
        JTextField phone = f.text("电话", "");
        JTextField email = f.text("电子邮件", "");
        JPasswordField password = f.password("密码");
        if (confirm("借用人注册", f)) {
            String loginValue = value(login);
            String campusValue = value(campus);
            String nameValue = value(name);
            String unitValue = value(unit);
            String phoneValue = value(phone);
            String emailValue = value(email);
            char[] value = password.getPassword();
            perform(() -> {
                try {
                    var credential = Passwords.create(value);
                    return database.call("sp_register", loginValue, credential.salt(), credential.hash(),
                                         campusValue, nameValue, unitValue, phoneValue, emailValue);
                } finally {
                    Arrays.fill(value, '\0');
                }
            }, ignored -> {
                loginName.setText(loginValue);
                loginRole.setSelectedIndex(0);
                setStatus("注册成功，可以登录", false);
            });
        }
        password.setText("");
    }

    private void showHome(Session signedIn) {
        session = signedIn;
        units = signedIn.units();
        categories = signedIn.categories();
        refreshers.clear();
        home = new JPanel(new BorderLayout(0, 12));
        home.setBorder(new EmptyBorder(15, 20, 9, 20));
        home.setBackground(BACKGROUND);

        JPanel heading = new JPanel(new BorderLayout(12, 7));
        heading.setOpaque(false);
        JLabel title = new JLabel(TITLE);
        title.setFont(title.getFont().deriveFont(Font.BOLD, 25));
        title.setForeground(INK);
        heading.add(title, BorderLayout.WEST);
        String identity = session.profile().get(4);
        String detail = identity.equals(session.role().label()) ? session.profile().get(1) : session.role().label();
        JLabel user = new JLabel(identity + "  ·  " + detail);
        user.setForeground(BRAND);
        heading.add(bar(user, button("退出登录", this::logout)), BorderLayout.EAST);
        clock.setForeground(MUTED);
        heading.add(clock, BorderLayout.SOUTH);
        home.add(heading, BorderLayout.NORTH);

        tabs = new JTabbedPane();
        addInventory();
        addRecords();
        if (!hasRole("BORROWER")) {
            addSummary();
        }
        if (hasRole("SYSADMIN")) {
            addAccounts();
            addCatalog("管理单位", "UNIT");
            addCatalog("设备类别", "CATEGORY");
            addReports();
            addMapReduce();
        }
        addProfile();
        tabs.addChangeListener(e -> refresh());
        home.add(tabs, BorderLayout.CENTER);
        status.setBorder(new EmptyBorder(1, 4, 1, 0));
        clock.setText(" ");
        home.add(status, BorderLayout.SOUTH);
        root.add(home, "home");
        cards.show(root, "home");
        setStatus("登录成功", false);
        refresh();
    }

    private void logout() {
        if (session == null) return;
        String token = session.token();
        perform(() -> database.call("sp_logout", token), ignored -> returnToLogin("已退出登录", false));
    }

    private void addTab(String name, JPanel panel, Runnable reload) {
        tabs.addTab(name, panel);
        refreshers.add(reload);
    }

    private void refresh() {
        if (!busy && session != null && tabs.getSelectedIndex() >= 0) {
            refreshers.get(tabs.getSelectedIndex()).run();
        }
    }

    private List<Option> list(String token, String kind) throws SQLException {
        return database.call("sp_lists", token, kind).rows().stream()
                .map(row -> new Option(Integer.valueOf(row.get(0)), row.get(1))).toList();
    }

    private Database.Data call(String name, Object... args) throws SQLException {
        Object[] values = new Object[args.length + 1];
        values[0] = session.token();
        System.arraycopy(args, 0, values, 1, args.length);
        return database.call(name, values);
    }

    private boolean hasRole(String role) {
        return session.role().code().equals(role);
    }

    private void addInventory() {
        Grid table = new Grid();
        JComboBox<Option> unit = options(units, null, true);
        JComboBox<Option> category = options(categories, null, true);
        JTextField name = new JTextField(13);
        Runnable load = () -> {
            syncOptions(unit, units);
            syncOptions(category, categories);
            load(table, 9, "sp_inventory", choice(unit), choice(category), nullable(name));
        };
        JPanel filters = bar(new JLabel("名称"), name, new JLabel("类别"), category,
                             new JLabel("管理单位"), unit, button("查询", load));
        name.addActionListener(e -> load.run());
        JPanel actions = bar();
        if (hasRole("BORROWER")) {
            actions.add(button("借用所选设备", () -> {
                List<String> row = selected(table);
                if (row != null && confirm("确认借用", row.get(0) + "  " + row.get(1))) {
                    perform(() -> call("sp_borrow", row.get(0)).first(), result -> {
                        JOptionPane.showMessageDialog(this, "借用成功。\n借用编号 " + result.get(0)
                                + "\n应还时间 " + result.get(1), "借用成功", JOptionPane.INFORMATION_MESSAGE);
                        load.run();
                    }, load);
                }
            }));
        } else {
            actions.add(button("编辑设备", () -> {
                List<String> row = selected(table);
                if (row != null) editEquipment(row, load);
            }));
            if (hasRole("SYSADMIN")) {
                actions.add(button("新增设备", () -> editEquipment(null, load)));
                actions.add(button("删除设备", () -> {
                    List<String> row = selected(table);
                    if (row != null && confirm("删除设备", "确定删除 " + row.get(0) + "？")) {
                        change("设备已删除", load, "sp_save_equipment",
                               "DELETE", row.get(0), null, null, null, null, null, null, null);
                    }
                }));
            }
        }
        addTab("设备", panel(filters, table, actions), load);
    }

    private void editEquipment(List<String> row, Runnable reload) {
        boolean add = row == null;
        boolean sys = hasRole("SYSADMIN");
        Form form = new Form();
        JTextField id = sys ? form.text("设备编号", add ? "" : row.get(0)) : new JTextField(row.get(0));
        id.setEditable(add);
        JTextField name = form.text("名称", add ? "" : row.get(1));
        JTextField model = sys ? form.text("型号", add ? "" : row.get(2)) : null;
        JComboBox<Option> category = sys ? options(categories, add ? null : Integer.valueOf(row.get(9)), false) : null;
        JComboBox<Option> unit = sys ? options(units, add ? null : Integer.valueOf(row.get(10)), false) : null;
        if (sys) {
            form.row("类别", category);
            form.row("管理单位", unit);
        }
        JTextField location = form.text("存放地点", add ? "" : row.get(5));
        JTextField date = sys ? form.text("购入日期（年-月-日）", add ? "" : row.get(6)) : null;
        JComboBox<String> state = new JComboBox<>(STATE_LABELS);
        if (!add) state.setSelectedIndex(Arrays.asList(STATES).indexOf(row.get(11)));
        form.row("维护状态", state);
        if (confirm(add ? "新增设备" : "编辑设备", form)) {
            try {
                Date purchased = sys ? Date.valueOf(LocalDate.parse(value(date))) : null;
                change("设备已保存", reload, "sp_save_equipment", add ? "ADD" : "EDIT", value(id), value(name),
                       sys ? value(model) : null, sys ? choice(category) : null, sys ? choice(unit) : null,
                       value(location), purchased, STATES[state.getSelectedIndex()]);
            } catch (DateTimeParseException ex) {
                showError("请输入有效的购入日期，格式为 YYYY-MM-DD");
            }
        }
    }

    private void addRecords() {
        Grid table = new Grid(10, 4);
        JComboBox<String> range = new JComboBox<>(new String[] {"全部", "仅未归还"});
        Runnable reload = () -> load(table, hasRole("BORROWER") ? 11 : 13,
                                     "sp_records", null, range.getSelectedIndex() == 1);
        range.addActionListener(e -> reload.run());
        JPanel filters = bar(new JLabel("状态范围"), range, button("刷新", reload));
        if (hasRole("BORROWER")) {
            filters.add(new JLabel("请将设备交到管理单位，由设备管理员办理归还。"));
        }
        JPanel actions = bar();
        if (hasRole("MANAGER")) {
            actions.add(button("办理归还", () -> {
                List<String> row = selected(table);
                if (row != null && confirm("办理归还", "借用编号 " + row.get(0) + "   " + row.get(2))) {
                    Runnable showAll = () -> {
                        if (range.getSelectedIndex() == 0) reload.run();
                        else range.setSelectedIndex(0);
                    };
                    change("归还已办理", showAll, "sp_return", Long.valueOf(row.get(0)));
                }
            }));
        }
        addTab(hasRole("BORROWER") ? "我的借还" : "借还记录", panel(filters, table, actions), reload);
    }

    private void addSummary() {
        Grid table = new Grid();
        Runnable reload = () -> load(table, 6, "sp_summary");
        addTab("使用统计", panel(bar(button("刷新", reload)), table, null), reload);
    }

    private void addAccounts() {
        Grid table = new Grid();
        Runnable reload = () -> load(table, 9, "sp_accounts");
        JPanel actions = bar(button("新增设备管理员", () -> createManager(reload)),
                             button("编辑账户", () -> {
                                 List<String> row = selected(table);
                                 if (row != null) editAccount(row, reload);
                             }),
                             button("删除账户", () -> {
                                 List<String> row = selected(table);
                                 if (row != null && confirm("删除账户", "确定删除 " + row.get(1) + "？")) {
                                     change("账户已删除", reload, "sp_manage_account", "DELETE",
                                            Integer.valueOf(row.get(0)), null, null, null, null, null, null);
                                 }
                             }));
        addTab("账户", panel(bar(button("刷新", reload)), table, actions), reload);
    }

    private void createManager(Runnable reload) {
        Form f = new Form();
        JTextField login = f.text("登录名", "");
        JTextField name = f.text("姓名", "");
        JComboBox<Option> unit = options(units, null, false);
        f.row("所属管理单位", unit);
        JTextField phone = f.text("电话", "");
        JTextField email = f.text("电子邮件", "");
        JPasswordField password = f.password("初始密码");
        if (confirm("新增设备管理员", f)) {
            String loginValue = value(login);
            String nameValue = value(name);
            Integer unitValue = choice(unit);
            String phoneValue = value(phone);
            String emailValue = value(email);
            char[] value = password.getPassword();
            perform(() -> {
                try {
                    var credential = Passwords.create(value);
                    return call("sp_create_manager", loginValue, credential.salt(), credential.hash(),
                                nameValue, unitValue, phoneValue, emailValue);
                } finally {
                    Arrays.fill(value, '\0');
                }
            }, ignored -> afterChange("设备管理员已创建", reload));
        }
        password.setText("");
    }

    private void editAccount(List<String> row, Runnable reload) {
        boolean borrower = row.get(9).equals("BORROWER");
        if (row.get(9).equals("SYSADMIN")) {
            showError("系统管理员可在个人信息页修改联系方式和密码");
            return;
        }
        Form f = new Form();
        JTextField name = f.text("姓名", row.get(2));
        JTextField campus = borrower ? f.text("学号或工号", row.get(4)) : null;
        JTextField affiliation = f.text("所属单位", row.get(5));
        affiliation.setEditable(borrower);
        JTextField phone = f.text("电话", row.get(6));
        JTextField email = f.text("电子邮件", row.get(7));
        JComboBox<String> state = new JComboBox<>(new String[] {"正常", "停用"});
        state.setSelectedIndex(row.get(11).equals("1") ? 0 : 1);
        f.row("账户状态", state);
        if (confirm("编辑 " + row.get(1), f)) {
            change("账户已保存", reload, "sp_manage_account", "EDIT", Integer.valueOf(row.get(0)), value(name),
                   borrower ? value(campus) : null, borrower ? value(affiliation) : null,
                   value(phone), value(email), state.getSelectedIndex() == 0);
        }
    }

    private void addCatalog(String title, String kind) {
        Grid table = new Grid();
        Runnable reload = () -> perform(() -> list(session.token(), kind), options -> {
            cacheCatalog(kind, options);
            List<List<String>> rows = options.stream().map(o -> List.of(o.id().toString(), o.name())).toList();
            table.show(new Database.Data(List.of("编号", "名称"), rows), 2);
            setStatus("共 " + rows.size() + " 项", false);
            refreshClock();
        });
        Runnable add = () -> editCatalog(title, kind, null, reload);
        Runnable edit = () -> {
            List<String> row = selected(table);
            if (row != null) editCatalog(title, kind, row, reload);
        };
        Runnable remove = () -> {
            List<String> row = selected(table);
            if (row != null && confirm("删除" + title, "确定删除 " + row.get(1) + "？")) {
                change("目录已更新", reload, "sp_catalog", kind, "DELETE", Integer.valueOf(row.get(0)), null);
            }
        };
        addTab(title, panel(bar(button("刷新", reload)), table,
                            bar(button("新增", add), button("编辑", edit), button("删除", remove))), reload);
    }

    private void cacheCatalog(String kind, List<Option> options) {
        if (kind.equals("UNIT")) units = options;
        else categories = options;
    }

    private void editCatalog(String title, String kind, List<String> row, Runnable reload) {
        Form f = new Form();
        JTextField name = f.text("名称", row == null ? "" : row.get(1));
        if (confirm((row == null ? "新增" : "编辑") + title, f)) {
            change("目录已保存", reload, "sp_catalog", kind, row == null ? "ADD" : "EDIT",
                   row == null ? null : Integer.valueOf(row.get(0)), value(name));
        }
    }

    private void addReports() {
        Grid table = new Grid();
        JComboBox<String> query = new JComboBox<>(REPORTS);
        query.setPreferredSize(new Dimension(270, 28));
        Runnable reload = () -> load(table, 20, "sp_report", query.getSelectedIndex() + 1);
        query.addActionListener(e -> reload.run());
        addTab("课程查询 Q1–Q7", panel(bar(query, button("执行查询", reload)), table, null), reload);
    }

    private void addMapReduce() {
        Grid table = new Grid();
        JLabel totals = new JLabel(" ");
        totals.setForeground(BRAND);
        Runnable reload = () -> perform(() -> {
            var path = LogPublisher.output();
            if (!Files.isRegularFile(path)) {
                throw new IllegalStateException("未找到运行日志，请先启动 LogPublisher");
            }
            return LogMapReduce.analyze(path);
        }, report -> {
            totals.setText("2026-12-14 至 2026-12-20    借用 " + report.borrow() + " 次    归还 " + report.returned() + " 次");
            List<List<String>> rows = new ArrayList<>();
            int rank = 0;
            for (var entry : report.top()) {
                rows.add(List.of("" + ++rank, entry.login(), "" + entry.borrow(), "" + entry.returned(), "" + entry.total()));
            }
            table.show(new Database.Data(List.of("排名", "登录名", "借用", "归还", "合计"), rows), 5);
            setStatus("按操作总数降序、登录名升序", false);
            refreshClock();
        });
        addTab("日志统计", panel(bar(button("运行 MapReduce", reload), totals), table, null), reload);
    }

    private void addProfile() {
        Grid table = new Grid();
        String[] labels = {"人员编号", "登录名", "角色", "学号或工号", "姓名", "所属单位",
                           "管理单位编号", "电话", "电子邮件", "状态"};
        Runnable reload = () -> perform(() -> call("sp_profile").first(), profile -> {
            List<List<String>> rows = new ArrayList<>();
            for (int i : new int[] {0, 1, 2, 3, 4, 5, 7, 8, 9}) {
                if (profile.get(i) == null) continue;
                String value = switch (i) {
                    case 2 -> session.role().label();
                    case 9 -> profile.get(i).equals("1") ? "正常" : "停用";
                    default -> profile.get(i);
                };
                rows.add(List.of(labels[i], value));
            }
            table.show(new Database.Data(List.of("项目", "内容"), rows), 2);
            setStatus("个人信息", false);
            refreshClock();
        });
        JButton edit = button("修改联系方式或密码", () ->
                perform(() -> call("sp_profile").first(), profile -> editProfile(profile, reload)));
        addTab("个人信息", panel(bar(button("刷新", reload)), table, bar(edit)), reload);
    }

    private void editProfile(List<String> profile, Runnable reload) {
        Form f = new Form();
        JTextField phone = f.text("电话", profile.get(7));
        JTextField email = f.text("电子邮件", profile.get(8));
        boolean manager = hasRole("MANAGER");
        email.setEditable(!manager);
        JPasswordField old = f.password("当前密码（改密码时填写）");
        JPasswordField next = f.password("新密码（留空则保持原密码）");
        if (confirm("修改个人信息", f)) {
            String phoneValue = value(phone);
            String emailValue = manager ? null : value(email);
            char[] oldPassword = old.getPassword();
            char[] newPassword = next.getPassword();
            perform(() -> {
                try {
                    String previous = null;
                    Passwords.Credential credential = null;
                    if (newPassword.length > 0) {
                        if (oldPassword.length == 0) throw new IllegalArgumentException("请输入当前密码");
                        String salt = database.call("sp_salt", profile.get(1)).first().get(0);
                        previous = Passwords.hash(oldPassword, salt);
                        credential = Passwords.create(newPassword);
                    }
                    return call("sp_save_profile", phoneValue, emailValue, previous,
                                credential == null ? null : credential.salt(),
                                credential == null ? null : credential.hash());
                } finally {
                    Arrays.fill(oldPassword, '\0');
                    Arrays.fill(newPassword, '\0');
                }
            }, ignored -> afterChange("个人信息已保存", reload));
        }
        old.setText("");
        next.setText("");
    }

    private void load(Grid table, int width, String procedure, Object... args) {
        perform(() -> new Snapshot(call(procedure, args), call("sp_clock").first().get(0)), snapshot -> {
            table.show(snapshot.data(), width);
            clock.setText("模拟北京时间   " + snapshot.clock());
            setStatus("共 " + snapshot.data().rows().size() + " 条", false);
        });
    }

    private void refreshClock() {
        if (session == null) return;
        String token = session.token();
        new SwingWorker<String, Void>() {
            @Override protected String doInBackground() throws Exception {
                return database.call("sp_clock", token).first().get(0);
            }

            @Override protected void done() {
                if (session == null || !session.token().equals(token)) return;
                try {
                    clock.setText("模拟北京时间   " + get());
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                } catch (ExecutionException e) {
                    if (e.getCause() instanceof SQLException sql && Database.isSessionExpired(sql)) {
                        returnToLogin(Database.errorMessage(sql), true);
                    }
                }
            }
        }.execute();
    }

    private void change(String message, Runnable reload, String procedure, Object... args) {
        perform(() -> call(procedure, args), ignored -> afterChange(message, reload));
    }

    private void afterChange(String message, Runnable reload) {
        JOptionPane.showMessageDialog(this, message, TITLE, JOptionPane.INFORMATION_MESSAGE);
        reload.run();
    }

    private <T> void perform(Callable<T> operation, Consumer<T> success) {
        perform(operation, success, null);
    }

    private <T> void perform(Callable<T> operation, Consumer<T> success, Runnable onBusinessFailure) {
        if (busy) return;
        busy = true;
        if (tabs != null) tabs.setEnabled(false);
        setStatus("正在处理…", false);
        new SwingWorker<T, Void>() {
            @Override protected T doInBackground() throws Exception {
                return operation.call();
            }

            @Override protected void done() {
                busy = false;
                if (tabs != null) tabs.setEnabled(true);
                try {
                    T result = get();
                    try {
                        success.accept(result);
                    } catch (RuntimeException failure) {
                        showError("界面更新失败：" + (failure.getMessage() == null ? "未知错误" : failure.getMessage()));
                    }
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                    showError("操作已中断");
                } catch (ExecutionException e) {
                    Throwable ex = e.getCause();
                    if (ex instanceof SQLException sql && Database.isSessionExpired(sql)) {
                        returnToLogin(Database.errorMessage(sql), true);
                        return;
                    }
                    showError(ex instanceof SQLException sql ? Database.errorMessage(sql)
                            : ex.getMessage() == null ? "操作失败" : ex.getMessage());
                    if (onBusinessFailure != null && ex instanceof SQLException sql && sql.getErrorCode() == 1644) {
                        onBusinessFailure.run();
                    }
                }
            }
        }.execute();
    }

    private void returnToLogin(String message, boolean error) {
        if (home != null) root.remove(home);
        home = null;
        session = null;
        tabs = null;
        refreshers.clear();
        units = List.of();
        categories = List.of();
        loginPassword.setText("");
        setStatus(message, error);
        cards.show(root, "login");
        root.revalidate();
        root.repaint();
    }

    private void setStatus(String message, boolean error) {
        JLabel target = session == null ? loginStatus : status;
        target.setText(message);
        target.setForeground(error ? new Color(153, 44, 37) : MUTED);
    }

    private void showError(String message) {
        setStatus(message, true);
        JOptionPane.showMessageDialog(this, message, "操作未完成", JOptionPane.WARNING_MESSAGE);
    }

    private boolean confirm(String title, Object content) {
        return JOptionPane.showConfirmDialog(this, content, title, JOptionPane.OK_CANCEL_OPTION,
                                             JOptionPane.PLAIN_MESSAGE) == JOptionPane.OK_OPTION;
    }

    private List<String> selected(Grid table) {
        List<String> row = table.selected();
        if (row == null) showError("请先选中一行");
        return row;
    }

    private static String value(JTextField field) {
        return field.getText().strip();
    }

    private static String nullable(JTextField field) {
        String value = value(field);
        return value.isEmpty() ? null : value;
    }

    private static JButton button(String label, Runnable action) {
        JButton button = new JButton(label);
        button.addActionListener(e -> action.run());
        return button;
    }

    private static JPanel bar(Component... controls) {
        JPanel panel = new JPanel(new FlowLayout(FlowLayout.LEFT, 8, 4));
        panel.setOpaque(false);
        for (Component control : controls) panel.add(control);
        return panel;
    }

    private static JPanel panel(JPanel toolbar, Grid table, JPanel actions) {
        JPanel panel = new JPanel(new BorderLayout(0, 9));
        panel.setBorder(new EmptyBorder(9, 9, 9, 9));
        panel.setBackground(Color.WHITE);
        panel.add(toolbar, BorderLayout.NORTH);
        panel.add(table, BorderLayout.CENTER);
        if (actions != null && actions.getComponentCount() > 0) panel.add(actions, BorderLayout.SOUTH);
        return panel;
    }

    private static JComboBox<Option> options(List<Option> options, Integer selected, boolean all) {
        JComboBox<Option> box = new JComboBox<>();
        if (all) box.addItem(new Option(null, "不限"));
        for (Option option : options) {
            box.addItem(option);
            if (option.id().equals(selected)) box.setSelectedItem(option);
        }
        return box;
    }

    private static void syncOptions(JComboBox<Option> box, List<Option> options) {
        Integer old = choice(box);
        box.removeAllItems();
        box.addItem(new Option(null, "不限"));
        for (Option option : options) {
            box.addItem(option);
            if (option.id().equals(old)) box.setSelectedItem(option);
        }
    }

    private static Integer choice(JComboBox<Option> box) {
        Option choice = (Option) box.getSelectedItem();
        return choice == null ? null : choice.id();
    }

    private static final class Form extends JPanel {
        Form() {
            super(new GridBagLayout());
            setOpaque(false);
        }

        void row(String label, JComponent component) {
            int index = getComponentCount() / 2;
            GridBagConstraints c = new GridBagConstraints();
            c.gridy = index;
            c.anchor = GridBagConstraints.WEST;
            c.insets = new Insets(5, 2, 5, 8);
            JLabel caption = new JLabel(label);
            caption.setLabelFor(component);
            add(caption, c);
            c.gridx = 1;
            c.fill = GridBagConstraints.HORIZONTAL;
            c.weightx = 1;
            add(component, c);
        }

        JTextField text(String label, String value) {
            JTextField field = new JTextField(value, 22);
            row(label, field);
            return field;
        }

        JPasswordField password(String label) {
            JPasswordField field = new JPasswordField(22);
            row(label, field);
            return field;
        }
    }

    private static final class Grid extends JScrollPane {
        private final JTable table = new JTable();
        private List<List<String>> rows = List.of();

        private final int moveFrom;
        private final int moveTo;

        Grid() {
            this(-1, -1);
        }

        Grid(int moveFrom, int moveTo) {
            this.moveFrom = moveFrom;
            this.moveTo = moveTo;
            setViewportView(table);
            getViewport().setBackground(Color.WHITE);
            setBorder(BorderFactory.createLineBorder(GRID));
            table.setAutoResizeMode(JTable.AUTO_RESIZE_OFF);
            table.setFillsViewportHeight(true);
            table.setSelectionMode(ListSelectionModel.SINGLE_SELECTION);
            table.setRowHeight(30);
            table.setShowGrid(false);
            table.getTableHeader().setReorderingAllowed(false);
            table.getTableHeader().setForeground(INK);
            table.setDefaultRenderer(Object.class, new DefaultTableCellRenderer() {
                @Override public Component getTableCellRendererComponent(JTable t, Object value, boolean selected,
                                                                          boolean focused, int row, int col) {
                    JLabel cell = (JLabel) super.getTableCellRendererComponent(t, value, selected, focused, row, col);
                    cell.setBorder(new EmptyBorder(0, 8, 0, 5));
                    if (!selected) cell.setBackground(row % 2 == 0 ? Color.WHITE : BACKGROUND);
                    return cell;
                }
            });
        }

        void show(Database.Data data, int visible) {
            rows = data.rows();
            int columns = Math.min(visible, data.headers().size());
            DefaultTableModel model = new DefaultTableModel(data.headers().subList(0, columns).toArray(), 0) {
                @Override public boolean isCellEditable(int row, int column) { return false; }
            };
            for (List<String> row : rows) model.addRow(row.subList(0, columns).toArray());
            table.setModel(model);
            var metrics = table.getFontMetrics(table.getFont());
            for (int i = 0; i < columns; i++) {
                int width = 76 + (columns <= 5 ? 20 : 0);
                width = Math.max(width, metrics.stringWidth(data.headers().get(i)) + 26);
                for (List<String> row : rows) {
                    String value = row.get(i);
                    if (value != null) width = Math.max(width, metrics.stringWidth(value) + 24);
                }
                table.getColumnModel().getColumn(i).setPreferredWidth(Math.min(width, 280));
            }
            if (moveFrom >= 0 && moveFrom < columns) {
                table.moveColumn(moveFrom, moveTo);
            }
        }

        List<String> selected() {
            int row = table.getSelectedRow();
            return row < 0 ? null : rows.get(table.convertRowIndexToModel(row));
        }
    }

    public static void main(String[] args) {
        SwingUtilities.invokeLater(() -> {
            try {
                UIManager.setLookAndFeel("javax.swing.plaf.nimbus.NimbusLookAndFeel");
            } catch (ReflectiveOperationException | javax.swing.UnsupportedLookAndFeelException ignored) { }
            UIManager.put("defaultFont", new Font(Font.SANS_SERIF, Font.PLAIN, 14));
            new CampusApp().setVisible(true);
        });
    }
}
