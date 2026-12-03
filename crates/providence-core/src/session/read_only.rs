//! A viewed scenario is never an editing baseline: once locked, no command,
//! history step, staged commit or import may change truth or revision.
use super::*;

impl EditorSession {
    /// One-way for the life of the session. Clones stay locked; persisted
    /// state never records the lock, because a view is not durable truth.
    pub fn lock_read_only(&mut self) {
        self.read_only = true;
    }

    pub fn is_read_only(&self) -> bool {
        self.read_only
    }

    pub(super) fn require_writable(&self) -> Result<(), SessionError> {
        if self.read_only {
            return Err(SessionError::ReadOnly);
        }
        Ok(())
    }
}
