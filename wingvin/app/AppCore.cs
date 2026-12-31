// ReVISE Desktop App — pure backend logic (C# 5 compatible for built-in .NET Framework 4.8 csc.exe).
// Zero WPF/UI dependencies so every method can be unit-tested headlessly via test-app.ps1.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;

namespace ReVISEApp
{
    public enum ModStatus
    {
        Ready,
        NeedsAttention,
        DoesNotWorkYet
    }

    public enum ModCategory
    {
        Plugin,
        Early,
        Script,
        Package,
        Outfitters,
        WingVInMod
    }

    public sealed class LibraryInfo
    {
        public bool ValidPe;
        public List<string> Exports = new List<string>();
        public List<string> Needs = new List<string>();
        public bool LateViceHook;
        public bool HookApi;
        public bool UsesD3D12;
        public bool UsesScriptHookV;
        public bool IsVisePlugin;
        public bool IsShviPlugin;
        public bool IsViceHookPlugin;
        public bool IsWingVInMod;
    }

    public sealed class ModEntry
    {
        public string Id;
        public string Name;
        public string Version;
        public ModCategory Category;
        public string CategoryLabel;
        public string PrimaryPath;
        public string FolderPath;
        public bool Enabled;
        public ModStatus Status;
        public string StatusLabel;
        public string Reason;
        public string Description;
        public string LastRunNote;
        public bool HasSettings;
        public bool CanToggle;
        public bool CanRemove;
        public bool NeedsOutfittersSetup;
        public bool MisplacedInEarly;
        public string WingVInModId;
    }

    public sealed class LastRunSummary
    {
        public bool HasLog;
        public string LogPath;
        public string ReVISEVersion;
        public List<string> LoadedMods = new List<string>();
        public List<string> FailedMods = new List<string>();
        public List<string> Warnings = new List<string>();
        public List<string> Clashes = new List<string>();
        public List<string> Hitches = new List<string>();
        public int TotalHitchCount;
        public int SevereHitchCount;
        public Dictionary<string, int> ModLoadTimesMs = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        public Dictionary<string, string> PerModNote = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        public string RawLastRun;
    }

    public sealed class CrashAnalysis
    {
        public bool HasCrash;
        public string CrashFilePath;
        public DateTime CrashTime;
        public string LikelyModName;
        public string LikelyModPath;
        public string Summary;
        public string Excerpt;
    }

    public sealed class WingVInStatus
    {
        public string Folder;
        public bool Found;
        public bool Running;
        public string WingVInVersion;
        public string InstalledReVISEVersion;
        public string BundledReVISEVersion;
        public bool HasSavesBackup;
        public string LastBackupText;
        public bool HasBuiltInViseConflict;
        public string BuiltInViseNote;
    }

    public sealed class ScriptRunResult
    {
        public int ExitCode;
        public string Output;
    }

    public sealed class ReleaseInfo
    {
        public string Tag = "";
        public string Version = "";
        public string Title = "";
        public string Body = "";
        public string HtmlUrl = "";
        public long AssetSizeBytes = 0;
        public bool IsPrerelease = false;
    }

    public static class AppCore
    {
        public const string GitHubReleasesApi = "https://api.github.com/repos/j5bak928-a11y/ReVise/releases/latest";
        public const string GitHubReleasesListApi = "https://api.github.com/repos/j5bak928-a11y/ReVise/releases?per_page=15";
        public const string GitHubBugFormUrl = "https://github.com/j5bak928-a11y/ReVise/issues/new?template=bug_report.yml";

        private static readonly HashSet<string> BuiltInLibs = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            "vise-luau", "vise-menu", "vise-vfs", "vise-textures", "vise-console", "vise-mnk", "vise_core", "ViceHook", "ScriptHookVI"
        };

        private static readonly HashSet<string> RuntimeHelperDlls = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            "uikit", "libcrypto-3", "libffi-8", "libssl-3", "python3", "python312", "sqlite3",
            "vcruntime140", "vcruntime140_1", "msvcp140", "concrt140", "vcomp140", "sdl3"
        };

        public static string GetBundledViseDir(string appDir)
        {
            if (string.IsNullOrEmpty(appDir)) return null;
            string direct = Path.Combine(appDir, "vise");
            if (File.Exists(Path.Combine(direct, "vise.dll"))) return direct;
            if (File.Exists(Path.Combine(appDir, "vise.dll"))) return appDir;
            return null;
        }

        public static string ReadModTomlVersion(string viseDir)
        {
            if (string.IsNullOrEmpty(viseDir)) return null;
            string toml = Path.Combine(viseDir, "mod.toml");
            if (!File.Exists(toml)) return null;
            try
            {
                string text = File.ReadAllText(toml);
                Match m = Regex.Match(text, @"(?m)^\s*version\s*=\s*""(\d+\.\d+\.\d+)");
                return m.Success ? m.Groups[1].Value : null;
            }
            catch
            {
                return null;
            }
        }

        public static bool IsValidWingVInFolder(string path)
        {
            return !string.IsNullOrEmpty(path) && File.Exists(Path.Combine(path, "WingVIn.exe"));
        }

        public static List<string> FindRunningWingVInFolders()
        {
            List<string> list = new List<string>();
            try
            {
                Process[] procs = Process.GetProcessesByName("WingVIn");
                foreach (Process p in procs)
                {
                    try
                    {
                        string path = p.MainModule != null ? p.MainModule.FileName : null;
                        if (!string.IsNullOrEmpty(path))
                        {
                            string dir = Path.GetDirectoryName(path);
                            if (IsValidWingVInFolder(dir) && !list.Any(x => string.Equals(x, dir, StringComparison.OrdinalIgnoreCase)))
                                list.Add(dir);
                        }
                    }
                    catch { }
                    finally { p.Dispose(); }
                }
            }
            catch { }
            return list;
        }

        public static List<string> FindWingVInFolders(string appDir)
        {
            List<string> found = new List<string>();
            Action<string> add = delegate(string p)
            {
                if (!IsValidWingVInFolder(p)) return;
                string full = Path.GetFullPath(p).TrimEnd('\\');
                if (!found.Any(x => string.Equals(x, full, StringComparison.OrdinalIgnoreCase)))
                    found.Add(full);
            };

            // 1. Walk up from app folder
            string up = appDir;
            for (int i = 0; i < 5 && !string.IsNullOrEmpty(up); i++)
            {
                add(up);
                up = Path.GetDirectoryName(up);
            }

            // 2. Running WingVIn
            foreach (string r in FindRunningWingVInFolders()) add(r);

            // 3. Common user folders (shallow search so startup stays instant)
            List<string> roots = new List<string>();
            string profile = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
            if (!string.IsNullOrEmpty(profile))
            {
                roots.Add(Path.Combine(profile, "Downloads"));
                roots.Add(Path.Combine(profile, "Desktop"));
                roots.Add(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments));
            }
            try
            {
                foreach (DriveInfo d in DriveInfo.GetDrives())
                {
                    if (d.DriveType != DriveType.Fixed || !d.IsReady) continue;
                    string r = d.RootDirectory.FullName;
                    roots.Add(r);
                    roots.Add(Path.Combine(r, "Games"));
                    roots.Add(Path.Combine(r, "WingVIn"));
                    roots.Add(Path.Combine(r, "Mods"));
                }
            }
            catch { }

            List<FileInfo> hits = new List<FileInfo>();
            foreach (string r in roots.Distinct(StringComparer.OrdinalIgnoreCase))
            {
                if (string.IsNullOrEmpty(r) || !Directory.Exists(r)) continue;
                int depth = r.Length <= 3 ? 1 : 2;
                SearchWingVInExe(r, depth, hits);
            }
            foreach (FileInfo fi in hits.OrderByDescending(f => f.LastWriteTimeUtc))
            {
                add(fi.DirectoryName);
            }
            return found;
        }

        private static void SearchWingVInExe(string dir, int depth, List<FileInfo> hits)
        {
            try
            {
                string exe = Path.Combine(dir, "WingVIn.exe");
                if (File.Exists(exe)) hits.Add(new FileInfo(exe));
                if (depth <= 0) return;
                foreach (string sub in Directory.GetDirectories(dir))
                {
                    string name = Path.GetFileName(sub);
                    if (string.IsNullOrEmpty(name) || name.StartsWith(".") || name.Equals("Windows", StringComparison.OrdinalIgnoreCase) ||
                        name.Equals("Program Files", StringComparison.OrdinalIgnoreCase) || name.Equals("Program Files (x86)", StringComparison.OrdinalIgnoreCase) ||
                        name.Equals("$Recycle.Bin", StringComparison.OrdinalIgnoreCase))
                        continue;
                    SearchWingVInExe(sub, depth - 1, hits);
                }
            }
            catch { }
        }

        public static WingVInStatus InspectWingVIn(string folder, string appDir)
        {
            WingVInStatus st = new WingVInStatus();
            string bundled = GetBundledViseDir(appDir);
            st.BundledReVISEVersion = ReadModTomlVersion(bundled);
            if (!IsValidWingVInFolder(folder))
            {
                st.Found = false;
                return st;
            }
            st.Found = true;
            st.Folder = Path.GetFullPath(folder).TrimEnd('\\');
            st.Running = FindRunningWingVInFolders().Any(x => string.Equals(x, st.Folder, StringComparison.OrdinalIgnoreCase));
            st.InstalledReVISEVersion = ReadModTomlVersion(Path.Combine(st.Folder, @"mods\vise"));

            // Check WingVIn 0.1.22+ built-in VISE double-load conflict (another enabled mod declaring id = "vise")
            try
            {
                string modsDir = Path.Combine(st.Folder, "mods");
                string stateFile = Path.Combine(modsDir, @".pengvin\state.toml");
                string stateText = File.Exists(stateFile) ? File.ReadAllText(stateFile) : "";
                bool viseOn = Regex.IsMatch(stateText, @"(?m)^\s*""?vise""?\s*=\s*true\b");
                if (viseOn && Directory.Exists(modsDir))
                {
                    foreach (string dir in Directory.GetDirectories(modsDir))
                    {
                        string folderName = Path.GetFileName(dir);
                        if (string.IsNullOrEmpty(folderName) || folderName.StartsWith(".") ||
                            folderName.Equals("vise", StringComparison.OrdinalIgnoreCase))
                            continue;
                        string toml = Path.Combine(dir, "mod.toml");
                        if (!File.Exists(toml)) continue;
                        string t = File.ReadAllText(toml);
                        bool declaresVise = Regex.IsMatch(t, @"(?m)^\s*id\s*=\s*""vise""");
                        bool otherOn = Regex.IsMatch(stateText, @"(?m)^\s*""?" + Regex.Escape(folderName) + @"""?\s*=\s*true\b");
                        if (declaresVise && otherOn)
                        {
                            st.HasBuiltInViseConflict = true;
                            st.BuiltInViseNote = "Another VISE mod ('" + folderName + "') is enabled alongside ReVISE. Turn one off so mods do not load twice.";
                            break;
                        }
                    }
                }
            }
            catch { }

            // Read WingVIn version from newest log if available
            string logsDir = Path.Combine(st.Folder, "logs");
            if (Directory.Exists(logsDir))
            {
                try
                {
                    FileInfo newest = new DirectoryInfo(logsDir).GetFiles("*.log")
                        .OrderByDescending(f => f.LastWriteTimeUtc).FirstOrDefault();
                    if (newest != null)
                    {
                        string head = ReadSafeHead(newest.FullName, 8192);
                        Match wm = Regex.Match(head, @"(?m)^WingVIn\s+version=([^\s]+)");
                        if (wm.Success) st.WingVInVersion = wm.Groups[1].Value;
                    }
                }
                catch { }
            }

            // Check saves backup folder
            string backupRoot = Path.Combine(st.Folder, @"mods\.pengvin\data\vise\saves-backup");
            if (Directory.Exists(backupRoot))
            {
                try
                {
                    DirectoryInfo latest = new DirectoryInfo(backupRoot).GetDirectories()
                        .OrderByDescending(d => d.LastWriteTimeUtc).FirstOrDefault();
                    if (latest != null)
                    {
                        st.HasSavesBackup = true;
                        st.LastBackupText = "Saves backed up";
                    }
                }
                catch { }
            }
            if (!st.HasSavesBackup)
            {
                st.LastBackupText = st.Running ? "Running" : "Closed";
            }
            else
            {
                st.LastBackupText = "Saves backed up • " + (st.Running ? "Running" : "Closed");
            }
            return st;
        }

        public static LibraryInfo InspectLibrary(string path)
        {
            LibraryInfo info = new LibraryInfo();
            if (string.IsNullOrEmpty(path) || !File.Exists(path)) return info;
            try
            {
                byte[] b = File.ReadAllBytes(path);
                if (b.Length < 512 || BitConverter.ToUInt16(b, 0) != 0x5A4D) return info;
                int pe = BitConverter.ToInt32(b, 60);
                if (pe < 0 || pe + 24 > b.Length) return info;
                if (BitConverter.ToUInt32(b, pe) != 0x4550 || BitConverter.ToUInt16(b, pe + 4) != 0x8664) return info;
                int numSections = BitConverter.ToUInt16(b, pe + 6);
                int optSize = BitConverter.ToUInt16(b, pe + 20);
                int optional = pe + 24;
                int firstSec = optional + optSize;
                if (firstSec + 40 * numSections > b.Length) return info;

                uint[][] sections = new uint[numSections][];
                for (int i = 0; i < numSections; i++)
                {
                    int s = firstSec + 40 * i;
                    sections[i] = new uint[]
                    {
                        BitConverter.ToUInt32(b, s + 12),
                        Math.Max(BitConverter.ToUInt32(b, s + 8), BitConverter.ToUInt32(b, s + 16)),
                        BitConverter.ToUInt32(b, s + 20)
                    };
                }

                Func<uint, int> rvaToOff = delegate(uint rva)
                {
                    for (int i = 0; i < sections.Length; i++)
                    {
                        uint va = sections[i][0];
                        uint sz = sections[i][1];
                        if (rva >= va && rva < va + sz)
                            return (int)(rva - va + sections[i][2]);
                    }
                    return -1;
                };

                Func<int, string> readCstr = delegate(int off)
                {
                    if (off < 0 || off >= b.Length) return "";
                    int end = Array.IndexOf<byte>(b, 0, off);
                    if (end < 0) end = b.Length;
                    return Encoding.ASCII.GetString(b, off, end - off);
                };

                info.ValidPe = true;

                // Exports (directory 0)
                if (optional + 116 <= b.Length)
                {
                    uint expRva = BitConverter.ToUInt32(b, optional + 112);
                    if (expRva != 0)
                    {
                        int e = rvaToOff(expRva);
                        if (e >= 0 && e + 36 <= b.Length)
                        {
                            uint count = BitConverter.ToUInt32(b, e + 24);
                            int namesOff = rvaToOff(BitConverter.ToUInt32(b, e + 32));
                            if (namesOff >= 0)
                            {
                                for (uint i = 0; i < count && i < 4096; i++)
                                {
                                    int pos = namesOff + (int)(4 * i);
                                    if (pos + 4 > b.Length) break;
                                    int strOff = rvaToOff(BitConverter.ToUInt32(b, pos));
                                    if (strOff >= 0) info.Exports.Add(readCstr(strOff));
                                }
                            }
                        }
                    }
                }

                // Imports (directory 1)
                if (optional + 124 <= b.Length)
                {
                    uint impRva = BitConverter.ToUInt32(b, optional + 120);
                    if (impRva != 0)
                    {
                        int d = rvaToOff(impRva);
                        while (d >= 0 && d + 20 <= b.Length)
                        {
                            uint nameRva = BitConverter.ToUInt32(b, d + 12);
                            if (nameRva == 0) break;
                            int noff = rvaToOff(nameRva);
                            if (noff >= 0) info.Needs.Add(readCstr(noff));
                            d += 20;
                        }
                    }
                }

                // Delay-load imports (directory 13)
                if (optional + 220 <= b.Length && BitConverter.ToUInt32(b, optional + 108) > 13)
                {
                    uint dlyRva = BitConverter.ToUInt32(b, optional + 216);
                    if (dlyRva != 0)
                    {
                        ulong imgBase = BitConverter.ToUInt64(b, optional + 24);
                        int d = rvaToOff(dlyRva);
                        while (d >= 0 && d + 32 <= b.Length)
                        {
                            uint attr = BitConverter.ToUInt32(b, d);
                            uint nva = BitConverter.ToUInt32(b, d + 4);
                            if (nva == 0) break;
                            uint nrva = (attr & 1u) != 0 ? nva : (uint)((ulong)nva - imgBase);
                            int noff = rvaToOff(nrva);
                            if (noff >= 0) info.Needs.Add(readCstr(noff));
                            d += 32;
                        }
                    }
                }

                // Runtime string checks for dynamic ViceHook/D3D12 use
                string ascii = Encoding.ASCII.GetString(b);
                info.LateViceHook = Regex.IsMatch(ascii, @"(?i)(?<![A-Za-z0-9_])(ViceHook|vise_core)\.dll(?![A-Za-z0-9_])");
                if (!info.LateViceHook)
                {
                    string utf16 = Encoding.Unicode.GetString(b);
                    info.LateViceHook = Regex.IsMatch(utf16, @"(?i)(?<![A-Za-z0-9_])(ViceHook|vise_core)\.dll(?![A-Za-z0-9_])");
                }
                info.HookApi = Regex.IsMatch(ascii, @"(?<![A-Za-z0-9_])(scriptRegister|scriptRegisterAdditionalThread|nativeInit|keyboardHandlerRegister|presentCallbackRegister|vise_core_get_ui_bridge)(?![A-Za-z0-9_])");

                info.IsWingVInMod = info.Exports.Any(x => x == "pengvin_mod_entry");
                info.IsVisePlugin = info.Exports.Any(x => x == "vise_plugin_init");
                info.IsShviPlugin = info.Exports.Any(x => x == "shvi_plugin_load");
                info.IsViceHookPlugin = info.Needs.Any(x => x.Equals("ViceHook.dll", StringComparison.OrdinalIgnoreCase) || x.Equals("vise_core.dll", StringComparison.OrdinalIgnoreCase)) ||
                    (info.LateViceHook && (Path.GetExtension(path).Equals(".asi", StringComparison.OrdinalIgnoreCase) || info.HookApi)) ||
                    (Path.GetExtension(path).Equals(".asi", StringComparison.OrdinalIgnoreCase) && info.HookApi);

                info.UsesD3D12 = info.Needs.Any(x => x.Equals("d3d12.dll", StringComparison.OrdinalIgnoreCase)) ||
                    Regex.IsMatch(ascii, @"(?i)(?<![A-Za-z0-9_])(D3D12CreateDevice|ID3D12CommandQueue|kiero::init)(?![A-Za-z0-9_])");
                info.UsesScriptHookV = !info.IsShviPlugin &&
                    info.Needs.Any(x => Regex.IsMatch(x, @"^(ScriptHookV|Audacity)", RegexOptions.IgnoreCase));
            }
            catch { }
            return info;
        }

        public static string ReadSafeHead(string path, int maxBytes)
        {
            using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                int len = (int)Math.Min(fs.Length, maxBytes);
                byte[] buf = new byte[len];
                int read = fs.Read(buf, 0, len);
                return Encoding.UTF8.GetString(buf, 0, read);
            }
        }

        public static string ReadSafeTail(string path, int maxBytes)
        {
            using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                if (fs.Length > maxBytes) fs.Seek(fs.Length - maxBytes, SeekOrigin.Begin);
                int len = (int)(fs.Length - fs.Position);
                byte[] buf = new byte[len];
                int read = fs.Read(buf, 0, len);
                return Encoding.UTF8.GetString(buf, 0, read);
            }
        }

        public static LastRunSummary ParseLastRun(string wingvinFolder)
        {
            LastRunSummary res = new LastRunSummary();
            if (!IsValidWingVInFolder(wingvinFolder)) return res;
            string logPath = Path.Combine(wingvinFolder, @"mods\.pengvin\logs\vise.log");
            if (!File.Exists(logPath)) return res;
            res.HasLog = true;
            res.LogPath = logPath;

            try
            {
                string tail = ReadSafeTail(logPath, 2 * 1024 * 1024);
                MatchCollection hits = Regex.Matches(tail, @"(?m)^\[INFO\] (?:vise: mods that load before the game|VISE [0-9]+\.[0-9]+)");
                int start = 0;
                if (hits.Count > 0)
                {
                    start = hits[hits.Count - 1].Index;
                    if (hits.Count >= 2 &&
                        hits[hits.Count - 1].Value.Contains("VISE ") &&
                        hits[hits.Count - 2].Value.Contains("vise: mods that load") &&
                        (start - hits[hits.Count - 2].Index) < 8000)
                    {
                        start = hits[hits.Count - 2].Index;
                    }
                }
                string run = tail.Substring(start);
                res.RawLastRun = run;

                Match vm = Regex.Match(run, @"(?m)^\[INFO\] VISE ([0-9]+\.[0-9]+\.[0-9]+)");
                if (vm.Success) res.ReVISEVersion = vm.Groups[1].Value;

                HashSet<string> loadedSet = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                HashSet<string> failedSet = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                HashSet<string> clashSet = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                bool sawPengvinVise = Regex.IsMatch(run, @"1\.\d+\.\d+-pengvin\.\d+");
                bool sawRevise = Regex.IsMatch(run, @"(?m)^\[INFO\] VISE 0\.\d+\.\d+");
                if (sawPengvinVise && sawRevise)
                {
                    string dv = "Both WingVIn's built-in VISE and ReVISE appear in the last run log — turn one off so mods do not double-load.";
                    if (clashSet.Add(dv)) res.Clashes.Add(dv);
                }

                foreach (string rawLine in run.Split('\n'))
                {
                    string line = rawLine.TrimEnd('\r');
                    if (line.Length == 0) continue;

                    // Performance hitch / stutter reports
                    Match mHitch = Regex.Match(line, @"perf:\s*(\d+)\s+hitch\(es\)\s+since last report,\s*latest:\s*(.+)");
                    if (mHitch.Success)
                    {
                        int count = 0;
                        int.TryParse(mHitch.Groups[1].Value, out count);
                        res.TotalHitchCount += count;
                        string detail = mHitch.Groups[2].Value.Trim();
                        if (detail.StartsWith("severe", StringComparison.OrdinalIgnoreCase))
                            res.SevereHitchCount += count;
                        if (res.Hitches.Count < 8)
                            res.Hitches.Add(count + "x — " + detail);
                        continue;
                    }

                    // Code/hook clash lines
                    if (Regex.IsMatch(line, @"another mod has it|another mod changed|hook clash|already hooked|already taken", RegexOptions.IgnoreCase))
                    {
                        string cleaned = Regex.Replace(line, @"^\[(?:INFO|WARN|ERROR)\]\s*", "").Trim();
                        if (clashSet.Add(cleaned)) res.Clashes.Add(cleaned);
                    }

                    // Plugin loaded (with optional load time in ms)
                    Match mPlug = Regex.Match(line, @"loaded plugin '([^']+)'(?:[^(]*\((\d+)\s*ms\))?");
                    if (mPlug.Success)
                    {
                        string n = mPlug.Groups[1].Value;
                        int ms = 0;
                        bool hasMs = mPlug.Groups[2].Success && int.TryParse(mPlug.Groups[2].Value, out ms);
                        string note = hasMs ? ("Loaded last run (" + ms + " ms)") : "Loaded last run";
                        if (hasMs)
                        {
                            res.ModLoadTimesMs[n] = ms;
                            res.ModLoadTimesMs[Path.GetFileNameWithoutExtension(n)] = ms;
                        }
                        if (loadedSet.Add(n)) res.LoadedMods.Add(n);
                        res.PerModNote[Path.GetFileNameWithoutExtension(n)] = note;
                        res.PerModNote[n] = note;
                        continue;
                    }
                    Match mPlain = Regex.Match(line, @"loaded plain ASI '([^']+)'");
                    if (mPlain.Success)
                    {
                        string n = mPlain.Groups[1].Value;
                        if (loadedSet.Add(n)) res.LoadedMods.Add(n);
                        res.PerModNote[Path.GetFileNameWithoutExtension(n)] = "Loaded last run";
                        res.PerModNote[n] = "Loaded last run";
                        continue;
                    }
                    Match mEarly = Regex.Match(line, @"vise: early:\s*([^\s(]+)\s+loaded before the game starts(?:\s*\((\d+)\s*ms\))?");
                    if (mEarly.Success)
                    {
                        string n = mEarly.Groups[1].Value;
                        int ms = 0;
                        bool hasMs = mEarly.Groups[2].Success && int.TryParse(mEarly.Groups[2].Value, out ms);
                        string note = hasMs ? ("Loaded last run (" + ms + " ms)") : "Loaded last run";
                        if (hasMs)
                        {
                            res.ModLoadTimesMs[n] = ms;
                            res.ModLoadTimesMs[Path.GetFileNameWithoutExtension(n)] = ms;
                        }
                        if (loadedSet.Add(n)) res.LoadedMods.Add(n);
                        res.PerModNote[Path.GetFileNameWithoutExtension(n)] = note;
                        res.PerModNote[n] = note;
                        continue;
                    }
                    Match mScript = Regex.Match(line, @"Luau script '([^']+)' loaded \((\d+)\s*ms\)");
                    if (mScript.Success)
                    {
                        string n = mScript.Groups[1].Value;
                        int ms = 0;
                        if (int.TryParse(mScript.Groups[2].Value, out ms))
                        {
                            res.ModLoadTimesMs[n] = ms;
                            res.ModLoadTimesMs[Path.GetFileNameWithoutExtension(n)] = ms;
                        }
                        continue;
                    }
                    Match mFail = Regex.Match(line, @"\[ERROR\]\s+(?:plugin '([^']+)'|VISE ScriptHook-VI plugin '([^']+)'|vise: early: ([^\s:]+)):\s*(.+)");
                    if (mFail.Success)
                    {
                        string n = mFail.Groups[1].Success ? mFail.Groups[1].Value : (mFail.Groups[2].Success ? mFail.Groups[2].Value : mFail.Groups[3].Value);
                        string why = mFail.Groups[4].Value.Trim();
                        string entry = n + ": " + why;
                        if (failedSet.Add(entry)) res.FailedMods.Add(entry);
                        res.PerModNote[Path.GetFileNameWithoutExtension(n)] = "Failed: " + why;
                        res.PerModNote[n] = "Failed: " + why;
                        continue;
                    }
                    if (line.StartsWith("[ERROR] ") || line.Contains("faulted"))
                    {
                        res.Warnings.Add(line);
                    }
                }
            }
            catch { }
            return res;
        }

        public static List<ModEntry> ScanMods(string wingvinFolder, LastRunSummary lastRun)
        {
            List<ModEntry> list = new List<ModEntry>();
            if (!IsValidWingVInFolder(wingvinFolder)) return list;
            string modsDir = Path.Combine(wingvinFolder, "mods");
            string dataDir = Path.Combine(modsDir, @".pengvin\data\vise");
            string winDir = Path.Combine(modsDir, @"vise\windows");

            Dictionary<string, List<string>> seenStems = new Dictionary<string, List<string>>(StringComparer.OrdinalIgnoreCase);

            // 1. Check Leonida Outfitters (can live in mods/vise/windows or user-plugins/early)
            bool hasOwsAsi = File.Exists(Path.Combine(winDir, "WardrobeStudio.asi")) || File.Exists(Path.Combine(dataDir, @"user-plugins\WardrobeStudio.asi"));
            bool hasOwsArc = File.Exists(Path.Combine(winDir, "WardrobeStudioArchives.dll")) || File.Exists(Path.Combine(dataDir, @"early\WardrobeStudioArchives.dll"));
            bool hasOwsRpf = HasFiles(Path.Combine(winDir, "rpf")) || HasFiles(Path.Combine(dataDir, @"early\rpf"));
            bool hasOwsDisabled = File.Exists(Path.Combine(dataDir, @"user-plugins\disabled\WardrobeStudio.asi"));

            if (hasOwsAsi || hasOwsArc || hasOwsDisabled)
            {
                ModEntry ows = new ModEntry();
                ows.Id = "leonida-outfitters";
                ows.Name = "Leonida Outfitters";
                ows.Category = ModCategory.Outfitters;
                ows.CategoryLabel = "Apparel • Guided installer";
                ows.Enabled = hasOwsAsi || hasOwsArc;
                ows.PrimaryPath = File.Exists(Path.Combine(winDir, "WardrobeStudio.asi"))
                    ? Path.Combine(winDir, "WardrobeStudio.asi")
                    : (File.Exists(Path.Combine(dataDir, @"user-plugins\WardrobeStudio.asi"))
                        ? Path.Combine(dataDir, @"user-plugins\WardrobeStudio.asi")
                        : Path.Combine(dataDir, @"user-plugins\disabled\WardrobeStudio.asi"));
                ows.FolderPath = Path.GetDirectoryName(ows.PrimaryPath);
                ows.CanToggle = File.Exists(Path.Combine(dataDir, @"user-plugins\WardrobeStudio.asi")) || hasOwsDisabled;
                ows.CanRemove = false;
                if (hasOwsAsi && hasOwsArc && hasOwsRpf)
                {
                    ows.Status = ModStatus.Ready;
                    ows.StatusLabel = "Ready";
                    ows.Reason = "WardrobeStudio.asi, WardrobeStudioArchives.dll and rpf files are present.";
                }
                else
                {
                    ows.Status = ModStatus.NeedsAttention;
                    ows.StatusLabel = "Needs one more step";
                    ows.NeedsOutfittersSetup = true;
                    List<string> miss = new List<string>();
                    if (!hasOwsAsi) miss.Add("WardrobeStudio.asi");
                    if (!hasOwsArc) miss.Add("WardrobeStudioArchives.dll");
                    if (!hasOwsRpf) miss.Add("rpf folder");
                    ows.Reason = "Missing " + string.Join(", ", miss) + ". Run Outfitters setup.";
                }
                list.Add(ows);
            }

            // 2. Plugins (user-plugins + user-plugins/disabled)
            ScanLibraryFolder(Path.Combine(dataDir, "user-plugins"), true, ModCategory.Plugin, list, seenStems, lastRun);
            ScanLibraryFolder(Path.Combine(dataDir, @"user-plugins\disabled"), false, ModCategory.Plugin, list, seenStems, lastRun);

            // 3. Early mods (early + early/disabled)
            ScanLibraryFolder(Path.Combine(dataDir, "early"), true, ModCategory.Early, list, seenStems, lastRun);
            ScanLibraryFolder(Path.Combine(dataDir, @"early\disabled"), false, ModCategory.Early, list, seenStems, lastRun);

            // 4. Luau scripts (user-scripts + user-scripts/disabled)
            ScanScriptFolder(Path.Combine(dataDir, "user-scripts"), true, list, lastRun);
            ScanScriptFolder(Path.Combine(dataDir, @"user-scripts\disabled"), false, list, lastRun);

            // 5. VISE packages (packages + packages/disabled)
            ScanPackagesFolder(Path.Combine(dataDir, "packages"), true, list, lastRun);
            ScanPackagesFolder(Path.Combine(dataDir, @"packages\disabled"), false, list, lastRun);

            // 6. Other WingVIn native mods in mods/<id>/mod.toml (skipping vise itself)
            ScanWingVInMods(modsDir, list, seenStems);

            // 7. Detect clashes (Native Quit + Outfitters, or duplicate mod in early + user-plugins)
            bool owsActive = list.Any(m => m.Id == "leonida-outfitters" && m.Enabled);
            bool nativeQuitActive = list.Any(m => m.Enabled &&
                (string.Equals(m.WingVInModId, "native-quit", StringComparison.OrdinalIgnoreCase) ||
                 m.Name.IndexOf("NativeQuit", StringComparison.OrdinalIgnoreCase) >= 0 ||
                 m.Name.IndexOf("Native Quit", StringComparison.OrdinalIgnoreCase) >= 0));
            if (owsActive && nativeQuitActive && lastRun != null)
            {
                lastRun.Clashes.Add("Native Quit clashes with Leonida Outfitters (pressing A on Wardrobe Studio opens Exit Game).");
                foreach (ModEntry m in list.Where(x => x.Id == "leonida-outfitters"))
                {
                    if (m.Status == ModStatus.Ready)
                    {
                        m.Status = ModStatus.NeedsAttention;
                        m.StatusLabel = "Needs one more step";
                        m.Reason = "Clashes with Native Quit while both are turned on.";
                    }
                }
            }
            foreach (KeyValuePair<string, List<string>> kv in seenStems)
            {
                if (kv.Value.Count > 1 && lastRun != null)
                {
                    lastRun.Clashes.Add("Duplicate mod '" + kv.Key + "' found in: " + string.Join(" and ", kv.Value));
                }
            }

            // Detect hotkey clashes across mod .ini files (user-plugins and early)
            if (lastRun != null)
            {
                Dictionary<string, List<string>> hotkeys = new Dictionary<string, List<string>>(StringComparer.OrdinalIgnoreCase);
                string[] iniFolders = new string[] { Path.Combine(dataDir, "user-plugins"), Path.Combine(dataDir, "early") };
                foreach (string folder in iniFolders)
                {
                    if (!Directory.Exists(folder)) continue;
                    try
                    {
                        foreach (string ini in Directory.GetFiles(folder, "*.ini"))
                        {
                            string modName = Path.GetFileNameWithoutExtension(ini);
                            if (string.Equals(modName, "ViceHook", StringComparison.OrdinalIgnoreCase) ||
                                string.Equals(modName, "vise", StringComparison.OrdinalIgnoreCase))
                                continue;
                            foreach (string raw in File.ReadAllLines(ini))
                            {
                                string ln = raw.Trim();
                                if (ln.Length == 0 || ln.StartsWith("#") || ln.StartsWith(";") || ln.StartsWith("[")) continue;
                                int cmt = ln.IndexOfAny(new char[] { '#', ';' });
                                if (cmt >= 0) ln = ln.Substring(0, cmt).Trim();
                                Match mk = Regex.Match(ln, @"^(?:hotkey|menu_key|toggle_key|open_key|menu_hotkey)\s*=\s*(.+)$", RegexOptions.IgnoreCase);
                                if (!mk.Success) continue;
                                string val = mk.Groups[1].Value.Trim().ToUpperInvariant();
                                if (val.Length == 0 || val == "0" || val == "NONE" || val == "OFF" || val == "FALSE" || val == "0X0" || val == "0X00")
                                    continue;
                                List<string> owners;
                                if (!hotkeys.TryGetValue(val, out owners))
                                {
                                    owners = new List<string>();
                                    hotkeys[val] = owners;
                                }
                                if (!owners.Any(x => string.Equals(x, modName, StringComparison.OrdinalIgnoreCase)))
                                    owners.Add(modName);
                            }
                        }
                    }
                    catch { }
                }
                foreach (KeyValuePair<string, List<string>> hk in hotkeys)
                {
                    if (hk.Value.Count > 1)
                    {
                        string msg = "Same key (" + hk.Key + ") used by: " + string.Join(", ", hk.Value);
                        if (!lastRun.Clashes.Contains(msg))
                            lastRun.Clashes.Add(msg);
                    }
                }
            }

            return list.OrderBy(m => m.Status == ModStatus.Ready ? 0 : (m.Status == ModStatus.NeedsAttention ? 1 : 2))
                       .ThenBy(m => m.Name, StringComparer.OrdinalIgnoreCase)
                       .ToList();
        }

        private static bool HasFiles(string dir)
        {
            try
            {
                return Directory.Exists(dir) && Directory.EnumerateFiles(dir, "*", SearchOption.AllDirectories).Any();
            }
            catch { return false; }
        }

        private static string NiceModName(string stem)
        {
            if (string.IsNullOrEmpty(stem)) return stem;
            string s = stem.Replace('_', ' ').Replace('-', ' ');
            s = Regex.Replace(s, @"(?<=[a-z])(?=[A-Z])", " ");
            return CultureInfo.InvariantCulture.TextInfo.ToTitleCase(s.Trim());
        }

        private static void ScanLibraryFolder(string dir, bool enabled, ModCategory category,
            List<ModEntry> list, Dictionary<string, List<string>> seenStems, LastRunSummary lastRun)
        {
            if (!Directory.Exists(dir)) return;
            try
            {
                FileInfo[] files = new DirectoryInfo(dir).GetFiles();
                HashSet<string> importedHelpers = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                Dictionary<string, LibraryInfo> infos = new Dictionary<string, LibraryInfo>(StringComparer.OrdinalIgnoreCase);

                foreach (FileInfo f in files)
                {
                    string ext = f.Extension.ToLowerInvariant();
                    if (ext != ".asi" && ext != ".dll") continue;
                    LibraryInfo li = InspectLibrary(f.FullName);
                    infos[f.FullName] = li;
                    foreach (string n in li.Needs) importedHelpers.Add(n);
                }

                foreach (FileInfo f in files)
                {
                    string ext = f.Extension.ToLowerInvariant();
                    if (ext != ".asi" && ext != ".dll") continue;
                    string stem = Path.GetFileNameWithoutExtension(f.Name);
                    if (BuiltInLibs.Contains(stem)) continue;
                    if (stem.Equals("WardrobeStudio", StringComparison.OrdinalIgnoreCase) ||
                        stem.Equals("WardrobeStudioArchives", StringComparison.OrdinalIgnoreCase)) continue;
                    if (ext == ".dll" && (RuntimeHelperDlls.Contains(stem) || (category == ModCategory.Plugin && importedHelpers.Contains(f.Name))))
                        continue;

                    LibraryInfo li = infos[f.FullName];
                    ModEntry entry = new ModEntry();
                    entry.Id = category.ToString().ToLowerInvariant() + ":" + f.Name.ToLowerInvariant();
                    entry.Name = NiceModName(stem);
                    entry.Category = category;
                    entry.PrimaryPath = f.FullName;
                    entry.FolderPath = f.DirectoryName;
                    entry.Enabled = enabled;
                    entry.CanToggle = true;
                    entry.CanRemove = true;

                    if (enabled)
                    {
                        List<string> places;
                        if (!seenStems.TryGetValue(stem, out places))
                        {
                            places = new List<string>();
                            seenStems[stem] = places;
                        }
                        places.Add(category == ModCategory.Plugin ? "user-plugins" : "early");
                    }

                    string lastNote = null;
                    if (lastRun != null)
                    {
                        if (!lastRun.PerModNote.TryGetValue(f.Name, out lastNote))
                            lastRun.PerModNote.TryGetValue(stem, out lastNote);
                    }
                    entry.LastRunNote = lastNote;
                    string settingsDir = enabled ? dir : Path.GetDirectoryName(dir);
                    entry.HasSettings = !string.IsNullOrEmpty(settingsDir) &&
                        (File.Exists(Path.Combine(settingsDir, stem + ".ini")) ||
                         File.Exists(Path.Combine(settingsDir, stem + ".json")) ||
                         File.Exists(Path.Combine(settingsDir, stem + ".cfg")));

                    string kindText = category == ModCategory.Plugin ? "Plugin" : "Early DLL";
                    if (li.IsShviPlugin) kindText = "ScriptHook VI";
                    else if (li.IsVisePlugin) kindText = "VISE Plugin";
                    else if (li.IsViceHookPlugin) kindText = "ViceHook Plugin";
                    entry.CategoryLabel = kindText + (string.IsNullOrEmpty(lastNote) ? "" : " • " + lastNote);

                    if (!li.ValidPe)
                    {
                        entry.Status = ModStatus.DoesNotWorkYet;
                        entry.StatusLabel = "Does not work yet";
                        entry.Reason = "Not a valid 64-bit Windows library.";
                    }
                    else if (li.UsesScriptHookV)
                    {
                        entry.Status = ModStatus.DoesNotWorkYet;
                        entry.StatusLabel = "Does not work yet";
                        entry.Reason = "Built for another loader (ScriptHookV / Audacity) that ReVISE does not support.";
                    }
                    else if (li.UsesD3D12 && !li.IsVisePlugin && !li.IsViceHookPlugin)
                    {
                        entry.Status = ModStatus.DoesNotWorkYet;
                        entry.StatusLabel = "Does not work yet";
                        entry.Reason = "Draws with Direct3D 12 (WingVIn renders with Vulkan).";
                        entry.CategoryLabel = "Overlay • Uses Direct3D 12";
                    }
                    else if (category == ModCategory.Early && (li.IsVisePlugin || li.IsShviPlugin || li.IsViceHookPlugin))
                    {
                        entry.Status = ModStatus.NeedsAttention;
                        entry.StatusLabel = "Needs one more step";
                        entry.MisplacedInEarly = true;
                        entry.Reason = "This plugin is in 'early' and should be moved to 'user-plugins'.";
                    }
                    else if (!string.IsNullOrEmpty(lastNote) && lastNote.StartsWith("Failed:"))
                    {
                        entry.Status = ModStatus.NeedsAttention;
                        entry.StatusLabel = "Needs one more step";
                        entry.Reason = lastNote;
                    }
                    else
                    {
                        entry.Status = ModStatus.Ready;
                        entry.StatusLabel = "Ready";
                        entry.Reason = enabled ? "Ready to load with ReVISE." : "Turned off (settings kept).";
                    }
                    list.Add(entry);
                }
            }
            catch { }
        }

        private static void ScanScriptFolder(string dir, bool enabled, List<ModEntry> list, LastRunSummary lastRun)
        {
            if (!Directory.Exists(dir)) return;
            try
            {
                foreach (FileInfo f in new DirectoryInfo(dir).GetFiles("*.luau"))
                {
                    string stem = Path.GetFileNameWithoutExtension(f.Name);
                    ModEntry entry = new ModEntry();
                    entry.Id = "script:" + f.Name.ToLowerInvariant();
                    entry.Name = NiceModName(stem);
                    entry.Category = ModCategory.Script;
                    entry.CategoryLabel = "Luau Script";
                    entry.PrimaryPath = f.FullName;
                    entry.FolderPath = f.DirectoryName;
                    entry.Enabled = enabled;
                    entry.CanToggle = true;
                    entry.CanRemove = true;
                    entry.Status = ModStatus.Ready;
                    entry.StatusLabel = "Ready";
                    entry.Reason = enabled ? "Runs automatically in ReVISE." : "Turned off.";
                    list.Add(entry);
                }
            }
            catch { }
        }

        private static void ScanPackagesFolder(string dir, bool enabled, List<ModEntry> list, LastRunSummary lastRun)
        {
            if (!Directory.Exists(dir)) return;
            try
            {
                foreach (DirectoryInfo sub in new DirectoryInfo(dir).GetDirectories())
                {
                    if (sub.Name.Equals("disabled", StringComparison.OrdinalIgnoreCase)) continue;
                    string manifest = Path.Combine(sub.FullName, "vise.mod.json");
                    if (!File.Exists(manifest)) continue;
                    string name = sub.Name;
                    string ver = null;
                    string desc = null;
                    try
                    {
                        string json = File.ReadAllText(manifest);
                        Match nm = Regex.Match(json, @"""name""\s*:\s*""([^""]+)""");
                        if (nm.Success) name = nm.Groups[1].Value;
                        Match vm = Regex.Match(json, @"""version""\s*:\s*""([^""]+)""");
                        if (vm.Success) ver = vm.Groups[1].Value;
                        Match dm = Regex.Match(json, @"""description""\s*:\s*""([^""]+)""");
                        if (dm.Success) desc = dm.Groups[1].Value;
                    }
                    catch { }

                    ModEntry entry = new ModEntry();
                    entry.Id = "package:" + sub.Name.ToLowerInvariant();
                    entry.Name = name;
                    entry.Version = ver;
                    entry.Description = desc;
                    entry.Category = ModCategory.Package;
                    entry.CategoryLabel = "VISE Package";
                    entry.PrimaryPath = sub.FullName;
                    entry.FolderPath = sub.FullName;
                    entry.Enabled = enabled;
                    entry.CanToggle = true;
                    entry.CanRemove = true;
                    entry.Status = ModStatus.Ready;
                    entry.StatusLabel = "Ready";
                    entry.Reason = enabled ? "VISE package ready." : "Turned off.";
                    list.Add(entry);
                }
            }
            catch { }
        }

        private static void ScanWingVInMods(string modsDir, List<ModEntry> list, Dictionary<string, List<string>> seenStems)
        {
            if (!Directory.Exists(modsDir)) return;
            string statePath = Path.Combine(modsDir, @".pengvin\state.toml");
            Dictionary<string, bool> enabledMap = ReadStateToml(statePath);
            try
            {
                foreach (DirectoryInfo sub in new DirectoryInfo(modsDir).GetDirectories())
                {
                    if (sub.Name.StartsWith(".") || sub.Name.Equals("vise", StringComparison.OrdinalIgnoreCase)) continue;
                    string toml = Path.Combine(sub.FullName, "mod.toml");
                    if (!File.Exists(toml)) continue;
                    string text = File.ReadAllText(toml);
                    Match im = Regex.Match(text, @"(?m)^\s*id\s*=\s*""([^""]+)""");
                    string id = im.Success ? im.Groups[1].Value : sub.Name;
                    if (id.Equals("vise", StringComparison.OrdinalIgnoreCase)) continue;
                    Match nm = Regex.Match(text, @"(?m)^\s*name\s*=\s*""([^""]+)""");
                    Match vm = Regex.Match(text, @"(?m)^\s*version\s*=\s*""([^""]+)""");
                    Match dm = Regex.Match(text, @"(?m)^\s*description\s*=\s*""([^""]+)""");
                    Match lm = Regex.Match(text, @"(?m)^\s*library\s*=\s*""([^""]+)""");
                    string manifestPath = Path.Combine(sub.FullName, "dll_loader.txt");
                    bool isDllShim = (lm.Success && lm.Groups[1].Value.Equals("dll_mod_loader.dll", StringComparison.OrdinalIgnoreCase))
                                     || File.Exists(manifestPath);

                    bool on;
                    if (!enabledMap.TryGetValue(id, out on))
                    {
                        Match em = Regex.Match(text, @"(?m)^\s*enabled\s*=\s*(true|false)");
                        on = em.Success && em.Groups[1].Value.Equals("true", StringComparison.OrdinalIgnoreCase);
                    }

                    ModEntry entry = new ModEntry();
                    entry.Id = "wingvin:" + id.ToLowerInvariant();
                    entry.WingVInModId = id;
                    entry.Name = nm.Success ? nm.Groups[1].Value : NiceModName(id);
                    entry.Version = vm.Success ? vm.Groups[1].Value : null;
                    entry.Description = dm.Success ? dm.Groups[1].Value : null;
                    entry.Category = isDllShim ? ModCategory.Early : ModCategory.WingVInMod;
                    entry.CategoryLabel = isDllShim ? "DLL mod" : "WingVIn Mod";
                    entry.PrimaryPath = sub.FullName;
                    entry.FolderPath = sub.FullName;
                    entry.Enabled = on;
                    entry.CanToggle = true;
                    entry.CanRemove = true;
                    entry.Status = ModStatus.Ready;
                    entry.StatusLabel = "Ready";
                    entry.Reason = isDllShim
                        ? (on ? "Loaded via ReVISE DLL shim." : "Turned off in WingVIn.")
                        : (on ? "Enabled in WingVIn." : "Turned off in WingVIn.");
                    if (isDllShim && on && File.Exists(manifestPath) && seenStems != null)
                    {
                        foreach (string rawLine in File.ReadAllLines(manifestPath))
                        {
                            string line = rawLine.TrimStart('\uFEFF').Split('#')[0].Trim();
                            if (string.IsNullOrEmpty(line) || line.IndexOfAny(new[] { '/', '\\', ':' }) >= 0) continue;
                            if (line.Equals("dll_mod_loader.dll", StringComparison.OrdinalIgnoreCase)) continue;
                            string stem = Path.GetFileNameWithoutExtension(line);
                            if (string.IsNullOrEmpty(stem)) continue;
                            List<string> places;
                            if (!seenStems.TryGetValue(stem, out places))
                            {
                                places = new List<string>();
                                seenStems[stem] = places;
                            }
                            string label = "mods\\" + sub.Name;
                            if (!places.Contains(label)) places.Add(label);
                        }
                    }
                    list.Add(entry);
                }
            }
            catch { }
        }

        public static Dictionary<string, bool> ReadStateToml(string statePath)
        {
            Dictionary<string, bool> map = new Dictionary<string, bool>(StringComparer.OrdinalIgnoreCase);
            if (!File.Exists(statePath)) return map;
            try
            {
                string text = File.ReadAllText(statePath);
                Match sec = Regex.Match(text, @"(?ms)^\[enabled\][ \t]*\r?\n(.*?)(?=^\[|\z)");
                if (!sec.Success) return map;
                foreach (Match line in Regex.Matches(sec.Groups[1].Value, @"(?m)^[ \t]*""?([A-Za-z0-9_-]+)""?[ \t]*=[ \t]*(true|false)"))
                {
                    map[line.Groups[1].Value] = line.Groups[2].Value.Equals("true", StringComparison.OrdinalIgnoreCase);
                }
            }
            catch { }
            return map;
        }

        public static void SetWingVInModEnabled(string modsDir, string id, bool enabled)
        {
            string file = Path.Combine(modsDir, @".pengvin\state.toml");
            string val = enabled ? "true" : "false";
            UTF8Encoding utf8 = new UTF8Encoding(false);
            if (!File.Exists(file))
            {
                Directory.CreateDirectory(Path.GetDirectoryName(file));
                File.WriteAllText(file, "[enabled]\n" + id + " = " + val + "\n", utf8);
                return;
            }
            string text = File.ReadAllText(file);
            Match sec = Regex.Match(text, @"(?ms)^\[enabled\][ \t]*\r?\n(.*?)(?=^\[|\z)");
            string updated;
            if (!sec.Success)
            {
                updated = text.TrimEnd() + "\n\n[enabled]\n" + id + " = " + val + "\n";
            }
            else
            {
                Group body = sec.Groups[1];
                Match line = Regex.Match(body.Value, @"(?m)^[ \t]*""?" + Regex.Escape(id) + @"""?[ \t]*=[ \t]*(true|false)");
                if (line.Success)
                {
                    Group v = line.Groups[1];
                    updated = text.Remove(body.Index + v.Index, v.Length).Insert(body.Index + v.Index, val);
                }
                else
                {
                    updated = text.Insert(body.Index, id + " = " + val + "\n");
                }
            }
            if (!string.Equals(updated, text, StringComparison.Ordinal))
                File.WriteAllText(file, updated, utf8);
        }

        public static void ToggleMod(string wingvinFolder, ModEntry mod, bool enable)
        {
            if (mod == null || !mod.CanToggle || mod.Enabled == enable) return;
            string modsDir = Path.Combine(wingvinFolder, "mods");

            if (mod.Category == ModCategory.WingVInMod && !string.IsNullOrEmpty(mod.WingVInModId))
            {
                SetWingVInModEnabled(modsDir, mod.WingVInModId, enable);
                mod.Enabled = enable;
                return;
            }

            if (mod.Category == ModCategory.Package)
            {
                string pkgRoot = Path.Combine(modsDir, @".pengvin\data\vise\packages");
                string folderName = Path.GetFileName(mod.PrimaryPath.TrimEnd('\\'));
                string dst = enable ? Path.Combine(pkgRoot, folderName) : Path.Combine(pkgRoot, "disabled", folderName);
                Directory.CreateDirectory(Path.GetDirectoryName(dst));
                if (Directory.Exists(dst)) Directory.Delete(dst, true);
                Directory.Move(mod.PrimaryPath, dst);
                mod.PrimaryPath = dst;
                mod.FolderPath = dst;
                mod.Enabled = enable;
                return;
            }

            // Single file mod (.asi, .dll, .luau): move ONLY the binary/script, leaving .ini/.json settings untouched.
            string dir = Path.GetDirectoryName(mod.PrimaryPath);
            string fileName = Path.GetFileName(mod.PrimaryPath);
            string targetDir;
            if (enable)
            {
                // Move up out of 'disabled'
                targetDir = Path.GetFileName(dir).Equals("disabled", StringComparison.OrdinalIgnoreCase)
                    ? Path.GetDirectoryName(dir) : dir;
            }
            else
            {
                targetDir = Path.Combine(dir, "disabled");
            }
            Directory.CreateDirectory(targetDir);
            string targetPath = Path.Combine(targetDir, fileName);
            if (File.Exists(targetPath)) File.Delete(targetPath);
            File.Move(mod.PrimaryPath, targetPath);
            mod.PrimaryPath = targetPath;
            mod.FolderPath = targetDir;
            mod.Enabled = enable;
        }

        public static string FixMisplacedPlugin(string wingvinFolder, ModEntry mod)
        {
            if (mod == null || !mod.MisplacedInEarly || !File.Exists(mod.PrimaryPath)) return null;
            string dataDir = Path.Combine(wingvinFolder, @"mods\.pengvin\data\vise");
            string userPlugins = Path.Combine(dataDir, "user-plugins");
            Directory.CreateDirectory(userPlugins);
            string stem = Path.GetFileNameWithoutExtension(mod.PrimaryPath);
            string oldDir = Path.GetDirectoryName(mod.PrimaryPath);
            string dstBin = Path.Combine(userPlugins, stem + ".asi");

            if (File.Exists(dstBin))
            {
                string backup = Path.Combine(dataDir, "replaced", DateTime.Now.ToString("yyyyMMdd-HHmmss"), "moved-from-early");
                Directory.CreateDirectory(backup);
                File.Move(mod.PrimaryPath, Path.Combine(backup, Path.GetFileName(mod.PrimaryPath)));
                return backup;
            }
            File.Move(mod.PrimaryPath, dstBin);
            // Move matching settings files alongside it if not already present in user-plugins
            string[] cfgExts = new string[] { ".ini", ".cfg", ".json", ".toml" };
            foreach (string ext in cfgExts)
            {
                string oldCfg = Path.Combine(oldDir, stem + ext);
                string newCfg = Path.Combine(userPlugins, stem + ext);
                if (File.Exists(oldCfg) && !File.Exists(newCfg))
                    File.Move(oldCfg, newCfg);
            }
            mod.PrimaryPath = dstBin;
            mod.FolderPath = userPlugins;
            mod.Category = ModCategory.Plugin;
            mod.MisplacedInEarly = false;
            return dstBin;
        }

        public static string RemoveModToBackup(string wingvinFolder, ModEntry mod)
        {
            if (mod == null || !mod.CanRemove) return null;
            string dataDir = Path.Combine(wingvinFolder, @"mods\.pengvin\data\vise");
            string backupDir = Path.Combine(dataDir, "replaced", DateTime.Now.ToString("yyyyMMdd-HHmmss"), "removed");
            Directory.CreateDirectory(backupDir);

            if (mod.Category == ModCategory.WingVInMod && !string.IsNullOrEmpty(mod.WingVInModId))
            {
                SetWingVInModEnabled(Path.Combine(wingvinFolder, "mods"), mod.WingVInModId, false);
            }

            if (Directory.Exists(mod.PrimaryPath))
            {
                string dst = Path.Combine(backupDir, Path.GetFileName(mod.PrimaryPath.TrimEnd('\\')));
                Directory.Move(mod.PrimaryPath, dst);
                return dst;
            }
            if (File.Exists(mod.PrimaryPath))
            {
                string dst = Path.Combine(backupDir, Path.GetFileName(mod.PrimaryPath));
                File.Move(mod.PrimaryPath, dst);
                return dst;
            }
            return null;
        }

        public static string BackupSaves(string wingvinFolder)
        {
            if (!IsValidWingVInFolder(wingvinFolder)) return null;
            string[] candidates = new string[]
            {
                Path.Combine(wingvinFolder, "saves"),
                Path.Combine(wingvinFolder, "user", "saves"),
                Path.Combine(wingvinFolder, @"mods\.pengvin\saves")
            };
            string src = candidates.FirstOrDefault(d => Directory.Exists(d) && HasFiles(d));
            if (src == null) return null;

            string dst = Path.Combine(wingvinFolder, @"mods\.pengvin\data\vise\saves-backup", DateTime.Now.ToString("yyyyMMdd-HHmmss"));
            CopyDirectoryRecursive(src, dst);
            return dst;
        }

        private static void CopyDirectoryRecursive(string src, string dst)
        {
            Directory.CreateDirectory(dst);
            foreach (string file in Directory.GetFiles(src))
            {
                File.Copy(file, Path.Combine(dst, Path.GetFileName(file)), true);
            }
            foreach (string sub in Directory.GetDirectories(src))
            {
                CopyDirectoryRecursive(sub, Path.Combine(dst, Path.GetFileName(sub)));
            }
        }

        public static CrashAnalysis AnalyzeLatestCrash(string wingvinFolder, List<ModEntry> mods, LastRunSummary lastRun)
        {
            CrashAnalysis ca = new CrashAnalysis();
            if (!IsValidWingVInFolder(wingvinFolder)) return ca;
            string logsDir = Path.Combine(wingvinFolder, "logs");

            FileInfo newestCrash = null;
            if (Directory.Exists(logsDir))
            {
                try
                {
                    newestCrash = new DirectoryInfo(logsDir).GetFiles("crash-*.txt")
                        .OrderByDescending(f => f.LastWriteTimeUtc).FirstOrDefault();
                }
                catch { }
            }

            string crashText = newestCrash != null ? ReadSafeTail(newestCrash.FullName, 65536) : "";
            bool hasFaultInLog = lastRun != null && lastRun.Warnings.Any(w => w.IndexOf("faulted", StringComparison.OrdinalIgnoreCase) >= 0);

            if (newestCrash == null && !hasFaultInLog)
            {
                ca.HasCrash = false;
                ca.Summary = "No recent crashes found.";
                return ca;
            }

            ca.HasCrash = true;
            if (newestCrash != null)
            {
                ca.CrashFilePath = newestCrash.FullName;
                ca.CrashTime = newestCrash.LastWriteTime;
            }

            // Look for any installed mod filename mentioned in crash text or last-run fault lines
            string combined = crashText + "\n" + (lastRun != null ? string.Join("\n", lastRun.Warnings) : "");
            if (mods != null)
            {
                foreach (ModEntry m in mods)
                {
                    if (!m.Enabled) continue;
                    string fn = Path.GetFileName(m.PrimaryPath);
                    string stem = Path.GetFileNameWithoutExtension(m.PrimaryPath);
                    if ((!string.IsNullOrEmpty(fn) && combined.IndexOf(fn, StringComparison.OrdinalIgnoreCase) >= 0) ||
                        (stem.Length >= 4 && combined.IndexOf(stem, StringComparison.OrdinalIgnoreCase) >= 0))
                    {
                        ca.LikelyModName = m.Name;
                        ca.LikelyModPath = m.PrimaryPath;
                        break;
                    }
                }
            }

            if (!string.IsNullOrEmpty(ca.LikelyModName))
            {
                ca.Summary = ca.LikelyModName + " appeared in the crash log or faulted during the last run. Try turning it off and starting WingVIn again.";
            }
            else if (newestCrash != null)
            {
                ca.Summary = "WingVIn recorded a crash (" + newestCrash.Name + "), but no specific mod name was printed. Make a bug report so we can inspect it.";
            }
            else
            {
                ca.Summary = "A mod faulted during the last run. Check Last Run or make a bug report.";
            }

            List<string> lines = new List<string>();
            if (!string.IsNullOrEmpty(crashText))
            {
                foreach (string l in crashText.Split('\n').Take(20))
                {
                    string t = l.TrimEnd('\r');
                    if (t.Length > 0) lines.Add(t);
                }
            }
            if (lastRun != null && lastRun.Warnings.Count > 0)
            {
                lines.Add("--- Last run errors ---");
                foreach (string w in lastRun.Warnings.Take(10)) lines.Add(w);
            }
            ca.Excerpt = string.Join(Environment.NewLine, lines);
            return ca;
        }

        private static string ExtractJsonString(string json, string key)
        {
            if (string.IsNullOrEmpty(json) || string.IsNullOrEmpty(key)) return null;
            Match m = Regex.Match(json, "\"" + Regex.Escape(key) + "\"\\s*:\\s*\"");
            if (!m.Success) return null;
            int i = m.Index + m.Length;
            StringBuilder sb = new StringBuilder();
            while (i < json.Length)
            {
                char c = json[i++];
                if (c == '"') return sb.ToString();
                if (c == '\\' && i < json.Length)
                {
                    char esc = json[i++];
                    switch (esc)
                    {
                        case '"': sb.Append('"'); break;
                        case '\\': sb.Append('\\'); break;
                        case '/': sb.Append('/'); break;
                        case 'n': sb.Append('\n'); break;
                        case 'r': sb.Append('\r'); break;
                        case 't': sb.Append('\t'); break;
                        case 'b': sb.Append('\b'); break;
                        case 'f': sb.Append('\f'); break;
                        case 'u':
                            if (i + 4 <= json.Length)
                            {
                                int code;
                                if (int.TryParse(json.Substring(i, 4), System.Globalization.NumberStyles.HexNumber, System.Globalization.CultureInfo.InvariantCulture, out code))
                                {
                                    sb.Append((char)code);
                                    i += 4;
                                }
                            }
                            break;
                        default: sb.Append(esc); break;
                    }
                }
                else
                {
                    sb.Append(c);
                }
            }
            return sb.ToString();
        }

        public static ReleaseInfo ParseGitHubReleaseJson(string json)
        {
            if (string.IsNullOrEmpty(json)) return null;
            string tag = ExtractJsonString(json, "tag_name");
            if (string.IsNullOrEmpty(tag)) return null;
            Match m = Regex.Match(tag, @"^v?(\d+\.\d+\.\d+(?:-(?:rc|beta|alpha)[A-Za-z0-9.]*)?)$", RegexOptions.IgnoreCase);
            if (!m.Success) return null;

            ReleaseInfo info = new ReleaseInfo();
            info.Tag = tag;
            info.Version = m.Groups[1].Value;
            info.Title = ExtractJsonString(json, "name") ?? ("ReVISE " + info.Version);
            info.Body = (ExtractJsonString(json, "body") ?? "").Replace("\r\n", "\n").Trim();
            info.HtmlUrl = ExtractJsonString(json, "html_url") ?? "https://github.com/j5bak928-a11y/ReVise/releases/latest";
            info.IsPrerelease = Regex.IsMatch(json, @"""prerelease""\s*:\s*true\b", RegexOptions.IgnoreCase)
                                || info.Version.IndexOf('-') >= 0;

            string assetName = "ReVISE-" + info.Version + ".zip";
            int nameIdx = json.IndexOf("\"" + assetName + "\"", StringComparison.OrdinalIgnoreCase);
            if (nameIdx >= 0)
            {
                int windowLen = Math.Min(1200, json.Length - nameIdx);
                Match sm = Regex.Match(json.Substring(nameIdx, windowLen), @"""size""\s*:\s*(\d+)");
                long sz;
                if (sm.Success && long.TryParse(sm.Groups[1].Value, out sz)) info.AssetSizeBytes = sz;
            }
            return info;
        }

        public static ReleaseInfo ParseLatestPrereleaseFromListJson(string listJson)
        {
            if (string.IsNullOrEmpty(listJson)) return null;
            ReleaseInfo best = null;
            int depth = 0;
            int objStart = -1;
            bool inStr = false;
            bool esc = false;
            for (int i = 0; i < listJson.Length; i++)
            {
                char c = listJson[i];
                if (inStr)
                {
                    if (esc) { esc = false; }
                    else if (c == '\\') { esc = true; }
                    else if (c == '"') { inStr = false; }
                    continue;
                }
                if (c == '"') { inStr = true; continue; }
                if (c == '{')
                {
                    if (depth == 0) objStart = i;
                    depth++;
                }
                else if (c == '}')
                {
                    depth--;
                    if (depth == 0 && objStart >= 0)
                    {
                        string obj = listJson.Substring(objStart, i - objStart + 1);
                        objStart = -1;
                        if (Regex.IsMatch(obj, @"""draft""\s*:\s*true\b", RegexOptions.IgnoreCase)) continue;
                        if (!Regex.IsMatch(obj, @"""prerelease""\s*:\s*true\b", RegexOptions.IgnoreCase)) continue;
                        ReleaseInfo rel = ParseGitHubReleaseJson(obj);
                        if (rel == null) continue;
                        rel.IsPrerelease = true;
                        if (best == null || CompareVersions(rel.Version, best.Version) > 0)
                        {
                            best = rel;
                        }
                    }
                }
            }
            return best;
        }

        public static ReleaseInfo FetchLatestGitHubPrerelease(string currentVersion)
        {
            ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072; // TLS 1.2
            HttpWebRequest req = (HttpWebRequest)WebRequest.Create(GitHubReleasesListApi);
            req.UserAgent = "ReVISE/" + (string.IsNullOrEmpty(currentVersion) ? "0.2.7" : currentVersion);
            req.Timeout = 10000;
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            using (StreamReader sr = new StreamReader(resp.GetResponseStream(), Encoding.UTF8))
            {
                return ParseLatestPrereleaseFromListJson(sr.ReadToEnd());
            }
        }

        private static int ComparePrereleasePart(string a, string b)
        {
            string[] pa = Regex.Split(a ?? "", @"(?<=\d)(?=\D)|(?<=\D)(?=\d)|\.");
            string[] pb = Regex.Split(b ?? "", @"(?<=\d)(?=\D)|(?<=\D)(?=\d)|\.");
            int max = Math.Max(pa.Length, pb.Length);
            for (int i = 0; i < max; i++)
            {
                if (i >= pa.Length) return -1;
                if (i >= pb.Length) return 1;
                if (pa[i].Length == 0 && pb[i].Length == 0) continue;
                int na, nb;
                bool isa = int.TryParse(pa[i], out na);
                bool isb = int.TryParse(pb[i], out nb);
                if (isa && isb)
                {
                    if (na != nb) return na.CompareTo(nb);
                }
                else
                {
                    int cmp = string.Compare(pa[i], pb[i], StringComparison.OrdinalIgnoreCase);
                    if (cmp != 0) return cmp;
                }
            }
            return 0;
        }

        public static int CompareVersions(string candidate, string current)
        {
            if (string.IsNullOrEmpty(candidate) && string.IsNullOrEmpty(current)) return 0;
            if (string.IsNullOrEmpty(candidate)) return -1;
            if (string.IsNullOrEmpty(current)) return 1;
            Match ma = Regex.Match(candidate.Trim().TrimStart('v', 'V'), @"^(\d+\.\d+\.\d+)(?:-(.+))?$");
            Match mb = Regex.Match(current.Trim().TrimStart('v', 'V'), @"^(\d+\.\d+\.\d+)(?:-(.+))?$");
            if (!ma.Success || !mb.Success)
                return string.Compare(candidate, current, StringComparison.OrdinalIgnoreCase);
            int baseCmp = new Version(ma.Groups[1].Value).CompareTo(new Version(mb.Groups[1].Value));
            if (baseCmp != 0) return baseCmp;
            bool preA = ma.Groups[2].Success;
            bool preB = mb.Groups[2].Success;
            if (!preA && !preB) return 0;
            if (!preA) return 1;  // stable > pre-release
            if (!preB) return -1; // pre-release < stable
            return ComparePrereleasePart(ma.Groups[2].Value, mb.Groups[2].Value);
        }

        public static string FormatChangelogText(string markdown)
        {
            if (string.IsNullOrWhiteSpace(markdown))
                return "No changelog notes were provided for this release.";
            string[] lines = markdown.Replace("\r\n", "\n").Split('\n');
            List<string> outLines = new List<string>();
            bool lastBlank = true;
            foreach (string raw in lines)
            {
                string line = raw.TrimEnd();
                if (line.Trim().Length == 0)
                {
                    if (!lastBlank) { outLines.Add(""); lastBlank = true; }
                    continue;
                }
                lastBlank = false;
                line = Regex.Replace(line, @"^\s*#{1,6}\s+", "");
                line = Regex.Replace(line, @"^\s*[-*]\s+", "  •  ");
                line = line.Replace("**", "").Replace("__", "").Replace("`", "");
                outLines.Add(line);
            }
            while (outLines.Count > 0 && outLines[outLines.Count - 1].Length == 0)
                outLines.RemoveAt(outLines.Count - 1);
            return string.Join(Environment.NewLine, outLines);
        }

        public static ReleaseInfo FetchLatestGitHubRelease(string currentVersion)
        {
            ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072; // TLS 1.2
            HttpWebRequest req = (HttpWebRequest)WebRequest.Create(GitHubReleasesApi);
            req.UserAgent = "ReVISE/" + (string.IsNullOrEmpty(currentVersion) ? "0.2.7" : currentVersion);
            req.Timeout = 10000;
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            using (StreamReader sr = new StreamReader(resp.GetResponseStream(), Encoding.UTF8))
            {
                return ParseGitHubReleaseJson(sr.ReadToEnd());
            }
        }

        public static string FetchLatestGitHubVersion(string currentVersion)
        {
            ReleaseInfo rel = FetchLatestGitHubRelease(currentVersion);
            return rel != null ? rel.Version : null;
        }

        public static bool IsVersionNewer(string candidate, string current)
        {
            try
            {
                if (string.IsNullOrEmpty(candidate) || string.IsNullOrEmpty(current)) return false;
                return CompareVersions(candidate, current) > 0;
            }
            catch { return false; }
        }

        public static string PsQuote(string value)
        {
            if (value == null) return "''";
            return "'" + value.Replace("'", "''") + "'";
        }

        public static ScriptRunResult RunPowerShellCommand(string command, bool showWindow)
        {
            ScriptRunResult res = new ScriptRunResult();
            string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
            string encoded = Convert.ToBase64String(Encoding.Unicode.GetBytes(command));
            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = ps;
            psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -EncodedCommand " + encoded;
            psi.UseShellExecute = showWindow;
            psi.CreateNoWindow = !showWindow;
            if (!showWindow)
            {
                psi.RedirectStandardOutput = true;
                psi.RedirectStandardError = true;
                psi.StandardOutputEncoding = Encoding.UTF8;
                psi.StandardErrorEncoding = Encoding.UTF8;
            }
            using (Process p = Process.Start(psi))
            {
                StringBuilder sb = new StringBuilder();
                if (!showWindow)
                {
                    string stdout = p.StandardOutput.ReadToEnd();
                    string stderr = p.StandardError.ReadToEnd();
                    if (!string.IsNullOrEmpty(stdout)) sb.AppendLine(stdout.TrimEnd());
                    if (!string.IsNullOrEmpty(stderr)) sb.AppendLine(stderr.TrimEnd());
                }
                p.WaitForExit();
                res.ExitCode = p.ExitCode;
                res.Output = sb.ToString().Trim();
            }
            return res;
        }

        public static ScriptRunResult RunPowerShellScript(string scriptPath, string arguments, bool showWindow)
        {
            string cmd = "& " + PsQuote(scriptPath);
            if (!string.IsNullOrEmpty(arguments)) cmd += " " + arguments;
            cmd += "; if ($null -ne $LASTEXITCODE) { exit $LASTEXITCODE }";
            return RunPowerShellCommand(cmd, showWindow);
        }

        public static void CleanupOldSelfUpdateFiles(string currentExePath)
        {
            if (string.IsNullOrEmpty(currentExePath)) return;
            try
            {
                string oldPath = currentExePath + ".old";
                if (File.Exists(oldPath)) File.Delete(oldPath);
            }
            catch { }
        }

        public static string UpdateCompleteMarkerPath()
        {
            return Path.Combine(Path.GetTempPath(), "revise-updated-complete.txt");
        }

        public static void WriteUpdateCompleteMarker(string fromVersion, string toVersion, bool isPrerelease, string changelog)
        {
            try
            {
                string text = (fromVersion ?? "") + "\n" +
                              (toVersion ?? "") + "\n" +
                              (isPrerelease ? "1" : "0") + "\n" +
                              (changelog ?? "");
                File.WriteAllText(UpdateCompleteMarkerPath(), text, new UTF8Encoding(false));
            }
            catch { }
        }

        public static ReleaseInfo ConsumeUpdateCompleteMarker(out string fromVersion)
        {
            fromVersion = "";
            string path = UpdateCompleteMarkerPath();
            try
            {
                if (!File.Exists(path)) return null;
                string raw = File.ReadAllText(path, Encoding.UTF8).Replace("\r\n", "\n");
                try { File.Delete(path); } catch { }
                int i1 = raw.IndexOf('\n');
                if (i1 < 0) return null;
                int i2 = raw.IndexOf('\n', i1 + 1);
                if (i2 < 0) return null;
                int i3 = raw.IndexOf('\n', i2 + 1);
                if (i3 < 0) return null;
                fromVersion = raw.Substring(0, i1).Trim();
                string toVer = raw.Substring(i1 + 1, i2 - i1 - 1).Trim();
                string pre = raw.Substring(i2 + 1, i3 - i2 - 1).Trim();
                string body = raw.Substring(i3 + 1);
                if (string.IsNullOrEmpty(toVer)) return null;
                ReleaseInfo info = new ReleaseInfo();
                info.Version = toVer;
                info.Title = "ReVISE v" + toVer + " Installed";
                info.IsPrerelease = (pre == "1");
                info.Body = body;
                return info;
            }
            catch
            {
                try { if (File.Exists(path)) File.Delete(path); } catch { }
                return null;
            }
        }

        public static Process LaunchSelfUpdateAndRestart(string currentExePath, string stagedNewExePath, int waitPid, bool restartAfterSwap)
        {
            if (string.IsNullOrEmpty(currentExePath) || string.IsNullOrEmpty(stagedNewExePath))
                throw new ArgumentException("Missing executable paths for self-update.");
            string oldPath = currentExePath + ".old";
            StringBuilder sb = new StringBuilder();
            sb.AppendLine("$ErrorActionPreference = 'Stop'");
            if (waitPid > 0)
            {
                sb.AppendLine("try { Wait-Process -Id " + waitPid + " -Timeout 20 -ErrorAction SilentlyContinue } catch {}");
                sb.AppendLine("Start-Sleep -Milliseconds 300");
            }
            sb.AppendLine("$cur = " + PsQuote(currentExePath));
            sb.AppendLine("$new = " + PsQuote(stagedNewExePath));
            sb.AppendLine("$old = " + PsQuote(oldPath));
            sb.AppendLine("$swapped = $false");
            sb.AppendLine("for ($i = 0; $i -lt 20; $i++) {");
            sb.AppendLine("  try {");
            sb.AppendLine("    if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force -ErrorAction SilentlyContinue }");
            sb.AppendLine("    if (Test-Path -LiteralPath $cur) { Move-Item -LiteralPath $cur -Destination $old -Force }");
            sb.AppendLine("    Move-Item -LiteralPath $new -Destination $cur -Force");
            sb.AppendLine("    $swapped = $true; break");
            sb.AppendLine("  } catch {");
            sb.AppendLine("    if (-not (Test-Path -LiteralPath $cur) -and (Test-Path -LiteralPath $old)) { try { Move-Item -LiteralPath $old -Destination $cur -Force } catch {} }");
            sb.AppendLine("    Start-Sleep -Milliseconds 250");
            sb.AppendLine("  }");
            sb.AppendLine("}");
            sb.AppendLine("if ($swapped) { try { if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force -ErrorAction SilentlyContinue } } catch {} }");
            if (restartAfterSwap)
            {
                // Always relaunch even if the swap fell back to the previous executable.
                sb.AppendLine("if (Test-Path -LiteralPath $cur) {");
                sb.AppendLine("  Start-Sleep -Milliseconds 250");
                sb.AppendLine("  $psi = New-Object System.Diagnostics.ProcessStartInfo");
                sb.AppendLine("  $psi.FileName = $cur");
                sb.AppendLine("  $psi.WorkingDirectory = [System.IO.Path]::GetDirectoryName($cur)");
                sb.AppendLine("  $psi.UseShellExecute = $true");
                sb.AppendLine("  [void][System.Diagnostics.Process]::Start($psi)");
                sb.AppendLine("}");
            }

            string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
            string encoded = Convert.ToBase64String(Encoding.Unicode.GetBytes(sb.ToString()));
            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = ps;
            psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand " + encoded;
            psi.UseShellExecute = true;
            psi.WindowStyle = ProcessWindowStyle.Hidden;
            return Process.Start(psi);
        }
    }
}
