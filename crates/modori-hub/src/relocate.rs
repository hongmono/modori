//! Moves an installation from the folder of an earlier version into `~/.<slug>`.
//!
//! Before the first change, `moving/` in the folder gets a copy of every file the
//! move changes, and then `journal.json`. While the journal exists the move is not
//! done, and `undo` puts everything back from it, also in a later run after the
//! computer went off. The launcher and the voice key outside the folder are deleted
//! only when the hub has answered from its new place.
use super::*;
use super::{
    place::Place,
    setup::{self, Issue},
    update::VERSION,
};
use anyhow::Context;
use regex::Regex;

const SAVED: &str = "moving";
/// A program or note that names the hub's folder is smaller than this.
const TEXT: u64 = 1024 * 1024;

fn saved(place: &Place) -> PathBuf {
    place.root.join(SAVED)
}
fn journal(place: &Place) -> PathBuf {
    saved(place).join("journal.json")
}
pub fn unfinished(place: &Place) -> bool {
    journal(place).is_file()
}

/// A folder that is a link or on another disk cannot be renamed into the home folder.
fn movable(old: &Place, new: &Place, home: &Path) -> Result<()> {
    ensure!(new.root.symlink_metadata().is_err(), Issue::Taken);
    ensure!(
        old.root.symlink_metadata()?.is_dir() && same_disk(&old.root, home)?,
        Issue::Fixed
    );
    Ok(())
}
fn same_disk(a: &Path, b: &Path) -> Result<bool> {
    use std::os::unix::fs::MetadataExt;
    Ok(a.metadata()?.dev() == b.metadata()?.dev())
}
fn rename(from: &Place, to: &Place) -> Result<()> {
    match fs::rename(&from.root, &to.root) {
        Err(e) if e.kind() == std::io::ErrorKind::CrossesDevices => Err(e).context(Issue::Fixed),
        done => Ok(done?),
    }
}

/// Finds what the hub had outside `~/.<slug>` in a text, in any way of writing it.
struct Paths(Vec<(Regex, String)>);
impl Paths {
    fn new(home: &Path, old: &Path) -> Result<Self> {
        let home = regex::escape(&home.to_string_lossy());
        let start = format!(r"({home}|~|\$HOME|\$\{{HOME\}})/");
        let name = regex::escape(&old.file_name().unwrap_or_default().to_string_lossy());
        let slug = regex::escape(SLUG);
        let rule = |tail: String, to: &str| -> Result<_> {
            // The end of the name, so that `<slug>-hub` and `<slug>.bak` stay.
            let find = format!(r"{start}{tail}(\.?(?:[^\w.-]|$))");
            Ok((Regex::new(&find)?, format!("${{1}}/.{SLUG}{to}${{2}}")))
        };
        let rules = vec![
            rule(format!(r"\.local/share/{name}"), "")?,
            rule(
                format!(r"\.config/{slug}/soniox\.key"),
                "/secrets/soniox.key",
            )?,
            rule(format!(r"\.local/bin/{slug}"), &format!("/launcher/{SLUG}"))?,
        ];
        Ok(Self(rules))
    }
    fn change(&self, text: &str) -> Option<String> {
        let mut out = text.to_owned();
        for (find, to) in &self.0 {
            out = find.replace_all(&out, to.as_str()).into_owned();
        }
        (out != text).then_some(out)
    }
}
/// Every small file of the working folder, apart from logs and what other tools keep.
fn texts(dir: &Path, out: &mut Vec<PathBuf>) {
    for entry in fs::read_dir(dir).into_iter().flatten().flatten() {
        let (path, name) = (entry.path(), entry.file_name());
        // This does not follow links.
        match entry.metadata() {
            Ok(m) if m.is_dir() => {
                if !["logs", "history", "node_modules", ".git"]
                    .iter()
                    .any(|x| name == *x)
                {
                    texts(&path, out);
                }
            }
            Ok(m) if m.is_file() && m.len() <= TEXT => out.push(path),
            _ => (),
        }
    }
}
/// Writes over a file and keeps what it may do, such as run.
fn replace(path: &Path, data: &[u8]) -> Result<()> {
    let mode = path.metadata()?.permissions();
    atomic(path, data)?;
    Ok(fs::set_permissions(path, mode)?)
}
/// Settings, programs, schedules and notes keep finding their files.
fn rewrite(new: &Place, paths: &Paths) -> Result<()> {
    let mut files = vec![new.settings()];
    texts(&new.root.join("workspace"), &mut files);
    for file in files {
        let Ok(text) = fs::read_to_string(&file) else {
            continue;
        };
        if let Some(changed) = paths.change(&text) {
            let copy = saved(new).join("files").join(file.strip_prefix(&new.root)?);
            atomic(&copy, text.as_bytes())?;
            replace(&file, changed.as_bytes())?;
        }
    }
    Ok(())
}
fn restore(new: &Place) -> Result<()> {
    let copies = saved(new).join("files");
    let mut files = Vec::new();
    texts(&copies, &mut files);
    for copy in files {
        replace(
            &new.root.join(copy.strip_prefix(&copies)?),
            &fs::read(&copy)?,
        )?;
    }
    Ok(())
}
fn copy(from: &Path, to: &Path) -> Result<bool> {
    if !from.try_exists()? {
        return Ok(false);
    }
    atomic(to, &fs::read(from)?)?;
    Ok(true)
}

/// The caller holds the lock in the folder. It stays held when the folder is renamed.
pub async fn relocate(old: &Place) -> Result<V> {
    let home = home()?;
    let new = Place::new(&home);
    movable(old, &new, &home)?;
    let image = fs::read(env::current_exe()?)?;
    let installed = old.marker().try_exists()?;
    let mut state = V::Null;
    if installed {
        state = setup::load_state(old)?;
        // The engine has to be there, because the hub is stopped and started.
        setup::ready(old, &state, false)?;
    } else {
        // Only data is left there. A hub started by hand may still use it.
        setup::available(old)?;
        ensure!(!old.bin.try_exists()?, Issue::Conflict);
        let (client, base) = engine::local_client(&old.root.join("engine.sock"))?;
        let asked = client
            .get(format!("{base}/service"))
            .timeout(Duration::from_secs(1));
        ensure!(asked.send().await.is_err(), Issue::Conflict);
    }

    let kept = saved(old);
    let _ = fs::remove_dir_all(&kept);
    copy(&old.marker(), &kept.join("installed.json"))?;
    let settings = copy(&old.settings(), &kept.join("settings.json"))?;
    let running = copy(&setup::unit(old)?, &kept.join("unit"))?;
    let key = super::place::old_key(&home);
    let inside = "secrets/soniox.key";
    let bring = key.is_file() && !old.root.join(inside).try_exists()?;
    atomic(
        &journal(old),
        &serde_json::to_vec(
            &json!({"old":old.root,"installed":installed,"settings":settings,
            "running":running,"key":bring}),
        )?,
    )?;

    let result: Result<V> = async {
        if installed {
            setup::halt(old, &mut state).await?;
        }
        rename(old, &new)?;
        rewrite(&new, &Paths::new(&home, &old.root)?)?;
        if bring {
            copy(&key, &new.root.join(inside))?;
        }
        if !installed {
            return setup::install(&new, &image).await;
        }
        merge(
            &mut state,
            json!({"label":new.label(),"version":VERSION,
                "binaryHash":setup::write_launcher(&new, &image)?}),
        );
        setup::save(&new, &state)?;
        setup::start(&new, &mut state).await?;
        let settings = read_json(new.settings())?;
        Ok(json!({"url":setup::address(&state),"engine":settings["engine"]}))
    }
    .await;
    let at = if unfinished(&new) { &new } else { old };
    let mut done = match result {
        Ok(done) => done,
        Err(err) => {
            match undo(at).await {
                Ok(_) => eprintln!("The move failed. Everything is back in its earlier place."),
                Err(e) => eprintln!(
                    "The move failed and is not undone yet ({e:#}). Run the install command again."
                ),
            }
            return Err(err);
        }
    };
    // From here on the new place counts. What is left over does no harm.
    fs::remove_file(journal(&new))?;
    if installed {
        setup::undone(setup::remove_launcher(old));
    }
    if bring {
        let _ = fs::remove_file(&key);
        let _ = key.parent().map(fs::remove_dir);
    }
    let _ = fs::remove_dir_all(saved(&new));
    done["moved"] = json!(true);
    Ok(done)
}

/// Every step may have happened or not, and may be repeated.
pub async fn undo(at: &Place) -> Result<Place> {
    let home = home()?;
    let new = Place::new(&home);
    let plan = read_json(journal(at))?;
    if *at == new {
        let mut state = read_json(new.marker()).unwrap_or_default();
        if setup::unit(&new)?.try_exists()? && state.is_object() {
            setup::halt(&new, &mut state).await?;
        }
        let _ = fs::remove_dir_all(new.root.join("launcher"));
        if flag(&plan["key"]) {
            let _ = fs::remove_file(new.root.join("secrets/soniox.key"));
            let _ = fs::remove_dir(new.root.join("secrets"));
        }
        restore(&new)?;
        for (name, was) in [
            ("installed.json", "installed"),
            ("settings.json", "settings"),
        ] {
            if flag(&plan[was]) {
                copy(&saved(&new).join(name), &new.root.join(name))?;
            } else {
                let _ = fs::remove_file(new.root.join(name));
            }
        }
        let old = Place {
            root: s(&plan["old"]).into(),
            ..new.clone()
        };
        ensure!(old.root.symlink_metadata().is_err(), Issue::Taken);
        rename(&new, &old)?;
    }
    let old = Place::at(&home, s(&plan["old"]).into());
    if flag(&plan["running"]) {
        let mut state = setup::load_state(&old)?;
        let served = flag(&state["serve"]);
        // A hub that answers without its unit would not start at the next login.
        if setup::probe(&old, &state).await.is_none() || !setup::unit(&old)?.try_exists()? {
            setup::halt(&old, &mut state).await?;
            let unit = fs::read(saved(&old).join("unit"))?;
            setup::launch(&old, &mut state, Some(unit)).await?;
        }
        if served {
            // The hub runs. Its address follows when Tailscale answers again.
            setup::undone(setup::serve(&old, &mut state));
        }
    } else if flag(&plan["installed"]) {
        copy(&saved(&old).join("installed.json"), &old.marker())?;
    }
    fs::remove_file(journal(&old))?;
    let _ = fs::remove_dir_all(saved(&old));
    Ok(old)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn only_the_hubs_own_paths_are_changed() {
        if SLUG != "modori" {
            return;
        }
        let home = Path::new("/home/a.b");
        let paths = Paths::new(home, &home.join(".local/share/modori")).unwrap();
        for (text, expected) in [
            ("/home/a.b/.local/share/modori", "/home/a.b/.modori"),
            (
                r#"{"workspace":"/home/a.b/.local/share/modori/workspace","b":"~/.local/share/modori"}"#,
                r#"{"workspace":"/home/a.b/.modori/workspace","b":"~/.modori"}"#,
            ),
            ("cd $HOME/.local/share/modori.", "cd $HOME/.modori."),
            (
                "a:~/.local/share/modori:~/.local/share/modori/x",
                "a:~/.modori:~/.modori/x",
            ),
            (
                "\"~/.local/bin/modori\" send x",
                "\"~/.modori/launcher/modori\" send x",
            ),
            (
                "${HOME}/.config/modori/soniox.key",
                "${HOME}/.modori/secrets/soniox.key",
            ),
        ] {
            assert_eq!(paths.change(text).as_deref(), Some(expected));
        }
        for same in [
            "/home/a.b/.local/share/modori-hub/x",
            "/home/a.b/.local/share/modori.bak",
            "/home/axb/.local/share/modori",
            "/home/a.b/.local/bin/modori-test",
            "/home/a.b/.config/modori/other",
        ] {
            assert_eq!(paths.change(same), None, "{same}");
        }
    }
}
