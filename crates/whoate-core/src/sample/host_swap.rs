//! Swap I/O rates from cumulative VM page counters and monotonic sample times.
use std::time::Instant;

#[derive(Default)]
pub struct SwapMeter {
    previous: Option<(u64, u64, Instant)>,
}

impl SwapMeter {
    pub const fn new() -> Self {
        Self { previous: None }
    }

    pub fn reset(&mut self) {
        self.previous = None;
    }

    pub fn sample(
        &mut self,
        swapins: u64,
        swapouts: u64,
        page_size: u64,
        now: Instant,
    ) -> (Option<f64>, Option<f64>) {
        let Some((old_in, old_out, then)) = self.previous.replace((swapins, swapouts, now)) else {
            return (None, None);
        };
        let Some(elapsed) = now.checked_duration_since(then) else {
            return (None, None);
        };
        if elapsed.is_zero() || page_size == 0 || swapins < old_in || swapouts < old_out {
            return (None, None);
        }
        // Subtract before converting to retain small differences of large counters.
        let rate = |delta: u64| delta as f64 * page_size as f64 / elapsed.as_secs_f64();
        let (input, output) = (rate(swapins - old_in), rate(swapouts - old_out));
        if !input.is_finite() || !output.is_finite() {
            return (None, None);
        }
        (Some(input), Some(output))
    }
}
