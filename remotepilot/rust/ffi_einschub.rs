
// Remote Pilot: Admin-Freigabe des Kunden für diese Sitzung (Kennwort bleibt lokal).
pub fn cm_pilot_sudo_set(password: String) -> SyncReturn<bool> {
    SyncReturn(crate::pilot_sudo::setzen(password))
}

pub fn cm_pilot_sudo_clear() -> SyncReturn<()> {
    crate::pilot_sudo::loeschen();
    SyncReturn(())
}

pub fn cm_pilot_sudo_active() -> SyncReturn<bool> {
    SyncReturn(crate::pilot_sudo::aktiv())
}
