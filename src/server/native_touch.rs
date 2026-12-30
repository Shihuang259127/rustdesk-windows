use std::ffi::c_void;

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct Contact {
    pub id: u32,
    pub phase: u32,
    pub x: i32,
    pub y: i32,
}

extern "C" {
    fn rd_touch_open() -> *mut c_void;
    fn rd_touch_close(device: *mut c_void);
    fn rd_touch_frame(device: *mut c_void, contacts: *const Contact, count: u32) -> u32;
}

pub(super) fn supported() -> bool {
    unsafe {
        let device = rd_touch_open();
        rd_touch_close(device);
        !device.is_null()
    }
}

// Each input thread owns its device. Never merge fingers from different peers.
#[derive(Default)]
pub(super) struct Touch {
    device: *mut c_void,
    active: Vec<Contact>,
}

fn next_frame(active: &mut Vec<Contact>, mut point: Contact) -> bool {
    if !(1..=10).contains(&point.id) {
        return false;
    }
    let existing = active.iter_mut().find(|p| p.id == point.id);
    match (point.phase, existing) {
        (1, None) => active.push(point),
        (2, Some(old)) => *old = point,
        (3, Some(old)) => {
            // Windows requires UP at the last injected position.
            point.x = old.x;
            point.y = old.y;
            *old = point;
        }
        _ => return false,
    }
    true
}

fn finish_frame(active: &mut Vec<Contact>) {
    active.retain(|p| p.phase != 3);
    for p in active {
        p.phase = 2;
    }
}

impl Touch {
    fn inject(&self) -> bool {
        let send = || unsafe {
            rd_touch_frame(self.device, self.active.as_ptr(), self.active.len() as u32)
        };
        let mut error = send();
        if error == 21 {
            // ERROR_NOT_READY: two frames in the same clock tick.
            std::thread::sleep(std::time::Duration::from_millis(1));
            error = send();
        }
        error == 0
    }

    pub fn input(&mut self, point: Contact) {
        if crate::platform::desktop_changed() {
            self.cancel();
            crate::platform::try_change_desktop();
            if crate::platform::desktop_changed() {
                return;
            }
        }
        if !next_frame(&mut self.active, point) {
            self.cancel();
            return;
        }
        if self.device.is_null() {
            self.device = unsafe { rd_touch_open() };
        }
        if self.device.is_null() || !self.inject() {
            self.cancel();
            return;
        }
        finish_frame(&mut self.active);
    }

    pub fn cancel(&mut self) {
        if !self.device.is_null() {
            if !self.active.is_empty() {
                for p in &mut self.active {
                    p.phase = 0;
                }
                self.inject();
            }
            unsafe { rd_touch_close(self.device) };
            self.device = std::ptr::null_mut();
        }
        self.active.clear();
    }
}

impl Drop for Touch {
    fn drop(&mut self) {
        self.cancel();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn point(id: u32, phase: u32, x: i32) -> Contact {
        Contact {
            id,
            phase,
            x,
            y: 50,
        }
    }

    #[test]
    fn each_frame_includes_stationary_fingers_and_lifts_at_last_position() {
        let mut active = Vec::new();
        assert!(next_frame(&mut active, point(1, 1, -750)));
        finish_frame(&mut active);
        assert!(next_frame(&mut active, point(2, 1, -500)));
        assert_eq!(active, [point(1, 2, -750), point(2, 1, -500)]);
        finish_frame(&mut active);
        assert!(next_frame(&mut active, point(1, 2, -780)));
        finish_frame(&mut active);
        assert!(next_frame(&mut active, point(1, 3, -781)));
        assert_eq!(active, [point(1, 3, -780), point(2, 2, -500)]);
        finish_frame(&mut active);
        assert!(next_frame(&mut active, point(2, 3, -500)));
        finish_frame(&mut active);
        assert!(active.is_empty());
        assert!(next_frame(&mut active, point(1, 1, 200)));
    }

    #[test]
    fn rejects_orphan_updates_duplicates_and_out_of_range_ids() {
        let mut active = Vec::new();
        assert!(!next_frame(&mut active, point(1, 2, 5)));
        assert!(!next_frame(&mut active, point(0, 1, 5)));
        assert!(!next_frame(&mut active, point(11, 1, 5)));
        assert!(next_frame(&mut active, point(1, 1, 5)));
        assert!(!next_frame(&mut active, point(1, 1, 6)));
        let mut touch = Touch {
            active,
            ..Default::default()
        };
        touch.cancel();
        assert!(!next_frame(&mut touch.active, point(1, 3, 5)));
    }
}
