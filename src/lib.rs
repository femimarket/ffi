use std::sync::OnceLock;

mod flux2_dev_i2i;
mod flux2_klein_i2i;
mod flux2_pro;
mod ltx2_3a2v;
mod nano_banana2;
mod qwen3_6_35b_a3b;
mod qwen3_asr_flash;
mod z_image_turbo;

#[cfg(not(target_arch = "wasm32"))]
mod jni_api;

/// FFI symbols re-exported at the crate root so integration tests can call them.
#[cfg(not(target_arch = "wasm32"))]
pub use flux2_dev_i2i::native::rust_ffi_flux2_dev_i2i;
#[cfg(not(target_arch = "wasm32"))]
pub use flux2_klein_i2i::native::rust_ffi_flux2_klein_i2i;
#[cfg(not(target_arch = "wasm32"))]
pub use flux2_pro::native::rust_ffi_flux2_pro;
#[cfg(not(target_arch = "wasm32"))]
pub use ltx2_3a2v::native::rust_ffi_ltx2_3a2v;
#[cfg(not(target_arch = "wasm32"))]
pub use nano_banana2::native::rust_ffi_nano_banana2;
#[cfg(not(target_arch = "wasm32"))]
pub use qwen3_6_35b_a3b::native::rust_ffi_qwen3_6_35b_a3b;
#[cfg(not(target_arch = "wasm32"))]
pub use qwen3_asr_flash::native::rust_ffi_qwen3_asr_flash;
#[cfg(not(target_arch = "wasm32"))]
pub use z_image_turbo::native::rust_ffi_z_image_turbo;

pub(crate) const URL: &str = "https://femi.market/api";

pub const FALLBACK_IMAGE: &[u8] = include_bytes!("../assets/fallback.png");
pub const TOPUP_IMAGE: &[u8] = include_bytes!("../assets/topup.jpg");
pub const FALLBACK_VIDEO: &[u8] = include_bytes!("../assets/could-not-generate.mp4");
pub const TOPUP_VIDEO: &[u8] = include_bytes!("../assets/topup-video.mp4");

#[cfg(not(target_arch = "wasm32"))]
static RT: OnceLock<tokio::runtime::Runtime> = OnceLock::new();
#[cfg(not(target_arch = "wasm32"))]
pub(crate) fn rt() -> &'static tokio::runtime::Runtime {
    RT.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()
            .expect("tokio runtime")
    })
}

#[cfg(not(target_arch = "wasm32"))]
static CLIENT: OnceLock<reqwest::Client> = OnceLock::new();
#[cfg(not(target_arch = "wasm32"))]
pub(crate) fn client() -> &'static reqwest::Client {
    use std::time::Duration;
    CLIENT.get_or_init(|| {
        reqwest::Client::builder()
            .connect_timeout(Duration::from_secs(10))
            .timeout(Duration::from_secs(600))
            .build()
            .expect("reqwest client")
    })
}

#[cfg(target_arch = "wasm32")]
static CLIENT: OnceLock<reqwest::Client> = OnceLock::new();
#[cfg(target_arch = "wasm32")]
pub(crate) fn client() -> &'static reqwest::Client {
    CLIENT.get_or_init(reqwest::Client::new)
}

/// On 200 decode `action.file` base64 → real image bytes; on 402 → embedded
/// topup image; anything else → embedded fallback image.
pub(crate) fn resolve_image(status: u16, body: &[u8]) -> Vec<u8> {
    if status == 200 {
        if let Ok(json) = serde_json::from_slice::<serde_json::Value>(body) {
            if let Some(file) = json.pointer("/action/file").and_then(|v| v.as_str()) {
                if !file.is_empty() {
                    use base64::Engine;
                    if let Ok(data) = base64::engine::general_purpose::STANDARD.decode(file) {
                        if !data.is_empty() { return data; }
                    }
                }
            }
        }
    }
    if status == 402 { TOPUP_IMAGE.to_vec() } else { FALLBACK_IMAGE.to_vec() }
}

/// Same as resolve_image but for the video assets.
pub(crate) fn resolve_video(status: u16, body: &[u8]) -> Vec<u8> {
    if status == 200 {
        if let Ok(json) = serde_json::from_slice::<serde_json::Value>(body) {
            if let Some(file) = json.pointer("/action/file").and_then(|v| v.as_str()) {
                if !file.is_empty() {
                    use base64::Engine;
                    if let Ok(data) = base64::engine::general_purpose::STANDARD.decode(file) {
                        if !data.is_empty() { return data; }
                    }
                }
            }
        }
    }
    if status == 402 { TOPUP_VIDEO.to_vec() } else { FALLBACK_VIDEO.to_vec() }
}
