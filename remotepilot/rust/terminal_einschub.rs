        // Remote Pilot: Admin-Freigabe des Kunden (askpass) für sudo im Terminal.
        #[cfg(not(target_os = "windows"))]
        for (k, v) in crate::pilot_sudo::umgebung() {
            cmd.env(k, v);
        }
        // Remote Pilot: im Flatpak die Login-Shell des Nutzers auf dem Host starten,
        // nicht im Sandkasten (braucht --talk-name=org.freedesktop.Flatpak).
        #[cfg(target_os = "linux")]
        if std::path::Path::new("/.flatpak-info").exists() {
            cmd = CommandBuilder::new("flatpak-spawn");
            let mut a: Vec<String> = vec![
                "--host".into(),
                "--watch-bus".into(),
                "--env=TERM=xterm-256color".into(),
            ];
            for (k, v) in crate::pilot_sudo::umgebung() {
                a.push(format!("--env={k}={v}"));
            }
            a.push("/bin/sh".into());
            a.push("-c".into());
            a.push(r#"cd "$HOME"; s=$(getent passwd "$(id -un)" | cut -d: -f7); exec "${s:-/bin/bash}" -l"#.into());
            cmd.args(a);
            hbb_common::log::debug!("Flatpak: Shell per flatpak-spawn --host");
        }
