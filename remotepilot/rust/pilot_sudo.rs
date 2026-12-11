//! Remote Pilot: Admin-Rechte für eine Sitzung, freigegeben vom Kunden.
//!
//! Der Kunde tippt sein Kennwort bei sich in Remote Pilot ein. Es bleibt nur im Speicher
//! dieses Rechners und wird über eine FIFO (Rechte 0600) ausschließlich an sudo geliefert:
//! Das Fern-Terminal bekommt RP_KENNWORT/RP_ASKPASS gesetzt, Pilot ruft `sudo -A` auf, sudo
//! startet das askpass-Skript, das nur antwortet, wenn sein Elternprozess sudo ist.
//! Weder der Techniker noch Pilot/Gemini sehen das Kennwort. Sitzungsende → alles gelöscht.

use std::path::PathBuf;

/// Gemeinsamer Ordner für FIFO und askpass-Skript (gleicher Pfad im Kunden-Fenster und
/// im Terminaldienst; im Flatpak auch vom Host aus sichtbar).
pub fn ordner() -> PathBuf {
    let run = std::env::var("XDG_RUNTIME_DIR").ok().filter(|s| !s.is_empty());
    if let (Some(run), Ok(id)) = (run.clone(), std::env::var("FLATPAK_ID")) {
        return PathBuf::from(run).join("app").join(id).join("pilot");
    }
    if let Some(run) = run {
        return PathBuf::from(run).join("remotepilot-pilot");
    }
    let nutzer = std::env::var("USER").unwrap_or_else(|_| "nutzer".into());
    PathBuf::from(format!("/tmp/remotepilot-{nutzer}"))
}

pub fn fifo() -> PathBuf {
    ordner().join("kennwort")
}

pub fn askpass() -> PathBuf {
    ordner().join("askpass")
}

/// Umgebung für das Fern-Terminal (Name, Wert).
pub fn umgebung() -> Vec<(String, String)> {
    vec![
        ("RP_KENNWORT".into(), fifo().to_string_lossy().into_owned()),
        ("RP_ASKPASS".into(), askpass().to_string_lossy().into_owned()),
    ]
}

#[cfg(unix)]
mod imp {
    use super::*;
    use std::io::Write;
    use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt, PermissionsExt};
    use std::sync::atomic::{AtomicU64, Ordering};
    use std::sync::Mutex;

    #[cfg(target_os = "linux")]
    const O_NONBLOCK: i32 = 0o4000;
    #[cfg(not(target_os = "linux"))]
    const O_NONBLOCK: i32 = 0x0004;

    static GENERATION: AtomicU64 = AtomicU64::new(0);
    static KENNWORT: Mutex<Option<String>> = Mutex::new(None);

    pub fn setzen(kennwort: String) -> bool {
        loeschen();
        if kennwort.is_empty() {
            return false;
        }
        let dir = ordner();
        if std::fs::DirBuilder::new().recursive(true).mode(0o700).create(&dir).is_err() {
            return false;
        }
        let _ = std::fs::set_permissions(&dir, std::fs::Permissions::from_mode(0o700));
        let f = fifo();
        let ok = std::process::Command::new("mkfifo")
            .arg("-m")
            .arg("600")
            .arg(&f)
            .status()
            .map(|s| s.success())
            .unwrap_or(false);
        if !ok {
            hbb_common::log::error!("Pilot: FIFO konnte nicht angelegt werden");
            return false;
        }
        let skript = format!(
            "#!/bin/sh\n\
             # Remote Pilot: liefert sudo das vom Kunden freigegebene Kennwort (nur für sudo).\n\
             case \"$(ps -o comm= -p \"$PPID\" 2>/dev/null)\" in *sudo*) ;; *) exit 1 ;; esac\n\
             F='{f}'\n\
             [ -p \"$F\" ] || exit 1\n\
             if command -v timeout >/dev/null 2>&1; then exec timeout 5 cat \"$F\"; fi\n\
             exec cat \"$F\"\n",
            f = f.to_string_lossy()
        );
        let a = askpass();
        if std::fs::write(&a, skript).is_err()
            || std::fs::set_permissions(&a, std::fs::Permissions::from_mode(0o700)).is_err()
        {
            let _ = std::fs::remove_file(&f);
            return false;
        }
        *KENNWORT.lock().unwrap() = Some(kennwort);
        let gen = GENERATION.fetch_add(1, Ordering::SeqCst) + 1;
        std::thread::spawn(move || {
            // Wartet (ohne zu blockieren) auf einen Leser – das askpass-Skript – und liefert einmal.
            while GENERATION.load(Ordering::SeqCst) == gen {
                let k = KENNWORT.lock().unwrap().clone();
                let Some(k) = k else { break };
                match std::fs::OpenOptions::new()
                    .write(true)
                    .custom_flags(O_NONBLOCK)
                    .open(&f)
                {
                    Ok(mut w) => {
                        let _ = w.write_all(format!("{k}\n").as_bytes());
                        drop(w);
                        std::thread::sleep(std::time::Duration::from_millis(500));
                    }
                    Err(_) => {}
                }
                std::thread::sleep(std::time::Duration::from_millis(100));
            }
        });
        hbb_common::log::info!("Pilot: Admin-Rechte für diese Sitzung freigegeben");
        true
    }

    pub fn loeschen() {
        GENERATION.fetch_add(1, Ordering::SeqCst);
        let war = KENNWORT.lock().unwrap().take().is_some();
        let _ = std::fs::remove_file(fifo());
        let _ = std::fs::remove_file(askpass());
        if war {
            hbb_common::log::info!("Pilot: Admin-Freigabe zurückgezogen");
        }
    }

    pub fn aktiv() -> bool {
        KENNWORT.lock().unwrap().is_some()
    }
}

#[cfg(not(unix))]
mod imp {
    pub fn setzen(_kennwort: String) -> bool {
        false
    }
    pub fn loeschen() {}
    pub fn aktiv() -> bool {
        false
    }
}

pub use imp::{aktiv, loeschen, setzen};
