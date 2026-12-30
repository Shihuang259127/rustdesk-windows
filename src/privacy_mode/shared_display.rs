//! Windows shares one overlay or virtual display across authorized remote desktops.
//! Lock order is PRIVACY_MODE then AUTHED_CONNS. Never call a driver with the list locked.
use super::*;
use crate::server::{AuthConnType, AuthedConn, AUTHED_CONNS};

fn supported(key: &str) -> bool {
    matches!(
        key,
        PRIVACY_MODE_IMPL_WIN_MAG
            | PRIVACY_MODE_IMPL_WIN_EXCLUDE_FROM_CAPTURE
            | PRIVACY_MODE_IMPL_WIN_VIRTUAL_DISPLAY
    )
}

pub(super) fn active(mode: &dyn PrivacyMode) -> bool {
    mode.pre_conn_id() != INVALID_PRIVACY_MODE_CONN_ID && supported(mode.get_impl_key())
}

fn desktop(c: &AuthedConn) -> bool {
    c.conn_type == AuthConnType::Remote
}

fn may_join(mode: Option<&dyn PrivacyMode>, c: &AuthedConn) -> bool {
    !desktop(c)
        || mode.map_or(true, |m| {
            m.pre_conn_id() == INVALID_PRIVACY_MODE_CONN_ID || (active(m) && c.can_share_display)
        })
}

pub(crate) fn register_connection(c: AuthedConn) -> bool {
    // Recheck after authentication: the desktop may have changed during the handshake.
    let mode = PRIVACY_MODE.lock().unwrap();
    if !may_join(mode.as_deref(), &c) {
        return false;
    }
    if let Some(m) = mode.as_deref().filter(|m| desktop(&c) && active(*m)) {
        notify(&c, PrivacyModeState::SharedDisplayOn, m.get_impl_key());
    }
    AUTHED_CONNS.lock().unwrap().push(c);
    true
}

fn notify(c: &AuthedConn, state: PrivacyModeState, key: &str) {
    let _ = c
        .sender
        .send(Data::PrivacyModeState((c.conn_id, state, key.to_owned())));
}

pub(super) fn notify_others(owner: i32, state: PrivacyModeState, key: &str) {
    for c in AUTHED_CONNS.lock().unwrap().iter() {
        if desktop(c) && c.conn_id != owner && c.can_share_display {
            notify(c, state.clone(), key);
        }
    }
}

pub(crate) fn set_share_permission(id: i32, enabled: bool) -> bool {
    let mode = PRIVACY_MODE.lock().unwrap();
    let mut connections = AUTHED_CONNS.lock().unwrap();
    if let Some(c) = connections
        .iter_mut()
        .find(|c| c.conn_id == id && desktop(c))
    {
        c.can_share_display = enabled;
        // The revoked peer must leave, without exposing another peer's desktop.
        return enabled || !mode.as_deref().is_some_and(active);
    }
    true
}

pub(super) fn has_other(mode: &dyn PrivacyMode, id: i32) -> bool {
    active(mode)
        && AUTHED_CONNS
            .lock()
            .unwrap()
            .iter()
            .any(|c| desktop(c) && c.conn_id != id)
}

pub(super) fn check_activation(mode: &dyn PrivacyMode, key: &str, id: i32) -> ResultType<()> {
    if mode.get_impl_key() != key && has_other(mode, id) {
        bail!(OCCUPIED);
    }
    if !supported(key) {
        return Ok(());
    }
    let connections = AUTHED_CONNS.lock().unwrap();
    if connections
        .iter()
        .any(|c| desktop(c) && !c.can_share_display)
    {
        bail!(OCCUPIED);
    }
    Ok(())
}

fn leave(mode: &mut dyn PrivacyMode, id: i32, next: Option<i32>) -> ResultType<()> {
    if mode.pre_conn_id() != id || id == INVALID_PRIVACY_MODE_CONN_ID {
        return Ok(());
    }
    if active(mode) {
        if let Some(next) = next {
            return mode.hand_over_privacy_screen(next);
        }
    }
    mode.turn_off_privacy(id, None)
}

pub(crate) fn defer_display_lock(id: i32) -> bool {
    let mode = PRIVACY_MODE.lock().unwrap();
    if !mode.as_deref().is_some_and(active) {
        return false;
    }
    let mut connections = AUTHED_CONNS.lock().unwrap();
    if let Some(c) = connections
        .iter_mut()
        .find(|c| desktop(c) && c.conn_id == id)
    {
        c.lock_on_display_exit = true;
        return true;
    }
    false
}

// The list is already authenticated. A file transfer or camera stream never owns
// a desktop, even if it was started by the same peer as the departing controller.
fn remove(connections: &mut Vec<AuthedConn>, id: i32, sharing: bool) -> (usize, Option<i32>, bool) {
    let mut lock = false;
    connections.retain(|c| {
        if c.conn_id == id {
            lock = c.lock_on_display_exit;
            false
        } else {
            true
        }
    });
    let remaining = connections.iter().filter(|c| desktop(c)).count();
    let next = connections
        .iter_mut()
        .find(|c| desktop(c) && c.can_share_display);
    if let Some(next) = next.filter(|_| sharing) {
        next.lock_on_display_exit |= lock;
        return (remaining, Some(next.conn_id), false);
    }
    (remaining, None, lock)
}

pub(crate) fn unregister_connection(id: i32) -> usize {
    let mut mode = PRIVACY_MODE.lock().unwrap();
    let (remaining, next, lock) = remove(
        &mut AUTHED_CONNS.lock().unwrap(),
        id,
        mode.as_deref().is_some_and(active),
    );
    if lock {
        crate::platform::lock_screen();
    }
    if let Some(mode) = mode.as_deref_mut() {
        if let Err(err) = leave(mode, id, next) {
            hbb_common::log::error!("Failed to restore privacy display: {err}");
        }
    }
    remaining
}

#[cfg(test)]
mod tests {
    use super::*;

    struct FakeDisplay {
        key: &'static str,
        owner: i32,
        restores: usize,
    }

    impl FakeDisplay {
        fn new() -> Self {
            Self {
                key: PRIVACY_MODE_IMPL_WIN_VIRTUAL_DISPLAY,
                owner: 1,
                restores: 0,
            }
        }
        fn disconnect(&mut self, peers: &mut Vec<AuthedConn>, id: i32) -> bool {
            let (_, next, lock) = remove(peers, id, active(self));
            leave(self, id, next).unwrap();
            lock
        }
    }

    impl PrivacyMode for FakeDisplay {
        fn is_async_privacy_mode(&self) -> bool {
            false
        }
        fn init(&self) -> ResultType<()> {
            Ok(())
        }
        fn clear(&mut self) {
            panic!("must keep the existing display")
        }
        fn turn_on_privacy(&mut self, _: i32) -> ResultType<bool> {
            panic!("must reuse the display")
        }
        fn turn_off_privacy(&mut self, id: i32, _: Option<PrivacyModeState>) -> ResultType<()> {
            assert_eq!(self.owner, id);
            self.restores += 1;
            self.owner = INVALID_PRIVACY_MODE_CONN_ID;
            Ok(())
        }
        fn get_impl_key(&self) -> &str {
            self.key
        }
        fn pre_conn_id(&self) -> i32 {
            self.owner
        }
        fn hand_over_privacy_screen(&mut self, next: i32) -> ResultType<()> {
            self.owner = next;
            Ok(())
        }
    }

    fn peer(id: i32) -> AuthedConn {
        AuthedConn {
            conn_id: id,
            conn_type: AuthConnType::Remote,
            can_share_display: true,
            lock_on_display_exit: false,
            session_key: Default::default(),
            sender: tokio::sync::mpsc::unbounded_channel().0,
            printer: false,
        }
    }

    #[test]
    fn either_disconnect_order_restores_only_once_and_defers_lock() {
        for (first, last) in [(1, 2), (2, 1)] {
            let mut display = FakeDisplay::new();
            let mut peers = vec![peer(first), peer(last)];
            peers[0].lock_on_display_exit = true;
            assert!(may_join(Some(&display), &peers[1]));
            assert!(!display.disconnect(&mut peers, first));
            assert_eq!((display.owner, display.restores), (last, 0));
            assert!(display.disconnect(&mut peers, last));
            assert!(!display.disconnect(&mut peers, last));
            assert_eq!((display.owner, display.restores), (0, 1));
        }
    }

    #[test]
    fn reconnect_before_old_connection_drops_keeps_same_display() {
        let mut display = FakeDisplay::new();
        let mut peers = vec![peer(1), peer(2), peer(3)];
        display.disconnect(&mut peers, 1);
        display.disconnect(&mut peers, 2);
        assert_eq!((display.owner, display.restores), (3, 0));
        display.disconnect(&mut peers, 3);
        assert_eq!(display.restores, 1);
    }

    #[test]
    fn revoking_one_peer_keeps_only_the_permitted_desktop() {
        let mut display = FakeDisplay::new();
        let mut peers = vec![peer(1), peer(2), peer(3)];
        peers[1].can_share_display = false;
        display.disconnect(&mut peers, 1);
        assert_eq!(display.owner, 3);
        display.disconnect(&mut peers, 2);
        assert_eq!(display.restores, 0);
        display.disconnect(&mut peers, 3);
        assert_eq!(display.restores, 1);
    }

    #[test]
    fn joined_peer_receives_correct_display_and_connection_id() {
        let mut c = peer(2);
        let (sender, mut rx) = tokio::sync::mpsc::unbounded_channel();
        c.sender = sender;
        for expected in [
            PRIVACY_MODE_IMPL_WIN_MAG,
            PRIVACY_MODE_IMPL_WIN_EXCLUDE_FROM_CAPTURE,
            PRIVACY_MODE_IMPL_WIN_VIRTUAL_DISPLAY,
        ] {
            notify(&c, PrivacyModeState::SharedDisplayOn, expected);
            assert!(matches!(rx.try_recv(),
                Ok(Data::PrivacyModeState((2, PrivacyModeState::SharedDisplayOn, key)))
                    if key == expected));
        }
    }

    #[test]
    fn other_services_do_not_hold_the_desktop() {
        let mut display = FakeDisplay::new();
        let mut peers = vec![peer(1)];
        for kind in [
            AuthConnType::FileTransfer,
            AuthConnType::Terminal,
            AuthConnType::ViewCamera,
            AuthConnType::PortForward,
        ] {
            let mut c = peer(peers.len() as i32 + 1);
            c.conn_type = kind;
            peers.push(c);
        }
        display.disconnect(&mut peers, 1);
        assert_eq!(peers.len(), 4);
        assert_eq!(display.restores, 1);
    }

    #[test]
    fn both_overlay_backends_preserve_privacy_until_last_disconnect() {
        for key in [
            PRIVACY_MODE_IMPL_WIN_MAG,
            PRIVACY_MODE_IMPL_WIN_EXCLUDE_FROM_CAPTURE,
        ] {
            for (first, last) in [(1, 2), (2, 1)] {
                let mut display = FakeDisplay::new();
                display.key = key;
                let mut peers = vec![peer(1), peer(2)];
                assert!(may_join(Some(&display), &peers[1]));
                let mut denied = peer(3);
                denied.can_share_display = false;
                assert!(!may_join(Some(&display), &denied));
                display.disconnect(&mut peers, first);
                assert_eq!((display.owner, display.restores), (last, 0));
                display.disconnect(&mut peers, last);
                assert_eq!(display.restores, 1);
            }
        }
    }

    #[test]
    fn denied_peer_and_exclusive_mode_do_not_share() {
        let mut display = FakeDisplay::new();
        let mut c = peer(2);
        c.can_share_display = false;
        assert!(!may_join(Some(&display), &c));
        display.key = "unknown_exclusive_mode";
        assert!(!may_join(Some(&display), &peer(2)));
        display.disconnect(&mut vec![peer(1), peer(2)], 1);
        assert_eq!(display.restores, 1);
        assert!(may_join(Some(&display), &c));
    }
}
