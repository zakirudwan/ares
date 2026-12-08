//! PBKDF2-HMAC-SHA256 key derivation for the encrypted config backup,
//! ported from `ConfigBackupCodec._deriveKey` in
//! `lib/core/services/config_backup.dart`.
//!
//! Crypto on bytes only: the passphrase never leaves the process, the
//! envelope, AES-GCM and every error message stay Dart. Async so the
//! deliberately expensive iteration count runs on the FRB thread pool,
//! never the UI thread. The iteration count is the caller's; it is
//! never lowered for speed.

/// Derive the 32-byte backup key. Byte-identical to Dart
/// `Pbkdf2(macAlgorithm: Hmac.sha256(), bits: 256)`.
pub async fn derive_backup_key(
    passphrase: Vec<u8>,
    salt: Vec<u8>,
    iterations: u32,
) -> Vec<u8> {
    let mut key = [0u8; 32];
    pbkdf2::pbkdf2_hmac::<sha2::Sha256>(&passphrase, &salt, iterations, &mut key);
    key.to_vec()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hex(bytes: &[u8]) -> String {
        bytes.iter().map(|b| format!("{b:02x}")).collect()
    }

    #[test]
    fn rfc7914_vectors() {
        // RFC 7914 PBKDF2-HMAC-SHA256 test vectors, dkLen 32.
        let key = futures_block_on(derive_backup_key(
            b"password".to_vec(),
            b"salt".to_vec(),
            1,
        ));
        assert_eq!(
            hex(&key),
            "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b"
        );
        let key = futures_block_on(derive_backup_key(
            b"password".to_vec(),
            b"salt".to_vec(),
            4096,
        ));
        assert_eq!(
            hex(&key),
            "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a"
        );
    }

    fn futures_block_on<F: std::future::Future>(future: F) -> F::Output {
        use std::task::{Context, Poll};
        let mut future = Box::pin(future);
        let waker = std::task::Waker::noop();
        let mut context = Context::from_waker(waker);
        loop {
            if let Poll::Ready(output) = future.as_mut().poll(&mut context) {
                return output;
            }
        }
    }
}
