//! Keeps VISE's script folder up to date with the folders mods keep their scripts in.
//!
//! VISE runs scripts from one folder, so every mod's scripts are copied there. A thread then looks at the originals
//! about once a second and copies what changed, and VISE reloads a script when its copy changes: edit, save, and the
//! game runs the new script.
//!
//! The player's own scripts have a folder too. An update replaces a mod's folder whole, so theirs is outside them all.

use std::collections::{HashMap, HashSet};
use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Condvar, Mutex, MutexGuard, PoisonError};
use std::thread::JoinHandle;
use std::time::{Duration, SystemTime};

const SCAN_EVERY: Duration = Duration::from_secs(1);
/// VISE keeps its scripts' saved data in this folder of the script folder; nothing is copied into it.
const SAVED_DATA: &str = ".data";
/// Ends the name of a copy that is not complete yet.
pub const PARTIAL: &str = ".vise-sync";

/// Told what happened; `true` for a problem.
pub type Report = Box<dyn Fn(bool, &str) + Send + Sync>;

/// What tells one version of a file from the next.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Stamp {
    modified: Option<SystemTime>,
    len: u64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
struct Source {
    path: PathBuf,
    stamp: Stamp,
}

#[derive(Debug, Default, PartialEq, Eq)]
struct Changes {
    copied: Vec<PathBuf>,
    removed: Vec<PathBuf>,
    failed: Vec<(PathBuf, String)>,
    /// The player's files newly found to have the name of a mod's, which is used instead.
    hidden: Vec<PathBuf>,
}

#[derive(Default)]
struct Staged {
    /// The player's own folder. Any other folder's file of the same name is used instead, so an old copy of a `lib`
    /// module there does not take the place of the one an update brought.
    own: Option<PathBuf>,
    /// VISE's Windows companion scripts folder (`mods/vise/windows/scripts`), where Windows `.asi` plugins write
    /// `.luau` scripts at runtime. Lowest priority so it never hides a mod's or the player's file, and `.luau`-only.
    companion: Option<PathBuf>,
    /// In the order they were added; of two files of one name, the later folder's is used.
    dirs: Vec<PathBuf>,
    files: HashMap<PathBuf, Source>,
    /// Changes seen once, copied when the next look finds them unchanged: an editor may still be writing.
    pending: HashMap<PathBuf, Source>,
    /// Copies that failed and were reported, so each is reported once.
    reported: HashSet<PathBuf>,
    /// The player's files a mod's file is used instead of.
    hidden: HashSet<PathBuf>,
}

impl Staged {
    /// `settled_only` waits for a changed file to look the same twice.
    fn sync(&mut self, stage: &Path, settled_only: bool) -> Changes {
        let mut found = HashMap::new();
        let mut complete = true;
        let mut own = HashMap::new();
        if let Some(dir) = &self.own {
            complete &= scan(dir, dir, &mut own).is_ok();
        }
        let mut companion = HashMap::new();
        if let Some(dir) = &self.companion {
            match scan_filtered(dir, dir, &mut companion, is_luau) {
                Ok(()) => {}
                Err(err) if err.kind() == io::ErrorKind::NotFound => {}
                Err(_) => complete = false,
            }
        }
        for dir in &self.dirs {
            complete &= scan(dir, dir, &mut found).is_ok();
        }

        let mut changes = Changes::default();
        let hidden: HashSet<PathBuf> = own.keys().filter(|rel| found.contains_key(*rel)).cloned().collect();
        changes.hidden = hidden.difference(&self.hidden).cloned().collect();
        self.hidden = hidden;
        for (rel, source) in own {
            found.entry(rel).or_insert(source);
        }
        for (rel, source) in companion {
            found.entry(rel).or_insert(source);
        }

        for (rel, source) in &found {
            if self.files.get(rel) == Some(source) {
                self.pending.remove(rel);
                continue;
            }
            if settled_only && self.pending.get(rel) != Some(source) {
                self.pending.insert(rel.clone(), source.clone());
                continue;
            }
            self.pending.remove(rel);
            match copy_whole(&source.path, &stage.join(rel)) {
                Ok(()) => {
                    self.reported.remove(rel);
                    self.files.insert(rel.clone(), source.clone());
                    changes.copied.push(rel.clone());
                }
                Err(err) => {
                    if self.reported.insert(rel.clone()) {
                        changes.failed.push((rel.clone(), err.to_string()));
                    }
                }
            }
        }

        // A folder that could not be read whole says nothing about which files are gone.
        if complete {
            self.pending.retain(|rel, _| found.contains_key(rel));
            let gone: Vec<PathBuf> =
                self.files.keys().filter(|rel| !found.contains_key(*rel)).cloned().collect();
            for rel in gone {
                match fs::remove_file(stage.join(&rel)) {
                    Err(err) if err.kind() != io::ErrorKind::NotFound => {}
                    _ => {
                        self.files.remove(&rel);
                        changes.removed.push(rel);
                    }
                }
            }
        }
        changes.copied.sort();
        changes.removed.sort();
        changes.hidden.sort();
        changes
    }
}

fn is_luau(path: &Path) -> bool {
    path.extension().and_then(|e| e.to_str()).is_some_and(|e| e.eq_ignore_ascii_case("luau"))
}

/// Adds every regular file below `dir` to `found`, by its path from `root`. Links are left out, as they may point
/// anywhere.
fn scan(root: &Path, dir: &Path, found: &mut HashMap<PathBuf, Source>) -> io::Result<()> {
    scan_filtered(root, dir, found, |_| true)
}

fn scan_filtered(
    root: &Path,
    dir: &Path,
    found: &mut HashMap<PathBuf, Source>,
    include: fn(&Path) -> bool,
) -> io::Result<()> {
    for entry in fs::read_dir(dir)? {
        let path = entry?.path();
        let Ok(rel) = path.strip_prefix(root) else {
            continue;
        };
        if rel == Path::new(SAVED_DATA) {
            continue;
        }
        let meta = fs::symlink_metadata(&path)?;
        if meta.is_dir() {
            scan_filtered(root, &path, found, include)?;
        } else if meta.is_file() && include(&path) {
            let stamp = Stamp { modified: meta.modified().ok(), len: meta.len() };
            let rel = rel.to_path_buf();
            found.insert(rel, Source { path, stamp });
        }
    }
    Ok(())
}

/// Every regular file below `dir`, by its path from there, but not the scripts' saved data.
pub fn files_below(dir: &Path) -> io::Result<Vec<PathBuf>> {
    let mut found = HashMap::new();
    scan(dir, dir, &mut found)?;
    Ok(found.into_keys().collect())
}

/// Copies through a second name, so `to` is never half a file.
fn copy_whole(from: &Path, to: &Path) -> io::Result<()> {
    if let Some(parent) = to.parent() {
        fs::create_dir_all(parent)?;
    }
    let mut name = to.file_name().unwrap_or_default().to_os_string();
    name.push(PARTIAL);
    let partial = to.with_file_name(name);
    let done = fs::copy(from, &partial).and_then(|_| fs::rename(&partial, to));
    if done.is_err() {
        let _ = fs::remove_file(&partial);
    }
    done
}

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

struct Shared {
    stage: PathBuf,
    staged: Mutex<Staged>,
    stop: Mutex<bool>,
    wake: Condvar,
    report: Report,
}

impl Shared {
    fn tell(&self, changes: &Changes, quiet: bool) {
        if !quiet {
            for rel in &changes.copied {
                (self.report)(false, &format!("script updated: {}", rel.display()));
            }
            for rel in &changes.removed {
                (self.report)(false, &format!("script removed: {}", rel.display()));
            }
        }
        for (rel, err) in &changes.failed {
            (self.report)(true, &format!("could not copy script {}: {err}", rel.display()));
        }
        if !changes.hidden.is_empty() {
            let names: Vec<_> = changes.hidden.iter().map(|rel| rel.display().to_string()).collect();
            (self.report)(
                true,
                &format!("not used from your scripts folder, as VISE or a mod has files of the same name: {}", names.join(", ")),
            );
        }
    }

    fn watch(&self) {
        loop {
            let stop = lock(&self.stop);
            let (stop, _) = self
                .wake
                .wait_timeout_while(stop, SCAN_EVERY, |stop| !*stop)
                .unwrap_or_else(PoisonError::into_inner);
            if *stop {
                return;
            }
            drop(stop);
            let changes = lock(&self.staged).sync(&self.stage, true);
            self.tell(&changes, false);
        }
    }
}

pub struct ScriptSync {
    shared: Arc<Shared>,
    thread: Mutex<Option<JoinHandle<()>>>,
}

impl ScriptSync {
    pub fn new(stage: PathBuf, report: Report) -> Self {
        Self {
            shared: Arc::new(Shared {
                stage,
                staged: Mutex::new(Staged::default()),
                stop: Mutex::new(false),
                wake: Condvar::new(),
                report,
            }),
            thread: Mutex::new(None),
        }
    }

    /// Copies the scripts in `dir` now and keeps them up to date from here on. False when it is no folder or was
    /// added before.
    pub fn add_dir(&self, dir: &Path) -> bool {
        if !dir.is_dir() {
            return false;
        }
        let changes = {
            let mut staged = lock(&self.shared.staged);
            if staged.dirs.iter().any(|known| known == dir) {
                return false;
            }
            staged.dirs.push(dir.to_path_buf());
            staged.sync(&self.shared.stage, false)
        };
        self.shared.tell(&changes, true);
        true
    }

    /// Makes `dir`, where the player keeps scripts of their own, if it is not there, and treats it as
    /// [`add_dir`](Self::add_dir) does a mod's folder, except that a mod's file of the same name is used instead.
    pub fn set_own_dir(&self, dir: &Path) -> io::Result<()> {
        fs::create_dir_all(dir)?;
        let changes = {
            let mut staged = lock(&self.shared.staged);
            staged.own = Some(dir.to_path_buf());
            staged.sync(&self.shared.stage, false)
        };
        self.shared.tell(&changes, true);
        Ok(())
    }

    /// Watches VISE's Windows companion scripts folder (`mods/vise/windows/scripts`) for `.luau` scripts written by
    /// plugins at runtime. It may not exist yet. Files there never hide a mod's or the player's scripts.
    pub fn set_companion_dir(&self, dir: &Path) {
        let changes = {
            let mut staged = lock(&self.shared.staged);
            staged.companion = Some(dir.to_path_buf());
            staged.sync(&self.shared.stage, false)
        };
        self.shared.tell(&changes, true);
    }

    /// Copies any new or changed files immediately without waiting for them to settle across two background scans.
    pub fn sync_now(&self) {
        let changes = lock(&self.shared.staged).sync(&self.shared.stage, false);
        self.shared.tell(&changes, false);
    }

    /// Starts watching the folders for changes.
    pub fn start(&self) -> io::Result<()> {
        let mut thread = lock(&self.thread);
        if thread.is_none() {
            let shared = Arc::clone(&self.shared);
            *thread = Some(
                std::thread::Builder::new().name("vise-scripts".to_owned()).spawn(move || shared.watch())?,
            );
        }
        Ok(())
    }

    /// Stops watching, and returns once the thread has ended.
    pub fn stop(&self) {
        *lock(&self.shared.stop) = true;
        self.shared.wake.notify_all();
        let thread = lock(&self.thread).take();
        if let Some(thread) = thread {
            let _ = thread.join();
        }
    }
}

impl Drop for ScriptSync {
    fn drop(&mut self) {
        self.stop();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicU32, Ordering};

    struct Folders(PathBuf);

    impl Folders {
        fn new() -> Self {
            static NEXT: AtomicU32 = AtomicU32::new(0);
            let root = std::env::temp_dir().join(format!(
                "vise-script-sync-{}-{}",
                std::process::id(),
                NEXT.fetch_add(1, Ordering::Relaxed)
            ));
            let _ = fs::remove_dir_all(&root);
            for dir in ["stage", "one", "two"] {
                fs::create_dir_all(root.join(dir)).unwrap();
            }
            Self(root)
        }

        fn path(&self, rel: &str) -> PathBuf {
            self.0.join(rel)
        }

        fn write(&self, rel: &str, text: &str) {
            let path = self.path(rel);
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(path, text).unwrap();
        }

        fn read(&self, rel: &str) -> Option<String> {
            fs::read_to_string(self.path(rel)).ok()
        }

        fn staged(&self, dirs: &[&str]) -> Staged {
            Staged { dirs: dirs.iter().map(|dir| self.path(dir)).collect(), ..Staged::default() }
        }
    }

    impl Drop for Folders {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn a_change_is_copied_once_it_has_settled() {
        let f = Folders::new();
        f.write("one/lib/a.luau", "old");
        let mut staged = f.staged(&["one"]);
        staged.sync(&f.path("stage"), false);
        assert_eq!(f.read("stage/lib/a.luau").as_deref(), Some("old"));

        f.write("one/lib/a.luau", "newer");
        assert_eq!(staged.sync(&f.path("stage"), true), Changes::default());
        assert_eq!(f.read("stage/lib/a.luau").as_deref(), Some("old"));

        let changes = staged.sync(&f.path("stage"), true);
        assert_eq!(changes.copied, [PathBuf::from("lib/a.luau")]);
        assert_eq!(f.read("stage/lib/a.luau").as_deref(), Some("newer"));
        assert_eq!(staged.sync(&f.path("stage"), true), Changes::default());
    }

    #[test]
    fn a_file_still_being_written_is_not_copied() {
        let f = Folders::new();
        let mut staged = f.staged(&["one"]);
        for text in ["1", "12", "123"] {
            f.write("one/a.luau", text);
            staged.sync(&f.path("stage"), true);
            assert_eq!(f.read("stage/a.luau"), None);
        }
        staged.sync(&f.path("stage"), true);
        assert_eq!(f.read("stage/a.luau").as_deref(), Some("123"));
    }

    #[test]
    fn the_later_folder_wins_and_the_earlier_returns_when_it_goes() {
        let f = Folders::new();
        f.write("one/a.luau", "one");
        f.write("two/a.luau", "two!");
        let mut staged = f.staged(&["one", "two"]);
        staged.sync(&f.path("stage"), false);
        assert_eq!(f.read("stage/a.luau").as_deref(), Some("two!"));

        fs::remove_file(f.path("two/a.luau")).unwrap();
        staged.sync(&f.path("stage"), false);
        assert_eq!(f.read("stage/a.luau").as_deref(), Some("one"));
    }

    #[test]
    fn a_mods_file_is_used_over_the_players_and_said_once() {
        let f = Folders::new();
        f.write("own/mine.luau", "mine");
        f.write("own/lib/kit.luau", "an old copy");
        f.write("one/lib/kit.luau", "updated");
        let mut staged = Staged { own: Some(f.path("own")), ..f.staged(&["one"]) };
        assert_eq!(staged.sync(&f.path("stage"), false).hidden, [PathBuf::from("lib/kit.luau")]);
        assert_eq!(f.read("stage/mine.luau").as_deref(), Some("mine"));
        assert_eq!(f.read("stage/lib/kit.luau").as_deref(), Some("updated"));
        assert_eq!(staged.sync(&f.path("stage"), false), Changes::default());

        fs::remove_file(f.path("one/lib/kit.luau")).unwrap();
        staged.sync(&f.path("stage"), false);
        assert_eq!(f.read("stage/lib/kit.luau").as_deref(), Some("an old copy"));
    }

    #[test]
    fn the_players_folder_is_made_and_used_whenever_it_is_set() {
        let f = Folders::new();
        f.write("one/a.luau", "a mod's");
        let told = Arc::new(Mutex::new(Vec::new()));
        let sync = ScriptSync::new(f.path("stage"), {
            let told = Arc::clone(&told);
            Box::new(move |problem, text| lock(&told).push((problem, text.to_owned())))
        });
        sync.set_own_dir(&f.path("data/user-scripts")).unwrap();
        assert!(f.path("data/user-scripts").is_dir());
        assert!(lock(&told).is_empty());

        // A mod that comes later still has its own file used.
        f.write("data/user-scripts/a.luau", "the player's");
        f.write("data/user-scripts/b.luau", "b");
        sync.add_dir(&f.path("one"));
        assert_eq!(f.read("stage/a.luau").as_deref(), Some("a mod's"));
        assert_eq!(f.read("stage/b.luau").as_deref(), Some("b"));
        let told = lock(&told);
        assert_eq!(told.len(), 1, "{told:?}");
        assert!(told[0].0 && told[0].1.ends_with(": a.luau"), "{told:?}");
    }

    #[test]
    fn a_deleted_script_goes_but_files_that_were_never_copied_stay() {
        let f = Folders::new();
        f.write("one/a.luau", "a");
        f.write("stage/.data/save.json", "save");
        f.write("stage/other.luau", "not ours");
        let mut staged = f.staged(&["one"]);
        staged.sync(&f.path("stage"), false);
        assert!(f.read("stage/a.luau").is_some());

        fs::remove_file(f.path("one/a.luau")).unwrap();
        let changes = staged.sync(&f.path("stage"), true);
        assert_eq!(changes.removed, [PathBuf::from("a.luau")]);
        assert_eq!(f.read("stage/a.luau"), None);
        assert_eq!(f.read("stage/.data/save.json").as_deref(), Some("save"));
        assert_eq!(f.read("stage/other.luau").as_deref(), Some("not ours"));
    }

    #[test]
    fn a_folder_that_cannot_be_read_removes_nothing() {
        let f = Folders::new();
        f.write("one/a.luau", "a");
        let mut staged = f.staged(&["one"]);
        staged.sync(&f.path("stage"), false);

        fs::rename(f.path("one"), f.path("moved")).unwrap();
        assert_eq!(staged.sync(&f.path("stage"), true).removed, Vec::<PathBuf>::new());
        assert_eq!(f.read("stage/a.luau").as_deref(), Some("a"));
    }

    #[test]
    fn saved_data_is_never_overwritten() {
        let f = Folders::new();
        f.write("one/.data/save.json", "from a mod");
        f.write("one/lib/.data/x.txt", "deeper is fine");
        f.write("stage/.data/save.json", "the player's");
        f.staged(&["one"]).sync(&f.path("stage"), false);
        assert_eq!(f.read("stage/.data/save.json").as_deref(), Some("the player's"));
        assert_eq!(f.read("stage/lib/.data/x.txt").as_deref(), Some("deeper is fine"));
    }

    #[test]
    fn a_failed_copy_is_reported_once_and_tried_again() {
        let f = Folders::new();
        f.write("one/a.luau", "a");
        fs::create_dir_all(f.path("stage/a.luau/in-the-way")).unwrap();
        let mut staged = f.staged(&["one"]);
        assert_eq!(staged.sync(&f.path("stage"), false).failed.len(), 1);
        assert_eq!(staged.sync(&f.path("stage"), false).failed.len(), 0);
        assert!(!f.path("stage/a.luau.vise-sync").exists());

        fs::remove_dir_all(f.path("stage/a.luau")).unwrap();
        staged.sync(&f.path("stage"), false);
        assert_eq!(f.read("stage/a.luau").as_deref(), Some("a"));
    }

    #[test]
    fn the_thread_copies_an_edit_and_ends_when_told() {
        let f = Folders::new();
        f.write("one/a.luau", "old");
        let sync = ScriptSync::new(f.path("stage"), Box::new(|_, _| {}));
        assert!(sync.add_dir(&f.path("one")));
        assert!(!sync.add_dir(&f.path("one")));
        assert_eq!(f.read("stage/a.luau").as_deref(), Some("old"));
        sync.start().unwrap();

        f.write("one/a.luau", "edited");
        let deadline = std::time::Instant::now() + Duration::from_secs(20);
        while f.read("stage/a.luau").as_deref() != Some("edited") {
            assert!(std::time::Instant::now() < deadline, "the edit was never copied");
            std::thread::sleep(Duration::from_millis(50));
        }
        sync.stop();
        assert!(lock(&sync.thread).is_none());
    }

    #[test]
    fn companion_dir_watches_luau_only_at_lowest_priority() {
        let f = Folders::new();
        let sync = ScriptSync::new(f.path("stage"), Box::new(|_, _| {}));
        let companion = f.path("windows/scripts");
        assert!(!companion.exists());
        sync.set_companion_dir(&companion);

        // Missing companion dir must not block staging or removing normal scripts.
        f.write("one/mod.luau", "mod");
        f.write("own/user.luau", "user");
        assert!(sync.add_dir(&f.path("one")));
        sync.set_own_dir(&f.path("own")).unwrap();
        assert_eq!(f.read("stage/mod.luau").as_deref(), Some("mod"));
        assert_eq!(f.read("stage/user.luau").as_deref(), Some("user"));

        // Plugin creates windows/scripts later and writes scripts + assets.
        f.write("windows/scripts/vicegarage.luau", "vg");
        f.write("windows/scripts/vicegarage/helper.luau", "helper");
        f.write("windows/scripts/vicegarage/icon.png", "png");
        f.write("windows/scripts/mod.luau", "shadowed-mod");
        f.write("windows/scripts/user.luau", "shadowed-user");
        sync.sync_now();

        assert_eq!(f.read("stage/vicegarage.luau").as_deref(), Some("vg"));
        assert_eq!(f.read("stage/vicegarage/helper.luau").as_deref(), Some("helper"));
        assert!(!f.path("stage/vicegarage/icon.png").exists());
        assert_eq!(f.read("stage/mod.luau").as_deref(), Some("mod"));
        assert_eq!(f.read("stage/user.luau").as_deref(), Some("user"));

        // Deleting a companion script removes its staged copy cleanly.
        fs::remove_file(f.path("windows/scripts/vicegarage.luau")).unwrap();
        sync.sync_now();
        assert!(!f.path("stage/vicegarage.luau").exists());
        assert_eq!(f.read("stage/vicegarage/helper.luau").as_deref(), Some("helper"));
    }
}
