# Unit tests for wingvin/app/AppCore.cs (compiles a tiny console test runner with csc.exe).
#   powershell -NoProfile -ExecutionPolicy Bypass -File wingvin/app/test-app.ps1
$ErrorActionPreference = 'Stop'
$appDir = $PSScriptRoot
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$temp = Join-Path ([IO.Path]::GetTempPath()) ('revise-app-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $temp | Out-Null

try {
    $testCs = Join-Path $temp 'Tests.cs'
    $testExe = Join-Path $temp 'Tests.exe'
    [IO.File]::WriteAllText($testCs, @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using ReVISEApp;

public static class Tests
{
    private static int _failed = 0;

    private static void Check(string name, bool ok)
    {
        if (ok) Console.WriteLine("ok    " + name);
        else { Console.WriteLine("WRONG " + name); _failed++; }
    }

    private static void Put(string path, string text)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path));
        File.WriteAllText(path, text, new UTF8Encoding(false));
    }

    private static byte[] MakeMinimalPe(string exportName, string extraAscii)
    {
        byte[] b = new byte[0x600];
        BitConverter.GetBytes((ushort)0x5A4D).CopyTo(b, 0);
        BitConverter.GetBytes(0x80).CopyTo(b, 60);
        BitConverter.GetBytes((uint)0x4550).CopyTo(b, 0x80);
        BitConverter.GetBytes((ushort)0x8664).CopyTo(b, 0x84);
        BitConverter.GetBytes((ushort)1).CopyTo(b, 0x86);
        BitConverter.GetBytes((ushort)0xF0).CopyTo(b, 0x94);
        BitConverter.GetBytes((ushort)0x20B).CopyTo(b, 0x98);
        BitConverter.GetBytes((uint)16).CopyTo(b, 0x104);
        if (!string.IsNullOrEmpty(exportName))
        {
            BitConverter.GetBytes((uint)0x1000).CopyTo(b, 0x108);
            BitConverter.GetBytes((uint)0x100).CopyTo(b, 0x10C);
        }
        BitConverter.GetBytes((uint)0x400).CopyTo(b, 0x190);
        BitConverter.GetBytes((uint)0x1000).CopyTo(b, 0x194);
        BitConverter.GetBytes((uint)0x400).CopyTo(b, 0x198);
        BitConverter.GetBytes((uint)0x200).CopyTo(b, 0x19C);
        if (!string.IsNullOrEmpty(exportName))
        {
            BitConverter.GetBytes((uint)1).CopyTo(b, 0x218);
            BitConverter.GetBytes((uint)0x1040).CopyTo(b, 0x220);
            BitConverter.GetBytes((uint)0x1050).CopyTo(b, 0x240);
            Encoding.ASCII.GetBytes(exportName + "\0").CopyTo(b, 0x250);
        }
        if (!string.IsNullOrEmpty(extraAscii))
        {
            byte[] ex = Encoding.ASCII.GetBytes(extraAscii + "\0");
            Array.Copy(ex, 0, b, 0x300, Math.Min(ex.Length, 0x200));
        }
        return b;
    }

    public static int Main()
    {
        string root = Path.Combine(Path.GetTempPath(), "revise-app-core-" + Guid.NewGuid().ToString("N"));
        try
        {
            string wv = Path.Combine(root, "WingVIn");
            string mods = Path.Combine(wv, "mods");
            string data = Path.Combine(mods, @".pengvin\data\vise");
            Put(Path.Combine(wv, "WingVIn.exe"), "");
            Put(Path.Combine(mods, @"vise\vise.dll"), "");
            Put(Path.Combine(mods, @"vise\mod.toml"), "id = \"vise\"\nversion = \"0.2.6\"\n");
            Put(Path.Combine(wv, @"logs\wingvin.log"), "WingVIn version=0.1.21\nstarted\n");
            Put(Path.Combine(wv, @"saves\slot1.sav"), "save-data");

            // 1. InspectWingVIn
            WingVInStatus st = AppCore.InspectWingVIn(wv, root);
            Check("InspectWingVIn detects folder, WingVIn version and ReVISE version",
                st.Found && st.WingVInVersion == "0.1.21" && st.InstalledReVISEVersion == "0.2.6");

            // 2. Put various mods in folders
            Directory.CreateDirectory(Path.Combine(data, "user-plugins"));
            Directory.CreateDirectory(Path.Combine(data, "early"));
            Directory.CreateDirectory(Path.Combine(data, "user-scripts"));
            Directory.CreateDirectory(Path.Combine(data, @"packages\my-pack"));

            File.WriteAllBytes(Path.Combine(data, @"user-plugins\EnhancedGore.asi"), MakeMinimalPe(null, "ViceHook.dll"));
            Put(Path.Combine(data, @"user-plugins\EnhancedGore.ini"), "gore=1\nhotkey=F8\n");
            File.WriteAllBytes(Path.Combine(data, @"user-plugins\LootGoblin.asi"), MakeMinimalPe("shvi_plugin_load", null));
            Put(Path.Combine(data, @"user-plugins\LootGoblin.ini"), "hotkey=F8\n");
            File.WriteAllBytes(Path.Combine(data, @"early\DriveHUD.dll"), MakeMinimalPe(null, "D3D12CreateDevice"));
            File.WriteAllBytes(Path.Combine(data, @"early\MisplacedPlugin.asi"), MakeMinimalPe("vise_plugin_init", null));
            Put(Path.Combine(data, @"early\MisplacedPlugin.ini"), "keep=yes");
            Put(Path.Combine(data, @"user-scripts\hello.luau"), "print('hi')");
            Put(Path.Combine(data, @"packages\my-pack\vise.mod.json"), "{\"id\":\"my-pack\",\"name\":\"My Pack\",\"version\":\"1.2\"}");

            // Outfitters + Native Quit clash
            Put(Path.Combine(mods, @"vise\windows\WardrobeStudio.asi"), "x");
            Put(Path.Combine(mods, @"vise\windows\WardrobeStudioArchives.dll"), "x");
            Put(Path.Combine(mods, @"vise\windows\rpf\common.rpf"), "x");
            Put(Path.Combine(mods, @"native-quit\mod.toml"), "id = \"native-quit\"\nname = \"Native Quit\"\nversion = \"0.5.1\"\n");
            Put(Path.Combine(mods, @".pengvin\state.toml"), "[enabled]\nvise = true\nnative-quit = true\n");

            // Last run log
            Put(Path.Combine(mods, @".pengvin\logs\vise.log"),
                "[INFO] VISE 0.2.5\n[INFO] loaded plugin 'OldMod.asi'\n" +
                "[INFO] VISE 0.2.6\n" +
                "[INFO] loaded plugin 'EnhancedGore.asi' of the player (14 ms)\n" +
                "[INFO] loaded plugin 'LootGoblin.asi' of the player (6 ms)\n" +
                "[INFO] vise: early: DriveHUD.dll loaded before the game starts (9 ms)\n" +
                "[INFO] ViceGarageBoats: the marinas are off: 0x2B214B0: another mod has it\n" +
                "[WARN] perf: 2 hitch(es) since last report, latest: severe 42000us top vise-luau 38000us\n" +
                "[ERROR] plugin 'BadMod.asi': failed to init\n");

            LastRunSummary lr = AppCore.ParseLastRun(wv);
            Check("ParseLastRun reads only latest run",
                lr.HasLog && lr.ReVISEVersion == "0.2.6" && lr.LoadedMods.Count == 3 && lr.FailedMods.Count == 1);
            Check("ParseLastRun reads load times in ms",
                lr.ModLoadTimesMs.ContainsKey("EnhancedGore.asi") && lr.ModLoadTimesMs["EnhancedGore.asi"] == 14 &&
                lr.ModLoadTimesMs.ContainsKey("DriveHUD.dll") && lr.ModLoadTimesMs["DriveHUD.dll"] == 9);
            Check("ParseLastRun captures perf hitches and severe counts",
                lr.TotalHitchCount == 2 && lr.SevereHitchCount == 2 && lr.Hitches.Count == 1);
            Check("ParseLastRun captures game code clash lines",
                lr.Clashes.Any(c => c.Contains("0x2B214B0")));

            List<ModEntry> list = AppCore.ScanMods(wv, lr);
            ModEntry gore = list.FirstOrDefault(m => m.Name == "Enhanced Gore");
            ModEntry shvi = list.FirstOrDefault(m => m.Name == "Loot Goblin");
            ModEntry dh = list.FirstOrDefault(m => m.Name == "Drive HUD");
            ModEntry misp = list.FirstOrDefault(m => m.Name == "Misplaced Plugin");
            ModEntry ows = list.FirstOrDefault(m => m.Id == "leonida-outfitters");
            ModEntry pkg = list.FirstOrDefault(m => m.Id == "package:my-pack");

            Check("ScanMods classifies ViceHook plugin as Ready with last-run note",
                gore != null && gore.Status == ModStatus.Ready && gore.LastRunNote == "Loaded last run (14 ms)");
            Check("ScanMods classifies ScriptHook VI plugin as Ready",
                shvi != null && shvi.Status == ModStatus.Ready && shvi.CategoryLabel.StartsWith("ScriptHook VI"));
            Check("ScanMods marks D3D12 mod as DoesNotWorkYet",
                dh != null && dh.Status == ModStatus.DoesNotWorkYet && dh.Reason.Contains("Direct3D 12"));
            Check("ScanMods flags misplaced plugin in early",
                misp != null && misp.Status == ModStatus.NeedsAttention && misp.MisplacedInEarly);
            Check("ScanMods detects Native Quit + Outfitters clash",
                ows != null && ows.Status == ModStatus.NeedsAttention && lr.Clashes.Any(c => c.Contains("Native Quit")));
            Check("ScanMods detects same hotkey clash",
                lr.Clashes.Any(c => c.Contains("F8") && c.Contains("EnhancedGore") && c.Contains("LootGoblin")));

            // Built-in VISE conflict detection (WingVIn 0.1.22+)
            Put(Path.Combine(mods, @"pengvin-vise\mod.toml"), "id = \"vise\"\nname = \"VISE\"\nversion = \"1.2.0-pengvin.2\"\n");
            Put(Path.Combine(mods, @".pengvin\state.toml"), "[enabled]\nvise = true\npengvin-vise = true\nnative-quit = true\n");
            WingVInStatus stConflict = AppCore.InspectWingVIn(wv, root);
            Check("InspectWingVIn detects WingVIn built-in VISE conflict",
                stConflict.HasBuiltInViseConflict && stConflict.BuiltInViseNote.Contains("pengvin-vise"));
            Directory.Delete(Path.Combine(mods, "pengvin-vise"), true);
            Put(Path.Combine(mods, @".pengvin\state.toml"), "[enabled]\nvise = true\nnative-quit = true\n");
            Check("ScanMods reads VISE package name and version",
                pkg != null && pkg.Name == "My Pack" && pkg.Version == "1.2");

            // 3. Toggle off & back on preserves .ini settings
            AppCore.ToggleMod(wv, gore, false);
            Check("ToggleMod off moves binary to disabled and keeps .ini",
                !gore.Enabled &&
                File.Exists(Path.Combine(data, @"user-plugins\disabled\EnhancedGore.asi")) &&
                File.Exists(Path.Combine(data, @"user-plugins\EnhancedGore.ini")));
            AppCore.ToggleMod(wv, gore, true);
            Check("ToggleMod back on restores binary",
                gore.Enabled && File.Exists(Path.Combine(data, @"user-plugins\EnhancedGore.asi")));

            // 4. Fix misplaced plugin moves binary + .ini to user-plugins
            AppCore.FixMisplacedPlugin(wv, misp);
            Check("FixMisplacedPlugin moves binary and .ini to user-plugins",
                File.Exists(Path.Combine(data, @"user-plugins\MisplacedPlugin.asi")) &&
                File.Exists(Path.Combine(data, @"user-plugins\MisplacedPlugin.ini")) &&
                !File.Exists(Path.Combine(data, @"early\MisplacedPlugin.asi")));

            // 5. RemoveModToBackup never deletes permanently
            string backupPath = AppCore.RemoveModToBackup(wv, shvi);
            Check("RemoveModToBackup moves file to replaced backup folder",
                !string.IsNullOrEmpty(backupPath) && File.Exists(backupPath) &&
                !File.Exists(Path.Combine(data, @"user-plugins\LootGoblin.asi")));

            // 6. BackupSaves copies saves cleanly
            string saveBak = AppCore.BackupSaves(wv);
            Check("BackupSaves copies saves without touching originals",
                !string.IsNullOrEmpty(saveBak) &&
                File.Exists(Path.Combine(saveBak, "slot1.sav")) &&
                File.Exists(Path.Combine(wv, @"saves\slot1.sav")));

            // 7. Crash Helper identifies culprit mod
            Put(Path.Combine(wv, @"logs\crash-20261230.txt"), "Exception 0xc0000005 in EnhancedGore.asi+0x1234\n");
            CrashAnalysis ca = AppCore.AnalyzeLatestCrash(wv, list, lr);
            Check("Crash Helper spots culprit mod in crash file",
                ca.HasCrash && ca.LikelyModName == "Enhanced Gore");

            // 8. RunPowerShellScript passes single-quoted paths (with spaces & apostrophes) and arrays cleanly
            string probeScript = Path.Combine(root, "O'Brien scripts", "probe.ps1");
            Put(probeScript,
                "param([string]$Folder, [string[]]$Items, [switch]$Quiet, [int]$Code = 0)\n" +
                "Write-Output (\"FOLDER=\" + $Folder)\n" +
                "Write-Output (\"COUNT=\" + $Items.Count)\n" +
                "Write-Output (\"ITEMS=\" + ($Items -join '|'))\n" +
                "Write-Output (\"QUIET=\" + $Quiet.IsPresent)\n" +
                "exit $Code\n");
            string spacedFolder = Path.Combine(root, "O'Brien's WingVIn");
            string psArgs = "-Folder " + AppCore.PsQuote(spacedFolder) +
                            " -Items @(" + AppCore.PsQuote(@"C:\mod a\first.zip") + "," + AppCore.PsQuote(@"C:\O'Neil\second.7z") + ") -Quiet -Code 0";
            ScriptRunResult psRes = AppCore.RunPowerShellScript(probeScript, psArgs, false);
            Check("RunPowerShellScript passes quoted folder, array items and exit code cleanly",
                psRes.ExitCode == 0 &&
                psRes.Output.Contains("FOLDER=" + spacedFolder) &&
                psRes.Output.Contains("COUNT=2") &&
                psRes.Output.Contains(@"ITEMS=C:\mod a\first.zip|C:\O'Neil\second.7z") &&
                psRes.Output.Contains("QUIET=True"));
            ScriptRunResult psExit2 = AppCore.RunPowerShellScript(probeScript, "-Folder " + AppCore.PsQuote(spacedFolder) + " -Code 2", false);
            Check("RunPowerShellScript propagates non-zero exit code",
                psExit2.ExitCode == 2);

            // 9. ParseGitHubReleaseJson & FormatChangelogText for changelog confirmation modal
            string sampleJson =
                "{\"tag_name\":\"v0.2.7\",\"name\":\"ReVISE 0.2.7 beta\"," +
                "\"html_url\":\"https://github.com/j5bak928-a11y/ReVise/releases/tag/v0.2.7\"," +
                "\"body\":\"## What's new\\r\\n- **ReVISE app** with `ReVISE.exe`\\r\\n- Fixed \\\"quoted\\\" paths\\u2026\"," +
                "\"assets\":[{\"name\":\"ReVISE-0.2.7.zip\",\"size\":13212057}]}";
            ReleaseInfo rel = AppCore.ParseGitHubReleaseJson(sampleJson);
            Check("ParseGitHubReleaseJson extracts version, title, changelog, URL and ZIP size",
                rel != null &&
                rel.Version == "0.2.7" &&
                rel.Title == "ReVISE 0.2.7 beta" &&
                rel.Body.Contains("Fixed \"quoted\" paths\u2026") &&
                rel.AssetSizeBytes == 13212057 &&
                rel.HtmlUrl.EndsWith("/v0.2.7"));
            string fmt = AppCore.FormatChangelogText(rel.Body);
            Check("FormatChangelogText formats markdown cleanly for modal display",
                fmt.Contains("What's new") &&
                fmt.Contains("•  ReVISE app with ReVISE.exe") &&
                !fmt.Contains("##") && !fmt.Contains("**") && !fmt.Contains("`"));

            // 10. LaunchSelfUpdateAndRestart swaps ReVISE.exe.new -> ReVISE.exe cleanly
            // Use a real script-safe helper target (cmd.exe? No, a copied exe) — keep restart=false here
            // and separately verify the restart helper script runs with zero PowerShell errors.
            string fakeExe = Path.Combine(root, "O'Brien App", "ReVISE.exe");
            string fakeNew = fakeExe + ".new";
            Put(fakeExe, "old-exe-v027");
            Put(fakeNew, "new-exe-v028");
            using (System.Diagnostics.Process swapProc = AppCore.LaunchSelfUpdateAndRestart(fakeExe, fakeNew, 0, false))
            {
                swapProc.WaitForExit(10000);
                Check("LaunchSelfUpdateAndRestart helper exits 0", swapProc.ExitCode == 0);
            }
            Check("LaunchSelfUpdateAndRestart replaces ReVISE.exe cleanly and cleans up .new/.old",
                File.Exists(fakeExe) &&
                File.ReadAllText(fakeExe) == "new-exe-v028" &&
                !File.Exists(fakeNew) &&
                !File.Exists(fakeExe + ".old"));

            // 11. RC / pre-release parsing and semver comparison
            Check("IsVersionNewer handles RC and stable versions cleanly",
                AppCore.IsVersionNewer("0.2.8-rc1", "0.2.7") &&
                AppCore.IsVersionNewer("0.2.8-rc2", "0.2.8-rc1") &&
                AppCore.IsVersionNewer("0.2.8-rc10", "0.2.8-rc2") &&
                AppCore.IsVersionNewer("0.2.8", "0.2.8-rc2") &&
                !AppCore.IsVersionNewer("0.2.7-rc3", "0.2.7") &&
                !AppCore.IsVersionNewer("0.2.8-rc1", "0.2.8-rc1"));

            string listJson = "[" +
                "{\"tag_name\":\"v0.2.9-rc1\",\"draft\":true,\"prerelease\":true,\"name\":\"Draft RC\"}," +
                "{\"tag_name\":\"v0.2.7\",\"draft\":false,\"prerelease\":false,\"name\":\"Stable\"}," +
                "{\"tag_name\":\"v0.2.8-rc1\",\"draft\":false,\"prerelease\":true,\"name\":\"ReVISE 0.2.8 RC1\",\"body\":\"test rc1\",\"assets\":[{\"name\":\"ReVISE-0.2.8-rc1.zip\",\"size\":12345}]}," +
                "{\"tag_name\":\"v0.2.8-rc2\",\"draft\":false,\"prerelease\":true,\"name\":\"ReVISE 0.2.8 RC2\",\"body\":\"test rc2\",\"assets\":[{\"name\":\"ReVISE-0.2.8-rc2.zip\",\"size\":67890}]}" +
                "]";
            ReleaseInfo rcRel = AppCore.ParseLatestPrereleaseFromListJson(listJson);
            Check("ParseLatestPrereleaseFromListJson skips drafts/stable and picks newest RC",
                rcRel != null &&
                rcRel.Tag == "v0.2.8-rc2" &&
                rcRel.Version == "0.2.8-rc2" &&
                rcRel.IsPrerelease &&
                rcRel.AssetSizeBytes == 67890);

            // 12. Update-complete marker roundtrip and cleanup
            AppCore.WriteUpdateCompleteMarker("0.2.7", "0.2.8-rc1", true, "## What's new\n- Test item");
            string fromVer;
            ReleaseInfo doneRel = AppCore.ConsumeUpdateCompleteMarker(out fromVer);
            string fromVer2;
            ReleaseInfo doneRel2 = AppCore.ConsumeUpdateCompleteMarker(out fromVer2);
            Check("UpdateCompleteMarker roundtrips and deletes after read",
                doneRel != null && fromVer == "0.2.7" && doneRel.Version == "0.2.8-rc1" &&
                doneRel.IsPrerelease && doneRel.Body.Contains("Test item") && doneRel2 == null);
        }
        finally
        {
            if (Directory.Exists(root)) Directory.Delete(root, true);
        }
        if (_failed > 0) { Console.WriteLine(_failed + " wrong"); return 1; }
        Console.WriteLine("All right.");
        return 0;
    }
}
'@, (New-Object Text.UTF8Encoding $false))

    & $csc /nologo /target:exe /platform:x64 "/out:$testExe" /r:System.Core.dll (Join-Path $appDir 'AppCore.cs') $testCs
    if ($LASTEXITCODE -ne 0) { throw "csc failed compiling app tests" }
    & $testExe
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }
}
