use std::time::Duration;

/// One outstanding TestDelay. Retransmits share its tag and original send time
/// so they cannot reset the receive deadline or mask a stall from video QoS.
#[derive(Default)]
pub(super) struct Probe {
    tag: i64,
    retries: usize,
    last_retry: Duration,
    echoed_tag: bool,
}

impl Probe {
    pub(super) fn start(&mut self) -> i64 {
        self.tag = self.tag.saturating_add(1);
        self.retries = 0;
        self.last_retry = Duration::ZERO;
        self.tag
    }

    pub(super) fn retry(&mut self, elapsed: Duration) -> Option<i64> {
        // Also space retries after a delayed timer tick. No catch-up bursts.
        let gap = [5, 5, 10].get(self.retries)?;
        if elapsed.saturating_sub(self.last_retry) < Duration::from_secs(*gap) {
            return None;
        }
        self.last_retry = elapsed;
        self.retries += 1;
        Some(self.tag)
    }

    pub(super) fn accepts(&mut self, tag: i64) -> bool {
        // The login probe precedes tagging. Some older peers return zero.
        if tag == 0 {
            return !self.echoed_tag;
        }
        if tag != self.tag {
            return false;
        }
        self.echoed_tag = true;
        true
    }

    pub(super) fn retries(&self) -> usize {
        self.retries
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bounded_retries_share_the_original_probe() {
        let mut probe = Probe::default();
        let tag = probe.start();
        let sends: Vec<_> = (0..30)
            .filter_map(|s| probe.retry(Duration::from_secs(s)).map(|t| (s, t)))
            .collect();
        assert_eq!(sends, [(5, tag), (10, tag), (20, tag)]);
        assert_eq!(probe.retries(), 3);
        assert!(probe.accepts(tag));
        let next = probe.start();
        assert!(!probe.accepts(tag));
        assert!(!probe.accepts(0));
        assert!(probe.accepts(next));
        assert_eq!(probe.retries(), 0);
        assert_eq!(probe.retry(Duration::from_secs(4)), None);
    }

    #[test]
    fn delayed_tick_does_not_burst() {
        let mut probe = Probe::default();
        let tag = probe.start();
        assert_eq!(probe.retry(Duration::from_secs(12)), Some(tag));
        assert_eq!(probe.retry(Duration::from_secs(13)), None);
        assert_eq!(probe.retry(Duration::from_secs(17)), Some(tag));
    }

    #[test]
    fn untagged_login_and_legacy_replies_are_accepted() {
        let mut probe = Probe::default();
        assert!(probe.accepts(0));
        probe.start();
        assert!(probe.accepts(0));
        probe.start();
        assert!(probe.accepts(0));
    }
}
