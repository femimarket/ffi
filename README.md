# Rust FFI AI API Client

A cross-platform Rust library providing a unified interface to the **Femi Market** AI API. It wraps various generative AI models (image generation, video generation, LLM chat, and audio transcription) behind a safe, high-level Rust API and exposes stable C-compatible FFI symbols for integration with native mobile apps (Android via JNI, iOS via Objective-C/Swift) and web browsers (WASM).

## Features

- **Multi-Model Support**: Wrappers for Flux 2 (Dev, Klein, Pro), Z Image Turbo, Nano Banana 2, LTX-2 (Audio-to-Video), Qwen 3 (LLM), and Qwen 3 ASR (Audio Transcription).
- **Cross-Platform Compilation**:
  - **Native (Linux/macOS/Windows)**: Exposes `extern "C"` functions for direct FFI usage.
  - **Android**: Generates JNI bindings via `src/jni_api.rs` for seamless Kotlin/Java integration.
  - **WebAssembly**: Exposes `async` functions via `wasm-bindgen` for browser usage.
- **Resilient Error Handling**: Automatically handles HTTP errors, authentication failures (402 Top-up), and timeouts by returning embedded fallback assets (images/videos) or specific error strings.
- **Cancellation Support**: Native FFI functions accept a `cancel_flag` pointer. If set, the operation can be aborted mid-flight, returning a fallback asset immediately.
- **Unified Response Format**: All functions return raw bytes (`Vec<u8>` or `*mut u8`), allowing the caller to handle images, videos, or JSON text uniformly.

## Architecture

The project is structured around a shared core logic pattern repeated across model-specific modules.

### Directory Structure

```text
src/
├── lib.rs              # Crate root, shared utilities (client, runtime, fallback assets)
├── jni_api.rs          # JNI bindings for Android
├── flux2_dev_i2i.rs    # Flux 2 Dev Image-to-Image
├── flux2_klein_i2i.rs  # Flux 2 Klein Image-to-Image
├── flux2_pro.rs        # Flux 2 Pro Text-to-Image
├── z_image_turbo.rs    # Z Image Turbo Text-to-Image
├── nano_banana2.rs     # Nano Banana 2 Text-to-Image
├── ltx2_3a2v.rs        # LTX-2 Audio-to-Video
├── qwen3_6_35b_a3b.rs  # Qwen 3 LLM Chat
└── qwen3_asr_flash.rs  # Qwen 3 ASR Transcription
tests/
└── ...                 # Integration tests for each endpoint
```

### Core Logic Pattern

Each model module (e.g., `flux2_pro.rs`) follows this structure:

1.  **`core_<model>` (Async)**: The target-agnostic async function. It constructs a JSON payload, sends a POST request to `https://femi.market/api` using basic auth, and processes the response.
    -   **Success (200)**: Decodes the base64 `action.file` field from the JSON response into raw bytes.
    -   **Top-up (402)**: Returns the embedded `TOPUP_IMAGE` or `TOPUP_VIDEO`.
    -   **Error/Fallback**: Returns `FALLBACK_IMAGE` or `FALLBACK_VIDEO`.
2.  **`native` Module (Non-WASM)**: Wraps `core_<model>` in an `extern "C"` function.
    -   Handles C-string conversion.
    -   Manages a global Tokio runtime (`crate::rt()`) to block on async calls.
    -   Implements cancellation via a polling loop on a `cancel_flag` pointer.
    -   Returns a raw pointer (`*mut u8`) and length (`*mut usize`) to the caller.
3.  **`wasm` Module (WASM32)**: Wraps `core_<model>` in a `#[wasm_bindgen]` async function, returning a `Uint8Array`.

### Shared Utilities (`src/lib.rs`)

-   **`client()`**: A singleton `reqwest::Client` with a 10s connect timeout and 600s read timeout.
-   **`rt()`**: A singleton `tokio::Runtime` (2 workers) for blocking async calls in native FFI.
-   **`resolve_image` / `resolve_video`**: Helper functions that parse the JSON response, extract base64 data, or return embedded fallback assets.
-   **Fallback Assets**: Embedded via `include_bytes!` from `assets/`:
    -   `fallback.png`, `topup.jpg`
    -   `could-not-generate.mp4`, `topup-video.mp4`

## Installation & Build

### Prerequisites

-   Rust Toolchain (stable)
-   For Android: `ndk`, `cargo-ndk` or `cargo-apk`
-   For WASM: `wasm-pack`

### Building

**Native (Linux/macOS/Windows):**
```bash
cargo build --release
```

**Android (JNI):**
```bash
# Requires cargo-ndk or similar toolchain
cargo ndk -t arm64-v8a -t armeabi-v7a build --release
```

**WebAssembly:**
```bash
wasm-pack build --target web
```

## Usage

### 1. Native / FFI Integration

The crate exposes stable C symbols. These are re-exported at the crate root for convenience.

**C Signature Example (Flux 2 Pro):**
```c
uint8_t* rust_ffi_flux2_pro(
    const char* user,
    const char* password,
    const char* prompt,
    const uint8_t* cancel_flag, // Pointer to atomic u8; set to non-zero to cancel
    size_t* out_len
);
```

**Rust Usage (Internal):**
```rust
use rust_ffi::rust_ffi_flux2_pro;

let user = CString::new("my_user").unwrap();
let pass = CString::new("my_pass").unwrap();
let prompt = CString::new("a red apple").unwrap();
let mut len = 0;

let ptr = rust_ffi_flux2_pro(
    user.as_ptr(),
    pass.as_ptr(),
    prompt.as_ptr(),
    std::ptr::null(), // No cancellation
    &mut len
);

if !ptr.is_null() {
    let bytes = unsafe { std::slice::from_raw_parts(ptr, len) };
    // Process bytes...
    unsafe { drop(Box::from_raw(std::slice::from_raw_parts_mut(ptr, len))); }
}
```

### 2. Android (JNI)

The `jni_api.rs` module automatically generates JNI functions mapped to Kotlin/Java methods. The naming convention follows:
`Java_<package_path>_<class_name>_<method_name>`

**Kotlin Example:**
```kotlin
// Assuming package: market.femi.kotlinapi
// Class: FemiApiJvm

external fun rustFfiFlux2Pro(
    user: String,
    password: String,
    prompt: String,
    cancelFlag: Long
): ByteArray

// Usage
val result = FemiApiJvm.rustFfiFlux2Pro("user", "pass", "cat", 0L)
```

### 3. WebAssembly (WASM)

**JavaScript/TypeScript Example:**
```javascript
import init, { wasm_flux2_pro } from './rust_ffi_wasm.js';

async function generate() {
    await init();
    const bytes = await wasm_flux2_pro("user", "pass", "dog");
    // bytes is a Uint8Array
    const blob = new Blob([bytes], { type: 'image/png' });
    const url = URL.createObjectURL(blob);
    console.log(url);
}
```

## API Reference

### Image Generation

| Function (Native) | Function (WASM) | Inputs | Description |
| :--- | :--- | :--- | :--- |
| `rust_ffi_flux2_pro` | `wasm_flux2_pro` | `user`, `pass`, `prompt` | Flux 2 Pro Text-to-Image |
| `rust_ffi_flux2_dev_i2i` | `wasm_flux2_dev_i2i` | `user`, `pass`, `image_b64`, `prompt` | Flux 2 Dev Image-to-Image |
| `rust_ffi_flux2_klein_i2i` | `wasm_flux2_klein_i2i` | `user`, `pass`, `image_b64`, `image2_b64`, `prompt` | Flux 2 Klein Image-to-Image (Multi-Image) |
| `rust_ffi_z_image_turbo` | `wasm_z_image_turbo` | `user`, `pass`, `prompt` | Z Image Turbo Text-to-Image |
| `rust_ffi_nano_banana2` | `wasm_nano_banana2` | `user`, `pass`, `prompt` | Nano Banana 2 Text-to-Image |

### Video Generation

| Function (Native) | Function (WASM) | Inputs | Description |
| :--- | :--- | :--- | :--- |
| `rust_ffi_ltx2_3a2v` | `wasm_ltx2_3a2v` | `user`, `pass`, `image_b64`, `audio_b64`, `prompt` | LTX-2 Audio-to-Video |

### LLM & Audio

| Function (Native) | Function (WASM) | Inputs | Description |
| :--- | :--- | :--- | :--- |
| `rust_ffi_qwen3_6_35b_a3b` | `wasm_qwen3_6_35b_a3b` | `user`, `pass`, `messages_json` | Qwen 3 LLM Chat. Input/Output is JSON array of messages. |
| `rust_ffi_qwen3_asr_flash` | `wasm_qwen3_asr_flash` | `user`, `pass`, `audio_b64` | Qwen 3 ASR. Returns lyrics/transcript string. |

## Testing

Integration tests are located in `tests/`. They require a live connection to the Femi Market API.

**Run Tests:**
```bash
cargo test
```

**Test Behavior:**
-   Tests create a unique user account per run (`funded-test-{uuid}`) to ensure isolation.
-   The server auto-funds new accounts with 50 credits.
-   Tests verify that valid inputs return non-fallback, non-top-up assets.
-   Tests verify error handling (empty inputs, cancellation).

## Non-Obvious Conventions

1.  **Cancellation**: The `cancel_flag` parameter in native FFI functions is a pointer to an `AtomicU8`. The library polls this memory location every 10ms. Setting the value to any non-zero byte will abort the current request and return the fallback asset immediately.
2.  **Memory Management (Native)**: Native FFI functions return a `*mut u8` allocated via `Box::into_raw`. The caller **must** free this memory using `Box::from_raw` after use to prevent leaks. The `tests/api_tests.rs` helper `take()` demonstrates this pattern.
3.  **Base64 Inputs**: All image and audio inputs must be provided as Base64-encoded strings.
4.  **Fallback Assets**: If the API returns a 402 (Payment Required) or any error, the library does not return an error code. Instead, it returns the bytes of an embedded "Top Up" or "Fallback" image/video. Callers should check the content type or compare against known fallback hashes if they need to distinguish between "success" and "payment required".
5.  **JSON Messages (Qwen)**: The Qwen 3 LLM function expects a JSON string representing an array of message objects. It returns the same array structure with the assistant's response appended.