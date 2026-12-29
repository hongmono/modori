//! The two programs behind the assistant, pi and omo, and the adapter through
//! which the hub talks with them. The hub fetches them from npm at the versions
//! it was tried with and keeps them in its own folder. What the user installed
//! for themselves stays as it is, and so do their logins, which both share.
//!
//! omo is not part of Modori and has a license of its own, the Sustainable Use
//! License: it may be used and passed on for free only. So it comes from its
//! makers and its license is named where it is installed.
use super::*;
use sha2::{Digest, Sha256};
use std::sync::OnceLock;

const PI: &str = "@earendil-works/pi-coding-agent";
/// Command, package, version and the file that is started.
const PACKAGES: [(&str, &str, &str, &str); 3] = [
    ("pi", PI, "1.10.0", "dist/bundle/cli.js"),
    ("omo", "omo-ai", "5.1.164", "bin/omo.js"),
    ("pi-acp", "pi-acp", "0.0.36", "dist/index.js"),
];
pub const LICENSES: &str = "The hub now fetches pi and pi-acp (MIT) and omo from npm.
omo has its own license, the Sustainable Use License: use and pass it on for free only.
https://github.com/code-yeongyu/oh-my-openagent/blob/dev/LICENSE.md";
/// The oldest Node.js that all of them run on.
const NODE: u32 = 24;

static HOME: OnceLock<PathBuf> = OnceLock::new();

fn wanted() -> Vec<String> {
    PACKAGES
        .iter()
        .map(|(_, name, version, _)| format!("{name}@{version}"))
        .collect()
}
fn folder(engines: &Path) -> PathBuf {
    let hash = format!("{:x}", Sha256::digest(wanted().join(" ")));
    engines.join(format!("pack-{}", &hash[..8]))
}
/// From here on the commands of this hub are found before others.
pub fn use_own(c: &Config) {
    let _ = HOME.set(folder(&c.dir.join("engines")));
}
/// The folder of the commands. It is made last, so it is there only when all is whole.
pub fn commands() -> Option<PathBuf> {
    let bin = HOME.get()?.join("bin");
    bin.is_dir().then_some(bin)
}
/// The main module of pi, for its login.
pub fn pi_module() -> Option<PathBuf> {
    let dir = commands()?.with_file_name("node_modules").join(PI);
    Some(dir.join("dist/index.js"))
}
/// Whether this computer can run them: Node.js with npm.
pub fn runnable() -> bool {
    let version = || {
        let node = engine::executable("node")?;
        let out = std::process::Command::new(node)
            .arg("--version")
            .output()
            .ok()?;
        let text = String::from_utf8(out.stdout).ok()?;
        let major = text.trim().trim_start_matches('v').split('.').next()?;
        major.parse::<u32>().ok()
    };
    engine::executable("npm").is_some() && version().is_some_and(|v| v >= NODE)
}
pub async fn install() -> Result<()> {
    if commands().is_some() {
        return Ok(());
    }
    let to = HOME.get().ok_or_else(|| anyhow!("no folder"))?;
    let npm = engine::executable("npm").ok_or_else(|| anyhow!("npm missing"))?;
    // An earlier try can have ended half way.
    let _ = fs::remove_dir_all(to);
    fs::create_dir_all(to)?;
    let run = tokio::process::Command::new(npm)
        .args(["install", "--no-fund", "--no-audit", "--omit=dev"])
        .args(["--loglevel=error", "--prefix"])
        .arg(to)
        .args(wanted())
        .current_dir(to)
        .env("PATH", engine::search_path())
        .stdin(std::process::Stdio::null())
        .kill_on_drop(true)
        .output();
    let out = tokio::time::timeout(Duration::from_secs(900), run).await??;
    ensure!(
        out.status.success(),
        "npm: {}",
        String::from_utf8_lossy(&out.stderr)
            .chars()
            .take(500)
            .collect::<String>()
    );
    link(to)
}
/// npm gives the command `pi` to a package inside omo, so the links are the hub's own.
fn link(to: &Path) -> Result<()> {
    use std::os::unix::fs::{PermissionsExt, symlink};
    let new = to.join("new");
    fs::create_dir_all(&new)?;
    for (command, name, _, file) in PACKAGES {
        let path = Path::new("../node_modules").join(name).join(file);
        let real = new.join(&path);
        ensure!(real.is_file(), "{command} is missing");
        fs::set_permissions(&real, fs::Permissions::from_mode(0o755))?;
        symlink(&path, new.join(command))?;
    }
    Ok(fs::rename(&new, to.join("bin"))?)
}
/// Versions of an earlier hub. Nothing of them runs when the hub starts.
pub fn tidy() {
    if commands().is_none() {
        return;
    }
    let Some(own) = HOME.get() else { return };
    for entry in own
        .parent()
        .into_iter()
        .flat_map(fs::read_dir)
        .flatten()
        .flatten()
    {
        let path = entry.path();
        if entry.file_name().to_string_lossy().starts_with("pack-")
            && path.file_name() != own.file_name()
            && fs::remove_dir_all(&path).is_err()
        {
            eprintln!("cannot remove an earlier version of the assistant's programs");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn the_commands_are_there_only_when_every_package_is() {
        let tmp = tempfile::tempdir().unwrap();
        let to = folder(tmp.path());
        let put = |(_, name, _, file): (&str, &str, &str, &str)| {
            let file = to.join("node_modules").join(name).join(file);
            fs::create_dir_all(file.parent().unwrap()).unwrap();
            fs::write(file, "").unwrap();
        };
        put(PACKAGES[0]);
        assert!(link(&to).is_err() && !to.join("bin").exists());
        let _ = fs::remove_dir_all(to.join("new"));
        PACKAGES.into_iter().for_each(put);
        link(&to).unwrap();
        for (command, ..) in PACKAGES {
            assert!(engine::executable_on(command, to.join("bin").as_os_str()).is_some());
        }
    }
}
