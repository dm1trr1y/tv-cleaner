// TV Cleaner — очистка Google TV на Xiaomi TV A Pro через ADB.
// C# 5 / .NET Framework 4.5+ (собирается встроенным в Windows csc.exe, см. build.bat).
// Главный экран (лаунчер) программа не трогает никогда.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows.Forms;

[assembly: AssemblyTitle("TV Cleaner")]
[assembly: AssemblyProduct("TV Cleaner")]
[assembly: AssemblyDescription("Очистка Google TV на Xiaomi TV A Pro")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

namespace TvCleaner
{
    class AdbResult
    {
        public int Code;
        public string Out = "";
        public bool TimedOut;
    }

    class PkgGroup
    {
        public string Name, Desc;
        public bool Default;
        public string[] Pkgs; // "id|подпись"
        public PkgGroup(string name, bool def, string desc, params string[] pkgs) { Name = name; Default = def; Desc = desc; Pkgs = pkgs; }
    }

    static class Ui
    {
        public static float S = 1f;
    }

    // TreeView без бага двойного щелчка по галочке
    class NoDblTree : TreeView
    {
        protected override void WndProc(ref Message m)
        {
            if (m.Msg == 0x0203) { m.Result = IntPtr.Zero; return; } // WM_LBUTTONDBLCLK
            base.WndProc(ref m);
        }
    }

    static class Theme
    {
        public static readonly Color Bg = Color.FromArgb(245, 246, 248);
        public static readonly Color Card = Color.White;
        public static readonly Color Text = Color.FromArgb(28, 28, 32);
        public static readonly Color Muted = Color.FromArgb(118, 122, 132);
        public static readonly Color Line = Color.FromArgb(222, 225, 230);
        public static readonly Color Accent = Color.FromArgb(26, 115, 232);
        public static readonly Color AccentDark = Color.FromArgb(21, 92, 190);
        public static readonly Color Ok = Color.FromArgb(22, 128, 61);
        public static readonly Color Warn = Color.FromArgb(196, 110, 0);
        public static readonly Color Err = Color.FromArgb(200, 40, 40);
        public static readonly Font Base = new Font("Segoe UI", 10f);
        public static readonly Font Small = new Font("Segoe UI", 9f);
        public static readonly Font Title = new Font("Segoe UI Semibold", 17f);
        public static readonly Font H2 = new Font("Segoe UI Semibold", 11.5f);
        public static readonly Font Btn = new Font("Segoe UI Semibold", 10f);
    }

    // Карточка с закруглёнными углами и тонкой рамкой
    class Card : Panel
    {
        static int D(int v) { return (int)Math.Round(v * Ui.S); }
        public Card()
        {
            DoubleBuffered = true;
            BackColor = Theme.Bg;
            Padding = new Padding(D(20), D(16), D(20), D(16));
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            var r = new Rectangle(0, 0, Width - 1, Height - 1);
            using (var path = Round(r, D(12)))
            using (var b = new SolidBrush(Theme.Card))
            using (var p = new Pen(Theme.Line))
            {
                e.Graphics.FillPath(b, path);
                e.Graphics.DrawPath(p, path);
            }
        }
        protected override void OnResize(EventArgs e) { base.OnResize(e); Invalidate(); }
        public static GraphicsPath Round(Rectangle r, int rad)
        {
            var g = new GraphicsPath();
            int d = rad * 2;
            g.AddArc(r.X, r.Y, d, d, 180, 90);
            g.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            g.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            g.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            g.CloseFigure();
            return g;
        }
    }

    // Плоская кнопка: акцентная или «призрачная»
    class FlatBtn : Button
    {
        static int D(int v) { return (int)Math.Round(v * Ui.S); }
        public FlatBtn(string text, bool primary)
        {
            Text = text;
            FlatStyle = FlatStyle.Flat;
            Font = Theme.Btn;
            Cursor = Cursors.Hand;
            Height = D(36);
            AutoSize = false;
            UseVisualStyleBackColor = false;
            if (primary)
            {
                BackColor = Theme.Accent; ForeColor = Color.White;
                FlatAppearance.BorderSize = 0;
                FlatAppearance.MouseOverBackColor = Theme.AccentDark;
                FlatAppearance.MouseDownBackColor = Theme.AccentDark;
            }
            else
            {
                BackColor = Color.White; ForeColor = Theme.Text;
                FlatAppearance.BorderSize = 1;
                FlatAppearance.BorderColor = Theme.Line;
                FlatAppearance.MouseOverBackColor = Color.FromArgb(240, 243, 248);
                FlatAppearance.MouseDownBackColor = Color.FromArgb(228, 233, 241);
            }
        }
    }

    // Тонкая полоска прогресса
    class ThinProgress : Control
    {
        static int D(int v) { return (int)Math.Round(v * Ui.S); }
        double _v;
        public double Value { get { return _v; } set { _v = Math.Max(0, Math.Min(1, value)); Invalidate(); } }
        public ThinProgress() { DoubleBuffered = true; Height = D(4); }
        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.Clear(Theme.Line);
            if (_v > 0) using (var b = new SolidBrush(Theme.Accent)) e.Graphics.FillRectangle(b, 0, 0, (int)(Width * _v), Height);
        }
    }

    class MainForm : Form
    {
        static int D(int v) { return (int)Math.Round(v * Ui.S); }
        // ------------------------------------------------------------------ данные
        static readonly string DataDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "TVCleaner");
        static readonly string ToolsDir = Path.Combine(DataDir, "platform-tools");
        string adbPath = Path.Combine(ToolsDir, "adb.exe");
        readonly string logFile;
        readonly string settingsFile = Path.Combine(DataDir, "settings.txt");

        string target;           // ip:port подключённого ТВ
        string serial = "tv";
        HashSet<string> installed = new HashSet<string>();
        HashSet<string> thirdParty = new HashSet<string>();
        HashSet<string> disabled = new HashSet<string>();
        int beforeMem = -1, beforeCount = -1;
        bool syncing;

        static readonly string[] ProtectedExact = {
            "com.google.android.apps.tv.launcherx","com.google.android.tungsten.setupwraith","com.android.vending",
            "com.google.android.gms","com.google.android.gsf","com.google.android.katniss","com.google.android.tv.remote.service",
            "com.google.android.apps.mediashell","com.google.android.youtube.tv","com.android.systemui","com.android.tv.settings",
            "com.android.shell","com.mi.bluetooth","com.xiaomi.tvqs.overseas.y24","mitv.service","com.mitv.livetv","com.mediatek.tis",
            "com.mediatek.tv.agent","com.mitv.setup","com.mitv.upgrader","com.xiaomi.mitv.updateservice","com.mediatek.tv.systemupdater",
            "com.android.bluetooth","com.google.android.packageinstaller","com.google.android.permissioncontroller",
            "com.google.android.webview","com.google.android.inputmethod.latin","com.android.providers.tv" };
        static readonly Regex ProtectedRx = new Regex(@"launcher|setupwraith|settings|systemui|inputmethod|permissioncontroller|packageinstaller|providers\.|bluetooth|tvqs|vending|\.gms$|\.gsf$|katniss|webview");

        static bool IsProtected(string p) { return ProtectedExact.Contains(p) || ProtectedRx.IsMatch(p); }

        static readonly PkgGroup[] Groups = {
            new PkgGroup("Реклама и рекомендации Xiaomi", true, "Xiaomi TV+, Mi Channel, вкладка и ряды Xiaomi на главном экране. Безопасно.",
                "com.mitv.tvhome.mitvplus|Xiaomi TV+", "com.mitv.tvhome.michannel|Mi Channel",
                "com.mitv.tvhome.oemtab|Вкладка Xiaomi на главном экране", "com.mitv.tvhome.atv|Интеграция Xiaomi в главный экран"),
            new PkgGroup("Телеметрия Xiaomi", true, "Сбор статистики и аналитики. На работу ТВ не влияет.",
                "com.miui.tv.analytics|Аналитика MIUI TV", "com.xiaomi.statistic|Статистика Xiaomi"),
            new PkgGroup("Прочие сервисы Xiaomi", true, "Демо-режим магазина, инструкция, сценарии, Mi Connect, юридические тексты, TV Manager.",
                "com.xiaomi.floatingframe|Демо-режим для магазинов", "com.xiaomi.mitv.manualhelp|Электронная инструкция",
                "com.xiaomi.mitv.scenemode|Режимы-сценарии", "com.xiaomi.mi_connect_service|Mi Connect",
                "com.xiaomo.tv.milegal|Юридическая информация", "com.xiaomi.mitv.tvmanager|TV Manager"),
            new PkgGroup("Медиа Xiaomi: флешки, галерея, музыка", false, "Внимание: без «Медиа-проводника» фильмы и фото с флешки не откроются, пока не поставите VLC из Google Play.",
                "com.xiaomi.mitv.mediaexplorer|Медиа-проводник (флешки)", "com.mitv.gallery|Галерея", "com.xiaomi.mimusic2|Музыка Xiaomi"),
            new PkgGroup("Miracast: повтор экрана с Android", false, "Повтор экрана телефона по Miracast. Chromecast остаётся и работает.",
                "com.xiaomi.mitv.smartshare|Повтор экрана", "com.xiaomi.wfdsinkhelperservice|Помощник Miracast"),
            new PkgGroup("AirPlay: iPhone и Mac", false, "Трансляция с устройств Apple. Если их нет — можно удалить.",
                "com.mediatek.AirplayAPK|AirPlay", "com.mediatek.airplaydaemon|Служба AirPlay", "com.mediatek.partner.airplay_sys|Системный AirPlay"),
            new PkgGroup("Тюнеры и эфирное ТВ", false, "Внимание: эфирное и кабельное ТВ (антенна) перестанет работать. HDMI не затрагивается.",
                "com.mediatek.dtv.tvinput.dvbtuner|Тюнер DVB (эфир и кабель в Европе)", "com.mediatek.dtv.tvinput.atsctuner|Тюнер ATSC (США)",
                "com.mediatek.dtv.tvinput.isdbtuner|Тюнер ISDB (Япония)", "com.iwedia.tvinput|Тюнер ATSC 3.0", "com.mitv.livetv.ci_mediatek|CI-модуль"),
            new PkgGroup("Лишнее от Google", true, "Play Игры, YouTube Music, сервис печати, TalkBack (озвучка экрана для незрячих).",
                "com.google.android.play.games|Google Play Игры", "com.google.android.youtube.tvmusic|YouTube Music",
                "com.android.printspooler|Сервис печати", "com.google.android.marvin.talkback|TalkBack"),
            new PkgGroup("Заставка Ambient mode", false, "Заставка Google с фото и погодой. Нагружает систему; вместо неё будет простая заставка.",
                "com.google.android.apps.tv.dreamx|Ambient mode"),
            new PkgGroup("Предустановленные приложения", false, "Отметьте только то, чем не пользуетесь. С пометкой «только из Google Play» — вернуть можно лишь установкой из Google Play.",
                "com.amazon.amazonvideo.livingroom|Prime Video", "com.netflix.ninja|Netflix", "com.spotify.tv.android|Spotify",
                "com.megogo.application|Megogo", "com.tvp.vodtv.tv|TVP VOD", "pl.tvn.player.tv|Player (TVN)", "com.tcl.browser|Браузер TCL"),
        };

        static string Id(string p) { return p.Split('|')[0]; }
        static string PLabel(string p) { return p.Split('|')[1]; }

        // ------------------------------------------------------------------ UI
        TextBox ipBox, portBox, pairPortBox, codeBox;
        Label statusLbl, descLbl, pill;
        TreeView tree;
        CheckBox animChk, broChk;
        FlatBtn btnFind, btnPair, btnConn, btnClean, btnRestore, btnReboot, btnHelp;
        ThinProgress progress;
        List<Control> busyCtl = new List<Control>();

        public MainForm()
        {
            Directory.CreateDirectory(DataDir);
            logFile = Path.Combine(DataDir, "log_" + DateTime.Now.ToString("yyyyMMdd_HHmmss") + ".txt");
            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

            Text = "TV Cleaner";
            Font = Theme.Base;
            BackColor = Theme.Bg;
            ForeColor = Theme.Text;
            var wa = Screen.PrimaryScreen.WorkingArea;
            ClientSize = new Size(Math.Min(D(960), wa.Width - 40), Math.Min(D(820), wa.Height - 60));
            MinimumSize = new Size(Math.Min(D(780), wa.Width - 40), Math.Min(D(660), wa.Height - 60));
            StartPosition = FormStartPosition.CenterScreen;
            Padding = new Padding(D(20), D(0), D(20), D(16));
            AutoScaleMode = AutoScaleMode.None;

            var treeCard = BuildTreeCard();
            var footer = BuildFooter();
            var conn = BuildConnCard();
            var header = BuildHeader();

            // порядок добавления важен для Dock
            Controls.Add(treeCard);
            Controls.Add(Spacer(DockStyle.Bottom, D(12)));
            Controls.Add(footer);
            Controls.Add(Spacer(DockStyle.Top, D(12)));
            Controls.Add(conn);
            Controls.Add(header);

            bool firstRun = !File.Exists(settingsFile);
            LoadSettings();
            Log("Старт. Данные: " + DataDir);
            if (firstRun) Shown += delegate { ShowHelp(); };
            FormClosing += delegate { if (target != null) try { RunAdbSync(new[] { "disconnect", target }, 3000, true); } catch { } };
        }

        static Panel Spacer(DockStyle d, int h) { return new Panel { Dock = d, Height = h, BackColor = Theme.Bg }; }

        Control BuildHeader()
        {
            var p = new Panel { Dock = DockStyle.Top, Height = D(92), BackColor = Theme.Bg };
            var t = new Label { Text = "TV Cleaner", Font = Theme.Title, AutoSize = true, Location = new Point(D(0), D(16)), ForeColor = Theme.Text };
            var s = new Label { Text = "Очистка Google TV на Xiaomi TV A Pro — без рекламы, лишних сервисов и тормозов", Font = Theme.Small, ForeColor = Theme.Muted, AutoSize = true, Location = new Point(D(2), D(52)) };
            pill = new Label { Text = "●  не подключено", Font = Theme.Small, ForeColor = Theme.Muted, AutoSize = true, Anchor = AnchorStyles.Top | AnchorStyles.Right };
            btnHelp = new FlatBtn("Пошаговая помощь", false) { Width = D(180) };
            p.Controls.Add(t); p.Controls.Add(s); p.Controls.Add(pill); p.Controls.Add(btnHelp);
            p.Resize += delegate
            {
                btnHelp.Location = new Point(p.Width - btnHelp.Width, D(18));
                pill.Location = new Point(p.Width - pill.Width - 2, D(62));
            };
            btnHelp.Click += delegate { ShowHelp(); };
            return p;
        }

        Label Caption(string text, int x, int y)
        {
            return new Label { Text = text, Font = Theme.Small, ForeColor = Theme.Muted, AutoSize = true, Location = new Point(D(x), D(y)), BackColor = Color.White };
        }

        TextBox Input(int x, int y, int w)
        {
            return new TextBox { Location = new Point(D(x), D(y)), Width = D(w), BorderStyle = BorderStyle.FixedSingle, Font = Theme.Base };
        }

        Control BuildConnCard()
        {
            var c = new Card { Dock = DockStyle.Top, Height = D(224) };
            var h = new Label { Text = "1   Подключение к телевизору", Font = Theme.H2, AutoSize = true, Location = new Point(D(20), D(16)), BackColor = Color.White };
            c.Controls.Add(h);

            c.Controls.Add(Caption("IP телевизора", 20, 52));     ipBox = Input(20, 72, 150);
            c.Controls.Add(Caption("Порт подключения", 182, 52)); portBox = Input(182, 72, 110);
            c.Controls.Add(Caption("Порт сопряжения", 316, 52));  pairPortBox = Input(316, 72, 110);
            c.Controls.Add(Caption("Код", 438, 52));               codeBox = Input(438, 72, 90);
            c.Controls.AddRange(new Control[] { ipBox, portBox, pairPortBox, codeBox });

            btnFind = new FlatBtn("Найти", false) { Width = D(90) };
            btnPair = new FlatBtn("Сопряжение", false) { Width = D(120) };
            btnConn = new FlatBtn("Подключить", true) { Width = D(130) };
            btnFind.Location = new Point(D(20), D(114));
            btnPair.Location = new Point(btnFind.Right + D(8), D(114));
            btnConn.Location = new Point(btnPair.Right + D(8), D(114));
            c.Controls.AddRange(new Control[] { btnFind, btnPair, btnConn });

            var hint = new Label { Text = "Сопряжение — только при первом подключении этого ПК. Порты и код — на ТВ: Для разработчиков → Беспроводная отладка.", Font = Theme.Small, ForeColor = Theme.Muted, Location = new Point(D(20), D(160)), AutoSize = false, Height = D(20), BackColor = Color.White, Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right };
            statusLbl = new Label { Text = "Подготовьте ТВ (кнопка «Пошаговая помощь» вверху), затем нажмите «Найти» или впишите данные вручную.", Location = new Point(D(20), D(186)), AutoSize = false, Height = D(24), BackColor = Color.White, Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right };
            c.Controls.Add(hint); c.Controls.Add(statusLbl);
            c.Resize += delegate { hint.Width = c.Width - D(40); statusLbl.Width = c.Width - D(40); };

            btnFind.Click += async delegate { await Guard(FindTv); };
            btnPair.Click += async delegate { await Guard(PairTv); };
            btnConn.Click += async delegate { await Guard(ConnectAndScan); };
            busyCtl.AddRange(new Control[] { btnFind, btnPair, btnConn });
            return c;
        }

        Control BuildTreeCard()
        {
            var c = new Card { Dock = DockStyle.Fill };
            var h = new Label { Text = "2   Что удалить", Font = Theme.H2, Dock = DockStyle.Top, Height = D(32), BackColor = Color.White };
            tree = new NoDblTree
            {
                Dock = DockStyle.Fill, CheckBoxes = true, BorderStyle = BorderStyle.None, ItemHeight = D(28),
                ShowLines = false, FullRowSelect = true, HotTracking = true, Font = Theme.Base, ForeColor = Theme.Text,
                ShowNodeToolTips = true, Indent = D(22)
            };
            descLbl = new Label { Dock = DockStyle.Bottom, Height = D(44), ForeColor = Theme.Muted, Font = Theme.Small, BackColor = Color.White, Padding = new Padding(D(0), D(8), D(0), D(0)),
                Text = "Список появится после подключения. Показываются только приложения, которые реально есть на этом ТВ." };
            c.Controls.Add(tree); c.Controls.Add(descLbl); c.Controls.Add(h);
            tree.AfterCheck += OnAfterCheck;
            tree.AfterSelect += delegate(object s, TreeViewEventArgs e) { var t = e.Node.Tag as string[]; if (t != null) descLbl.Text = t[1]; };
            busyCtl.Add(tree);
            return c;
        }

        Control BuildFooter()
        {
            var c = new Card { Dock = DockStyle.Bottom, Height = D(150) };
            var h = new Label { Text = "3   Действия", Font = Theme.H2, AutoSize = true, Location = new Point(D(20), D(16)), BackColor = Color.White };
            animChk = new CheckBox { Text = "Ускорить анимации в 2 раза", Checked = true, AutoSize = true, Location = new Point(D(20), D(50)), BackColor = Color.White };
            broChk = new CheckBox { Text = "Открыть на ТВ браузер TV Bro в Google Play", Checked = true, AutoSize = true, Location = new Point(D(20), D(50)), BackColor = Color.White };
            btnClean = new FlatBtn("Очистить", true) { Width = D(150), Height = D(40) };
            btnRestore = new FlatBtn("Вернуть всё", false) { Width = D(120), Height = D(40) };
            btnReboot = new FlatBtn("Перезагрузить ТВ", false) { Width = D(150), Height = D(40) };
            var logLink = new LinkLabel { Text = "Журнал и резервные копии", AutoSize = true, Font = Theme.Small, LinkColor = Theme.Muted, ActiveLinkColor = Theme.Accent, BackColor = Color.White, LinkBehavior = LinkBehavior.HoverUnderline };
            progress = new ThinProgress { Height = D(4) };
            c.Controls.AddRange(new Control[] { h, animChk, broChk, btnClean, btnRestore, btnReboot, logLink, progress });
            c.Resize += delegate
            {
                int r = c.Width - D(20);
                broChk.Left = animChk.Right + D(24);
                btnClean.Location = new Point(r - btnClean.Width, D(84));
                btnRestore.Location = new Point(btnClean.Left - D(8) - btnRestore.Width, D(84));
                btnReboot.Location = new Point(btnRestore.Left - D(8) - btnReboot.Width, D(84));
                logLink.Location = new Point(D(20), D(96));
                progress.Location = new Point(D(20), c.Height - D(14)); progress.Width = c.Width - D(40);
            };
            btnClean.Click += async delegate { await Guard(Clean); };
            btnRestore.Click += async delegate { await Guard(Restore); };
            btnReboot.Click += async delegate { await Guard(Reboot); };
            logLink.LinkClicked += delegate { try { Process.Start("explorer.exe", "\"" + DataDir + "\""); } catch { } };
            busyCtl.AddRange(new Control[] { btnClean, btnRestore, btnReboot });
            return c;
        }

        // ------------------------------------------------------------------ helpers
        void Log(string m)
        {
            try { File.AppendAllText(logFile, DateTime.Now.ToString("HH:mm:ss") + "  " + m + Environment.NewLine, Encoding.UTF8); } catch { }
        }

        void Status(string t, Color col)
        {
            statusLbl.Text = t; statusLbl.ForeColor = col;
            Log("STATUS: " + t);
        }

        void SetPill(string t, Color col)
        {
            pill.Text = "●  " + t; pill.ForeColor = col;
            pill.Location = new Point(pill.Parent.Width - pill.Width - 2, D(62));
        }

        DialogResult Msg(string text, MessageBoxIcon icon = MessageBoxIcon.Information, MessageBoxButtons btn = MessageBoxButtons.OK)
        {
            return MessageBox.Show(this, text, "TV Cleaner", btn, icon);
        }

        bool Ask(string text) { return Msg(text, MessageBoxIcon.Question, MessageBoxButtons.YesNo) == DialogResult.Yes; }

        void Busy(bool b)
        {
            foreach (var c in busyCtl) c.Enabled = !b;
            UseWaitCursor = b;
        }

        async Task Guard(Func<Task> work)
        {
            Busy(true);
            try { await work(); }
            catch (Exception ex)
            {
                Log("ОШИБКА: " + ex);
                Status("Произошла ошибка — подробности в журнале.", Theme.Err);
                Msg("Произошла ошибка:\n" + ex.Message + "\n\nНичего не повреждено, действие можно повторить. Подробности — в журнале.", MessageBoxIcon.Error);
            }
            finally { Busy(false); progress.Value = 0; }
        }

        static string Quote(string a)
        {
            if (a.Length == 0) return "\"\"";
            if (a.IndexOfAny(new[] { ' ', '"', '\t' }) >= 0) return "\"" + a.Replace("\"", "\\\"") + "\"";
            return a;
        }

        AdbResult RunAdbSync(string[] args, int timeoutMs, bool noDevice)
        {
            var all = new List<string>();
            if (!noDevice && target != null) { all.Add("-s"); all.Add(target); }
            all.AddRange(args);
            var psi = new ProcessStartInfo(adbPath, string.Join(" ", all.Select(a => Quote(a))))
            {
                UseShellExecute = false, CreateNoWindow = true, WindowStyle = ProcessWindowStyle.Hidden,
                RedirectStandardOutput = true, RedirectStandardError = true,
                StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8
            };
            var res = new AdbResult();
            using (var p = new Process { StartInfo = psi })
            {
                try { p.Start(); }
                catch (Exception ex) { res.Code = -2; res.Out = "adb не запускается: " + ex.Message; Log(res.Out); return res; }
                var o = p.StandardOutput.ReadToEndAsync();
                var e = p.StandardError.ReadToEndAsync();
                if (!p.WaitForExit(timeoutMs))
                {
                    try { p.Kill(); } catch { }
                    res.Code = -1; res.TimedOut = true; res.Out = "timeout";
                    Log("TIMEOUT adb " + psi.Arguments);
                    return res;
                }
                p.WaitForExit();
                res.Code = p.ExitCode;
                // сервер adb может унаследовать пайп и держать его открытым — не ждём EOF дольше 3 сек
                Task.WaitAll(new Task[] { o, e }, 3000);
                res.Out = ((o.IsCompleted ? o.Result : "") + "\n" + (e.IsCompleted ? e.Result : "")).Trim();
            }
            var shortOut = res.Out.Length > 300 ? res.Out.Substring(0, 300) + "…" : res.Out;
            Log("adb " + psi.Arguments + " -> [" + res.Code + "] " + shortOut.Replace("\n", " | "));
            return res;
        }

        Task<AdbResult> Adb(int timeoutMs, params string[] args) { return Task.Run(() => RunAdbSync(args, timeoutMs, false)); }
        Task<AdbResult> AdbNoDev(int timeoutMs, params string[] args) { return Task.Run(() => RunAdbSync(args, timeoutMs, true)); }
        Task<AdbResult> Sh(string cmd, int timeoutMs = 30000) { return Adb(timeoutMs, "shell", cmd); }

        void LoadSettings()
        {
            try
            {
                if (!File.Exists(settingsFile)) return;
                foreach (var l in File.ReadAllLines(settingsFile))
                {
                    if (l.StartsWith("ip=")) ipBox.Text = l.Substring(3);
                    if (l.StartsWith("port=")) portBox.Text = l.Substring(5);
                }
            }
            catch { }
        }

        void SaveSettings()
        {
            try { File.WriteAllLines(settingsFile, new[] { "ip=" + ipBox.Text.Trim(), "port=" + portBox.Text.Trim() }); } catch { }
        }

        // ------------------------------------------------------------------ ADB
        async Task<bool> EnsureAdb()
        {
            if (File.Exists(adbPath)) return true;
            if (!Ask("Для работы нужен ADB — официальный инструмент Google (около 7 МБ).\n\nСкачать его сейчас с dl.google.com?")) return false;
            Status("Скачиваю ADB…", Theme.Accent);
            var zip = Path.Combine(DataDir, "platform-tools.zip");
            try
            {
                ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
                using (var wc = new WebClient())
                {
                    wc.DownloadProgressChanged += delegate(object s, DownloadProgressChangedEventArgs e) { progress.Value = e.ProgressPercentage / 100.0; };
                    await wc.DownloadFileTaskAsync(new Uri("https://dl.google.com/android/repository/platform-tools-latest-windows.zip"), zip);
                }
                await Task.Run(() =>
                {
                    if (Directory.Exists(ToolsDir)) Directory.Delete(ToolsDir, true);
                    ZipFile.ExtractToDirectory(zip, DataDir);
                    File.Delete(zip);
                });
            }
            catch (Exception ex)
            {
                Log("ADB download error: " + ex);
                Status("Не удалось скачать ADB.", Theme.Err);
                Msg("Не удалось скачать ADB:\n" + ex.Message + "\n\nСкачайте вручную:\nhttps://dl.google.com/android/repository/platform-tools-latest-windows.zip\nи распакуйте папку platform-tools сюда:\n" + DataDir, MessageBoxIcon.Warning);
                return false;
            }
            progress.Value = 0;
            if (!File.Exists(adbPath)) { Msg("Архив скачан, но adb.exe в нём не найден.", MessageBoxIcon.Error); return false; }
            Status("ADB готов.", Theme.Ok);
            return true;
        }

        async Task FindTv()
        {
            if (!await EnsureAdb()) return;
            Status("Ищу телевизор в сети…", Theme.Accent);
            await AdbNoDev(30000, "start-server");
            bool found = false;
            for (int i = 0; i < 5 && !found; i++)
            {
                var r = await AdbNoDev(10000, "mdns", "services");
                foreach (var line in r.Out.Split('\n'))
                {
                    var m = Regex.Match(line, @"_adb-tls-connect\S*\s+(\d+\.\d+\.\d+\.\d+):(\d+)");
                    if (m.Success) { ipBox.Text = m.Groups[1].Value; portBox.Text = m.Groups[2].Value; found = true; }
                    m = Regex.Match(line, @"_adb-tls-pairing\S*\s+(\d+\.\d+\.\d+\.\d+):(\d+)");
                    if (m.Success) { ipBox.Text = m.Groups[1].Value; pairPortBox.Text = m.Groups[2].Value; found = true; }
                }
                if (!found) await Task.Delay(1500);
            }
            if (found) Status("Телевизор найден. При первом подключении — «Сопряжение», затем «Подключить».", Theme.Ok);
            else Status("Автопоиск не нашёл ТВ — впишите IP и порты с экрана «Беспроводная отладка».", Theme.Warn);
        }

        async Task PairTv()
        {
            if (!await EnsureAdb()) return;
            string ip = ipBox.Text.Trim(), pp = pairPortBox.Text.Trim(), code = codeBox.Text.Trim();
            if (ip == "" || pp == "" || code == "")
            {
                Msg("Для сопряжения нужны IP, порт сопряжения и 6-значный код.\n\nНа ТВ: Для разработчиков → Беспроводная отладка → «Сопряжение устройства с кодом».");
                return;
            }
            Status("Сопряжение…", Theme.Accent);
            var r = await AdbNoDev(30000, "pair", ip + ":" + pp, code);
            if (r.Out.Contains("Successfully paired"))
                Status("Сопряжение выполнено. Впишите «Порт подключения» (он другой) и нажмите «Подключить».", Theme.Ok);
            else
            {
                Status("Сопряжение не удалось.", Theme.Err);
                Msg("Сопряжение не удалось:\n" + r.Out + "\n\nЧастые причины:\n• код устарел — откройте окно с кодом на ТВ заново;\n• порт сопряжения и порт подключения перепутаны;\n• ПК и ТВ в разных сетях (гостевой Wi-Fi, VPN).", MessageBoxIcon.Warning);
            }
        }

        async Task<bool> Connect(bool quiet)
        {
            if (!await EnsureAdb()) return false;
            string ip = ipBox.Text.Trim(), port = portBox.Text.Trim();
            if (port == "") port = "5555";
            if (!Regex.IsMatch(ip, @"^\d{1,3}(\.\d{1,3}){3}$"))
            {
                if (!quiet) Msg("Введите IP телевизора, например 192.168.0.87");
                return false;
            }
            string t = ip + ":" + port;
            await AdbNoDev(30000, "start-server");
            await AdbNoDev(8000, "disconnect", t);
            var r = await AdbNoDev(20000, "connect", t);
            if (!r.Out.Contains("connected to"))
            {
                if (!quiet)
                {
                    Status("Не удалось подключиться.", Theme.Err);
                    Msg("Не удалось подключиться к " + t + "\n" + r.Out + "\n\nПроверьте:\n• ТВ включён (не в режиме ожидания) и в той же сети;\n• «Беспроводная отладка» включена — после перезагрузки ТВ она часто выключается, а порт меняется;\n• при первом подключении сначала нужно «Сопряжение»;\n• указан порт подключения, а не порт сопряжения.", MessageBoxIcon.Warning);
                }
                return false;
            }
            target = t;
            for (int i = 0; i < 30; i++)
            {
                var s = await Adb(8000, "get-state");
                if (s.Out.StartsWith("device")) { SaveSettings(); return true; }
                if (i == 0 && !quiet) Status("Подтвердите на ТВ «Разрешить отладку» — отметьте «Всегда» и нажмите ОК.", Theme.Warn);
                await Task.Delay(1000);
            }
            target = null;
            if (!quiet) { Status("ТВ не разрешил отладку.", Theme.Err); Msg("Телевизор не подтвердил подключение. Нажмите «Подключить» ещё раз и подтвердите запрос на экране ТВ."); }
            return false;
        }

        async Task<bool> EnsureConnected()
        {
            if (target != null)
            {
                var s = await Adb(8000, "get-state");
                if (s.Out.StartsWith("device")) return true;
            }
            Log("Связь потеряна, переподключаюсь…");
            return await Connect(true);
        }

        async Task<int> MemAvailMB()
        {
            var r = await Sh("cat /proc/meminfo", 10000);
            var m = Regex.Match(r.Out, @"MemAvailable:\s+(\d+)");
            return m.Success ? (int)(long.Parse(m.Groups[1].Value) / 1024) : -1;
        }

        static HashSet<string> ParsePkgs(string s)
        {
            var h = new HashSet<string>();
            foreach (var l in s.Split('\n')) { var m = Regex.Match(l, @"^package:(\S+)"); if (m.Success) h.Add(m.Groups[1].Value); }
            return h;
        }

        async Task ReadPackages()
        {
            installed = ParsePkgs((await Sh("pm list packages --user 0")).Out);
            thirdParty = ParsePkgs((await Sh("pm list packages -3 --user 0")).Out);
            disabled = ParsePkgs((await Sh("pm list packages -d --user 0")).Out);
        }

        async Task ConnectAndScan()
        {
            Status("Подключаюсь…", Theme.Accent);
            if (!await Connect(false)) return;
            string model = (await Sh("getprop ro.product.model", 10000)).Out;
            string ver = (await Sh("getprop ro.build.version.release", 10000)).Out;
            string ser = Regex.Replace((await Sh("getprop ro.serialno", 10000)).Out, @"[^\w-]", "");
            if (ser != "") serial = ser;
            int mem = await MemAvailMB();
            await ReadPackages();
            if (installed.Count < 20)
            {
                target = null;
                Status("Подключено, но список приложений не прочитался.", Theme.Err);
                Msg("Не удалось получить список приложений. Переподключитесь и попробуйте снова.", MessageBoxIcon.Warning);
                return;
            }
            beforeMem = mem; beforeCount = installed.Count;
            if (!model.StartsWith("MiTV"))
                Msg("Модель ТВ: «" + model + "».\nПрограмма сделана для Xiaomi TV A Pro (Google TV). Будут показаны только найденные на этом ТВ приложения, но будьте внимательнее с галочками.", MessageBoxIcon.Warning);
            FillTree();
            Status("Подключено: " + model + ", Android " + ver + ". Свободно ОЗУ ≈ " + mem + " МБ, приложений: " + installed.Count + ".", Theme.Ok);
            SetPill("подключено " + target, Theme.Ok);
        }

        // ------------------------------------------------------------------ дерево
        void FillTree()
        {
            syncing = true;
            tree.BeginUpdate();
            tree.Nodes.Clear();
            foreach (var g in Groups)
            {
                var present = g.Pkgs.Where(p => installed.Contains(Id(p)) && !IsProtected(Id(p))).ToList();
                if (present.Count == 0) continue;
                var gn = new TreeNode(g.Name + "   " + present.Count) { Tag = new[] { "group", g.Desc }, ToolTipText = g.Desc };
                foreach (var p in present)
                {
                    string label = PLabel(p);
                    if (thirdParty.Contains(Id(p))) label += "   · вернуть только из Google Play";
                    if (disabled.Contains(Id(p))) label += "   · уже отключено";
                    var n = new TreeNode(label) { Tag = new[] { Id(p), g.Desc + "\n" + Id(p) }, ToolTipText = Id(p) };
                    n.Checked = g.Default || Id(p) == "com.amazon.amazonvideo.livingroom";
                    gn.Nodes.Add(n);
                }
                gn.Checked = gn.Nodes.Cast<TreeNode>().All(x => x.Checked);
                tree.Nodes.Add(gn);
            }
            tree.ExpandAll();
            tree.EndUpdate();
            if (tree.Nodes.Count > 0) tree.Nodes[0].EnsureVisible();
            syncing = false;
            descLbl.Text = "Наведите на группу или выберите строку — здесь появится описание.";
        }

        void OnAfterCheck(object s, TreeViewEventArgs e)
        {
            if (syncing) return;
            syncing = true;
            try
            {
                var tag = e.Node.Tag as string[];
                if (tag != null && tag[0] == "group") foreach (TreeNode c in e.Node.Nodes) c.Checked = e.Node.Checked;
                else if (e.Node.Parent != null) e.Node.Parent.Checked = e.Node.Parent.Nodes.Cast<TreeNode>().All(x => x.Checked);
            }
            finally { syncing = false; }
        }

        List<string> CheckedPkgs()
        {
            var l = new List<string>();
            foreach (TreeNode g in tree.Nodes) foreach (TreeNode n in g.Nodes) if (n.Checked) l.Add(((string[])n.Tag)[0]);
            return l.Where(p => !IsProtected(p)).ToList();
        }

        // ------------------------------------------------------------------ очистка
        static bool LooksDisconnected(AdbResult r)
        {
            return r.TimedOut || Regex.IsMatch(r.Out, @"device offline|not found|no devices|error: closed|cannot connect");
        }

        async Task Clean()
        {
            if (target == null) { Msg("Сначала подключитесь к телевизору (шаг 1)."); return; }
            var pkgs = CheckedPkgs();
            if (pkgs.Count == 0 && !animChk.Checked && !broChk.Checked) { Msg("Ничего не отмечено."); return; }
            string q = "Будет удалено приложений: " + pkgs.Count + ".\n";
            if (animChk.Checked) q += "Анимации будут ускорены в 2 раза.\n";
            q += "\nГлавный экран, Google Play, YouTube, Chromecast, голосовой поиск, пульт и настройки не затрагиваются.\nВсё удалённое возвращается кнопкой «Вернуть всё».\n\nПродолжить?";
            if (!Ask(q)) return;
            if (!await EnsureConnected()) { Msg("Нет связи с ТВ. Подключитесь заново."); return; }

            string backup = Path.Combine(DataDir, "backup_" + serial + "_" + DateTime.Now.ToString("yyyyMMdd_HHmmss") + ".txt");
            int removed = 0, disabledN = 0, skipped = 0, failed = 0, i = 0;
            foreach (var p in pkgs)
            {
                Status("Удаляю " + p + "…", Theme.Accent);
                var r = await Sh("pm uninstall --user 0 " + p, 40000);
                if (LooksDisconnected(r))
                {
                    if (await EnsureConnected()) r = await Sh("pm uninstall --user 0 " + p, 40000);
                    else
                    {
                        Status("Связь с ТВ потеряна — процесс остановлен.", Theme.Err);
                        Msg("Связь с телевизором пропала. Сделано: удалено " + removed + ", отключено " + disabledN + ".\n\nНичего не повреждено. Подключитесь заново и нажмите «Очистить» ещё раз — уже удалённое будет пропущено.", MessageBoxIcon.Warning);
                        SetPill("нет связи", Theme.Err);
                        target = null;
                        return;
                    }
                }
                string method;
                if (r.Out.Contains("Success")) { method = "uninstalled"; removed++; }
                else if (r.Out.Contains("not installed")) { method = "skipped"; skipped++; }
                else
                {
                    var d = await Sh("pm disable-user --user 0 " + p, 30000);
                    if (d.Out.Contains("disabled")) { method = "disabled"; disabledN++; } else { method = "failed"; failed++; }
                }
                try { File.AppendAllText(backup, p + "\t" + method + Environment.NewLine, Encoding.UTF8); } catch { }
                Log(p + " → " + method);
                progress.Value = ++i / (double)Math.Max(1, pkgs.Count);
            }

            if (animChk.Checked)
            {
                Status("Ускоряю анимации…", Theme.Accent);
                foreach (var k in new[] { "window_animation_scale", "transition_animation_scale", "animator_duration_scale" })
                    await Sh("settings put global " + k + " 0.5", 10000);
            }
            if (broChk.Checked && !installed.Contains("com.phlox.tvwebbrowser"))
                await Sh("am start -a android.intent.action.VIEW -d 'market://details?id=com.phlox.tvwebbrowser'", 15000);

            Status("Считаю результат…", Theme.Accent);
            await Task.Delay(3000);
            int after = await MemAvailMB();
            await ReadPackages();
            FillTree();

            string memLine = (beforeMem > 0 && after > 0)
                ? "Свободная ОЗУ: было ≈ " + beforeMem + " МБ → стало ≈ " + after + " МБ (точнее — после перезагрузки ТВ)"
                : "Свободную ОЗУ измерить не удалось.";
            string rep = "Готово!\n\n" +
                "Удалено: " + removed + "\nОтключено: " + disabledN + "\nУже не было: " + skipped + "\nНе получилось: " + failed + "\n" +
                "Приложений: было " + beforeCount + " → стало " + installed.Count + "\n" + memLine + "\n\n" +
                "Совет: на ТВ откройте Настройки → Аккаунты и вход → ваш аккаунт → «Только приложения».\nРекомендации и реклама исчезнут с главного экрана, Google Play останется." +
                (broChk.Checked && !installed.Contains("com.phlox.tvwebbrowser") ? "\n\nНа ТВ открыта страница TV Bro — нажмите «Установить»." : "");
            Status("Готово: удалено " + removed + ", отключено " + disabledN + ".", Theme.Ok);
            Msg(rep);
        }

        // ------------------------------------------------------------------ восстановление
        async Task Restore()
        {
            if (target == null) { Msg("Сначала подключитесь к телевизору (шаг 1)."); return; }
            if (!Ask("Вернуть все приложения, которые эта программа умеет удалять, и обычную скорость анимаций?")) return;
            if (!await EnsureConnected()) { Msg("Нет связи с ТВ. Подключитесь заново."); return; }
            await ReadPackages();
            var all = new HashSet<string>(Groups.SelectMany(g => g.Pkgs.Select(p => Id(p))));
            try
            {
                foreach (var f in Directory.GetFiles(DataDir, "backup_*.txt"))
                    foreach (var l in File.ReadAllLines(f)) { var id = l.Split('\t')[0].Trim(); if (id != "") all.Add(id); }
            }
            catch { }
            var todo = all.Where(p => !installed.Contains(p) || disabled.Contains(p)).ToList();
            int ok = 0, i = 0; var playOnly = new List<string>();
            foreach (var p in todo)
            {
                Status("Возвращаю " + p + "…", Theme.Accent);
                if (disabled.Contains(p))
                {
                    var r = await Sh("pm enable " + p, 20000);
                    if (r.Out.Contains("enabled")) ok++;
                }
                else
                {
                    var r = await Sh("cmd package install-existing --user 0 " + p, 40000);
                    if (r.Out.Contains("installed for user")) ok++; else playOnly.Add(p);
                }
                progress.Value = ++i / (double)Math.Max(1, todo.Count);
            }
            foreach (var k in new[] { "window_animation_scale", "transition_animation_scale", "animator_duration_scale" })
                await Sh("settings put global " + k + " 1", 10000);
            await ReadPackages(); FillTree();
            string msg = "Возвращено: " + ok + ". Анимации — обычные.";
            var known = new[] { "com.netflix.ninja", "com.spotify.tv.android", "com.megogo.application", "com.tvp.vodtv.tv", "pl.tvn.player.tv", "com.tcl.browser",
                                "com.mitv.tvhome.atv", "com.mitv.tvhome.mitvplus", "com.mitv.tvhome.michannel", "com.mitv.tvhome.oemtab", "com.xiaomi.mitv.tvmanager" };
            var play = playOnly.Where(p => known.Contains(p)).ToList();
            if (play.Count > 0) msg += "\n\nЕсли эти приложения были на ТВ, их нужно установить из Google Play:\n" + string.Join("\n", play);
            Status("Восстановление завершено.", Theme.Ok);
            Msg(msg);
        }

        async Task Reboot()
        {
            if (target == null) { Msg("Сначала подключитесь к телевизору."); return; }
            if (!Ask("Перезагрузить телевизор?\n\nПосле перезагрузки «Беспроводная отладка» обычно выключается, а порт меняется — для нового подключения включите её снова на ТВ.")) return;
            await Adb(15000, "reboot");
            target = null;
            SetPill("не подключено", Theme.Muted);
            Status("ТВ перезагружается. Для нового подключения снова включите отладку на ТВ.", Theme.Warn);
        }

        void ShowHelp()
        {
            using (var f = new HelpForm(DataDir)) f.ShowDialog(this);
        }
    }


    // Пошаговая помощь: один шаг на экран, «Назад» / «Далее»
    class HelpForm : Form
    {
        static int D(int v) { return (int)Math.Round(v * Ui.S); }

        readonly string[][] steps;
        int idx;
        Label stepLbl, titleLbl, bodyLbl;
        FlatBtn back, next;
        Control dots;

        public HelpForm(string dataDir)
        {
            steps = new[]
            {
                new[] { "Что делает эта программа",
                    "TV Cleaner по Wi-Fi удаляет с телевизора рекламу и сервисы Xiaomi, телеметрию и лишние приложения. Из-за них Google TV тормозит.\n\n" +
                    "Главный экран, Google Play, YouTube, Chromecast, голосовой поиск, пульт и настройки программа не трогает никогда.\n\n" +
                    "Всё удалённое возвращается одной кнопкой «Вернуть всё».\n\n" +
                    "Понадобятся: телевизор, пульт и этот ноутбук в одной сети Wi-Fi. Займёт минут 10." },
                new[] { "Включите режим разработчика на ТВ",
                    "1. На пульте откройте Настройки (значок шестерёнки).\n" +
                    "2. Система → Сведения.\n" +
                    "3. Найдите строку «Сборка Android TV OS» и нажмите на неё 7 раз подряд.\n\n" +
                    "Появится надпись «Вы стали разработчиком». Это безопасно: просто открывается скрытое меню настроек." },
                new[] { "Включите беспроводную отладку",
                    "1. Вернитесь в Настройки → Система → Для разработчиков.\n" +
                    "2. Включите «Отладка по USB».\n" +
                    "3. Включите «Беспроводная отладка» и подтвердите.\n\n" +
                    "Важно: ноутбук должен быть в той же Wi-Fi-сети, что и ТВ. Гостевая сеть не подойдёт, VPN на ноутбуке лучше выключить.\n\n" +
                    "После перезагрузки ТВ беспроводная отладка часто выключается сама. Тогда включите её снова." },
                new[] { "Узнайте адрес телевизора",
                    "Откройте пункт «Беспроводная отладка» (нажмите на само название).\n\n" +
                    "Вверху написано «IP-адрес и порт», например 192.168.0.87:44425.\n" +
                    "• 192.168.0.87 впишите в поле «IP телевизора»;\n" +
                    "• 44425 впишите в поле «Порт подключения».\n\n" +
                    "Можно сначала нажать «Найти»: программа попробует найти ТВ сама. Если не нашла, впишите вручную." },
                new[] { "Сопряжение (только в первый раз)",
                    "Это нужно один раз для каждого ноутбука.\n\n" +
                    "1. На ТВ в «Беспроводной отладке» выберите «Сопряжение устройства с кодом».\n" +
                    "2. Появятся 6-значный код и ещё один адрес, например 192.168.0.87:37115.\n" +
                    "3. В программе впишите 37115 в «Порт сопряжения», код — в поле «Код».\n" +
                    "4. Нажмите «Сопряжение».\n\n" +
                    "Порт сопряжения и порт подключения — разные числа, не перепутайте. Код действует недолго: если не прошло, откройте окно с кодом заново." },
                new[] { "Подключение",
                    "1. Нажмите «Подключить».\n" +
                    "2. На экране ТВ появится «Разрешить отладку?». Отметьте «Всегда разрешать с этого компьютера» и нажмите ОК.\n\n" +
                    "Справа вверху загорится зелёное «подключено», и в разделе «Что удалить» появится список.\n\n" +
                    "Не подключается? Проверьте, что ТВ не в режиме ожидания, отладка включена и порт тот, что сейчас на экране ТВ." },
                new[] { "Выберите, что удалить",
                    "Безопасные группы уже отмечены: реклама и телеметрия Xiaomi, лишнее от Google, Prime Video.\n\n" +
                    "Остальное отмечайте, только если точно не пользуетесь:\n" +
                    "• Медиа Xiaomi — без него не откроются флешки;\n" +
                    "• Тюнеры — без них не будет эфирного ТВ с антенны;\n" +
                    "• AirPlay — трансляция с iPhone;\n" +
                    "• Предустановленные приложения — Netflix, Spotify и другие.\n\n" +
                    "Выберите строку, и внизу появится её описание." },
                new[] { "Очистка",
                    "1. Нажмите «Очистить» и подтвердите.\n" +
                    "2. Дождитесь конца синей полоски, обычно это меньше минуты.\n" +
                    "3. Программа покажет, сколько удалено и сколько освободилось памяти.\n\n" +
                    "Если связь пропадёт посередине, ничего страшного: подключитесь заново и снова нажмите «Очистить». Уже удалённое программа пропустит.\n\n" +
                    "Желательно перезагрузить ТВ (кнопка «Перезагрузить ТВ»)." },
                new[] { "Последний штрих на телевизоре",
                    "Пультом откройте Настройки → Аккаунты и вход → ваш аккаунт Google → включите «Только приложения».\n\n" +
                    "С главного экрана исчезнут рекомендации и реклама, останутся только ваши приложения. Google Play продолжит работать.\n\n" +
                    "Если отмечали TV Bro, на ТВ откроется его страница в Google Play: нажмите «Установить». Это удобный браузер для пульта." },
                new[] { "Если что-то пошло не так",
                    "• Пропало нужное приложение: подключитесь и нажмите «Вернуть всё», или установите его из Google Play.\n\n" +
                    "• Не подключается после перезагрузки ТВ: снова включите «Беспроводную отладку», порт будет новый.\n\n" +
                    "• Чёрный экран или не открываются настройки: нажмите кнопку микрофона на пульте и скажите «Открой настройки».\n\n" +
                    "• Ничего не помогает: сброс к заводским. Выньте вилку на 10 секунд, зажмите на пульте OK + Назад, вставьте вилку и держите до появления меню → Wipe data / Factory reset.\n\n" +
                    "Журнал работы: " + dataDir },
            };

            Text = "Пошаговая помощь";
            Font = Theme.Base;
            BackColor = Color.White;
            ForeColor = Theme.Text;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false; MinimizeBox = false; ShowInTaskbar = false;
            StartPosition = FormStartPosition.CenterParent;
            AutoScaleMode = AutoScaleMode.None;
            ClientSize = new Size(D(640), D(540));

            stepLbl = new Label { Location = new Point(D(32), D(28)), AutoSize = true, Font = Theme.Small, ForeColor = Theme.Accent };
            titleLbl = new Label { Location = new Point(D(32), D(52)), Size = new Size(D(576), D(40)), Font = Theme.Title, ForeColor = Theme.Text };
            bodyLbl = new Label { Location = new Point(D(32), D(108)), Size = new Size(D(576), D(340)), Font = Theme.Base, ForeColor = Theme.Text };
            var line = new Panel { Location = new Point(0, D(460)), Size = new Size(D(640), 1), BackColor = Theme.Line };
            dots = new DotBar(this) { Location = new Point(D(32), D(488)), Size = new Size(D(260), D(16)) };
            back = new FlatBtn("Назад", false) { Width = D(110), Location = new Point(D(386), D(478)) };
            next = new FlatBtn("Далее", true) { Width = D(110), Location = new Point(D(504), D(478)) };
            Controls.AddRange(new Control[] { stepLbl, titleLbl, bodyLbl, line, dots, back, next });

            back.Click += delegate { if (idx > 0) { idx--; Render(); } };
            next.Click += delegate { if (idx < steps.Length - 1) { idx++; Render(); } else Close(); };
            KeyPreview = true;
            KeyDown += delegate(object s, KeyEventArgs e)
            {
                if (e.KeyCode == Keys.Right) next.PerformClick();
                if (e.KeyCode == Keys.Left) back.PerformClick();
                if (e.KeyCode == Keys.Escape) Close();
            };
            Render();
        }

        public int Index { get { return idx; } }
        public int Count { get { return steps.Length; } }

        void Render()
        {
            stepLbl.Text = "ШАГ " + (idx + 1) + " ИЗ " + steps.Length;
            titleLbl.Text = steps[idx][0];
            bodyLbl.Text = steps[idx][1];
            back.Visible = idx > 0;
            next.Text = idx == steps.Length - 1 ? "Готово" : "Далее";
            dots.Invalidate();
            next.Focus();
        }

        class DotBar : Control
        {
            readonly HelpForm owner;
            public DotBar(HelpForm o) { owner = o; DoubleBuffered = true; BackColor = Color.White; }
            protected override void OnPaint(PaintEventArgs e)
            {
                e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                int d = D(8), gap = D(10), x = 0, y = (Height - d) / 2;
                for (int i = 0; i < owner.Count; i++)
                {
                    bool cur = i == owner.Index;
                    int w = cur ? D(22) : d;
                    using (var b = new SolidBrush(cur ? Theme.Accent : (i < owner.Index ? Color.FromArgb(160, 196, 245) : Theme.Line)))
                    using (var path = Card.Round(new Rectangle(x, y, w, d), d / 2))
                        e.Graphics.FillPath(b, path);
                    x += w + gap;
                }
            }
        }
    }

    static class Program
    {
        [STAThread]
        static void Main()
        {
            try { SetProcessDPIAware(); } catch { }
            try { using (var g = Graphics.FromHwnd(IntPtr.Zero)) Ui.S = Math.Max(1f, g.DpiX / 96f); } catch { }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm());
        }
        [System.Runtime.InteropServices.DllImport("user32.dll")]
        static extern bool SetProcessDPIAware();
    }
}
