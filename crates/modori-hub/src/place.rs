//! Where an installation lives. Everything is in one folder of the user's home,
//! `~/.<slug>`. Only what the system reads itself, the login service, is outside.
//! A hub installed before 0.3.2 has its data in `~/.local/share/<slug>` and its
//! launcher in `~/.local/bin`. It works there until `relocate.rs` moves it.
use super::*;

#[derive(Clone, Debug, PartialEq)]
pub struct Place {
    pub root: PathBuf,
    /// The installed launcher, which the login service starts.
    pub bin: PathBuf,
}
impl Place {
    pub fn new(home: &Path) -> Self {
        let root = home.join(format!(".{SLUG}"));
        Self {
            bin: root.join("launcher").join(SLUG),
            root,
        }
    }
    pub fn at(home: &Path, root: PathBuf) -> Self {
        let new = Self::new(home);
        if root == new.root {
            return new;
        }
        Self {
            bin: home.join(".local/bin").join(SLUG),
            root,
        }
    }
    pub fn here() -> Result<Self> {
        Ok(Self::at(&home()?, root()?))
    }
    pub fn marker(&self) -> PathBuf {
        self.root.join("installed.json")
    }
    pub fn settings(&self) -> PathBuf {
        self.root.join("settings.json")
    }
    pub fn label(&self) -> String {
        format!("app.{SLUG}.hub")
    }
}
/// The folder of versions before 0.3.2. A hub made for one person uses `<slug>-hub`, never this one.
pub fn earlier(home: &Path) -> PathBuf {
    home.join(".local/share").join(SLUG)
}
fn used(root: &Path) -> Result<bool> {
    for name in ["settings.json", "installed.json", "hub.sqlite"] {
        if root.join(name).try_exists()? {
            return Ok(true);
        }
    }
    Ok(false)
}
/// An update from the app replaces the hub and nothing else, so an earlier
/// folder stays in use until the install command moves it.
pub fn root_in(home: &Path) -> Result<PathBuf> {
    let new = Place::new(home);
    if !new.settings().try_exists()? {
        let old = earlier(home);
        if used(&old)? {
            return Ok(old);
        }
    }
    Ok(new.root)
}
pub fn old_key(home: &Path) -> PathBuf {
    home.join(".config").join(SLUG).join("soniox.key")
}
/// The database can name a folder inside the hub's own from before a move.
pub fn moved(path: PathBuf) -> PathBuf {
    let Ok(home) = home() else { return path };
    moved_in(&home, path)
}
fn moved_in(home: &Path, path: PathBuf) -> PathBuf {
    let old = earlier(home);
    if let Ok(rest) = path.strip_prefix(&old)
        && !old.exists()
    {
        return Place::new(home).root.join(rest);
    }
    path
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn a_folder_of_an_earlier_version_is_used_until_it_is_moved() {
        let tmp = tempfile::tempdir().unwrap();
        let home = tmp.path();
        let new = Place::new(home);
        assert_eq!(root_in(home).unwrap(), new.root);
        let old = &earlier(home);
        fs::create_dir_all(old).unwrap();
        // An empty leftover is no installation.
        assert_eq!(root_in(home).unwrap(), new.root);
        fs::write(old.join("settings.json"), "{}").unwrap();
        assert_eq!(&root_in(home).unwrap(), old);
        let place = Place::at(home, old.clone());
        assert!(place.bin.starts_with(home.join(".local/bin")));
        fs::create_dir(&new.root).unwrap();
        assert_eq!(&root_in(home).unwrap(), old);
        fs::write(new.settings(), "{}").unwrap();
        assert_eq!(root_in(home).unwrap(), new.root);
        assert_eq!(Place::at(home, new.root.clone()), new);
        // Work in the database keeps its folder.
        let folder = old.join("workspace");
        assert_eq!(moved_in(home, folder.clone()), folder);
        fs::remove_dir_all(old).unwrap();
        assert_eq!(moved_in(home, folder), new.root.join("workspace"));
        assert_eq!(moved_in(home, "/elsewhere".into()), Path::new("/elsewhere"));
    }
}
