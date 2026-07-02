# Rust FFI AI API Client

A cross-platform Rust library providing a unified interface to the **Femi Market** AI API. It wraps various generative AI models (image generation, video generation, LLM chat, and audio transcription) behind a safe, high-level Rust API and exposes stable C-compatible FFI symbols for integration with native mobile apps (Android/iOS) and WebAssembly (Wasm).

## Features

- **Multi-Model Support**: Wrappers for Flux 2 (Dev, Klein, Pro), Z Image Turbo, Nano Banana 2, LTX-2 (Audio-to-Video), Qwen 3 (LLM), and Qwen 3 ASR (Audio Transcription).
- **Cross-Platform**:
  - **Native**: Exposes `extern "C"` functions for direct integration with C/C++, Kotlin (Android), Swift (iOS), etc.
  - **WebAssembly**: Exposes `#[wasm_bindgen]` async functions for browser-based usage.
- **Robust Error Handling**: Automatically handles HTTP errors, authentication failures (402 Top-up), and network timeouts by returning embedded fallback assets (images/videos) or specific error strings.
- **Cancellation Support**: Native FFI functions accept a cancel flag pointer to abort long-running requests gracefully.
- **Unified Response Format**: All image/video endpoints return raw bytes; LLM/ASR endpoints return JSON or UTF-8 strings.

## Architecture

The project is structured around a shared core logic pattern repeated for each model:

1.  **`core_*` Functions**: Async Rust functions that construct the JSON payload, send the request to `https://femi.market/api`, and parse the response.
2.  **`native` Module**: Contains `extern "C"` functions that bridge C types (`*const c_char`, `*mut u8`) to Rust strings/bytes. It manages the Tokio runtime and cancellation logic.
3.  **`wasm` Module**: Contains `#[wasm_bindgen]` functions for browser integration.
4.  **`jni_api` Module**: Generates JNI wrappers for Android/Kotlin integration, mapping C FFI calls to Java method signatures.

### Key Files

-   `src/lib.rs`: Crate root. Defines shared constants (`URL`, `FALLBACK_IMAGE`, etc.), the global Tokio runtime, and the HTTP client singleton. Re-exports FFI symbols for testing.
-   `src/flux2_dev_i2i.rs`, `src/flux2_klein_i2i.rs`, `src/flux2_pro.rs`: Image generation models.
-   `src/ltx2_3a2v.rs`: Audio-to-Video generation.
-   `src/nano_banana2.rs`, `src/z_image_turbo.rs`: Alternative image generation models.
-   `src/qwen3_6_35b_a3b.rs`: LLM chat completion.
-   `src/qwen3_asr_flash.rs`: Audio transcription/lyrics extraction.
-   `src/jni_api.rs`: JNI bindings for Android.

## Installation & Build

### Prerequisites

-   Rust Toolchain (stable)
-   For Native builds: Standard C/C++ toolchain (for FFI compatibility)
-   For Android: `ndk`, `cargo-ndk`
-   For WebAssembly: `wasm-pack`

### Building

**Standard Native Build:**
```bash
cargo build --release
```

**WebAssembly Build:**
```bash
wasm-pack build --target web
```

**Android Build:**
```bash
cargo ndk -t arm64-v8a -t armeabi-v7a build --release
```

## Usage

### 1. Native (C/C++/Kotlin/Swift)

The library exports stable C symbols. You can link against the compiled static/dynamic library and call the functions directly.

**Example: Flux 2 Dev (Image-to-Image)**

```c
// C Header Example
#include <stdint.h>

// Returns a pointer to the image bytes. 
// out_len is populated with the byte count.
// Returns NULL if len is 0.
uint8_t* rust_ffi_flux2_dev_i2i(
    const char* user,
    const char* password,
    const char* image_b64,
    const char* prompt,
    const uint8_t* cancel_flag, // Pointer to atomic u8 for cancellation
    size_t* out_len
);
```

**Cancellation Logic:**
To cancel a request, set the byte at `cancel_flag` to `1`. The native wrapper polls this flag every 10ms. If set, it aborts the async task and returns the fallback image.

**Memory Management:**
The caller is responsible for freeing the returned `uint8_t*` pointer using `free()` or equivalent, as the Rust side uses `Box::into_raw`.

### 2. WebAssembly (JavaScript/TypeScript)

Use `wasm-pack` to build the Wasm module. The exported functions are async and return `Uint8Array` (for images/videos) or `String` (for text).

**Example: Flux 2 Pro**

```javascript
import init, { wasm_flux2_pro } from './pkg/rust_ffi.js';

async function generate() {
    await init();
    const bytes = await wasm_flux2_pro("user", "pass", "a cat in space");
    // bytes is a Uint8Array
    const blob = new Blob([bytes]);
    const url = URL.createObjectURL(blob);
    console.log(url);
}
```

### 3. Android (Kotlin)

The `jni_api` module generates JNI bindings. You must load the native library in your Android app.

**Kotlin Signature:**
```kotlin
external fun rustFfiFlux2Pro(
    user: String,
    password: String,
    prompt: String,
    cancelFlag: Long
): ByteArray
```

## API Reference

### Image Generation

| Function | Model | Inputs | Output |
| :--- | :--- | :--- | :--- |
| `rust_ffi_flux2_pro` | Flux 2 Pro | `user`, `password`, `prompt` | `Vec<u8>` (Image Bytes) |
| `rust_ffi_flux2_dev_i2i` | Flux 2 Dev | `user`, `password`, `image_b64`, `prompt` | `Vec<u8>` (Image Bytes) |
| `rust_ffi_flux2_klein_i2i` | Flux 2 Klein | `user`, `password`, `image_b64`, `image2_b64`, `prompt` | `Vec<u8>` (Image Bytes) |
| `rust_ffi_z_image_turbo` | Z Image Turbo | `user`, `password`, `prompt` | `Vec<u8>` (Image Bytes) |
| `rust_ffi_nano_banana2` | Nano Banana 2 | `user`, `password`, `prompt` | `Vec<u8>` (Image Bytes) |

### Video Generation

| Function | Model | Inputs | Output |
| :--- | :--- | :--- | :--- |
| `rust_ffi_ltx2_3a2v` | LTX-2 | `user`, `password`, `image_b64`, `audio_b64`, `prompt` | `Vec<u8>` (Video Bytes) |

### Text & Audio

| Function | Model | Inputs | Output |
| :--- | :--- | :--- | :--- |
| `rust_ffi_qwen3_6_35b_a3b` | Qwen 3 LLM | `user`, `password`, `messages_json` | `Vec<u8>` (JSON Array) |
| `rust_ffi_qwen3_asr_flash` | Qwen 3 ASR | `user`, `password`, `audio_b64` | `Vec<u8>` (UTF-8 String) |

## Error Handling & Fallbacks

The library implements a consistent fallback strategy to ensure UI stability:

1.  **Success (HTTP 200)**: Returns the decoded image/video bytes from the API response (`action.file` base64 decoded).
2.  **Payment Required (HTTP 402)**: Returns embedded fallback assets:
    -   Images: `assets/topup.jpg`
    -   Videos: `assets/topup-video.mp4`
    -   Text/LLM: Returns specific error strings (e.g., "Top up to transcribe lyrics").
3.  **Other Errors / Timeouts**: Returns embedded fallback assets:
    -   Images: `assets/fallback.png`
    -   Videos: `assets/could-not-generate.mp4`
    -   Text/LLM: Returns "Could not respond".

## Testing

Integration tests are located in `tests/`. They require a funded account on the Femi Market API.

1.  The tests automatically create a new user (`funded-test-{uuid}`) with a default password `abc123`.
2.  The server auto-funds new accounts with 50 credits.
3.  Run tests with:
    ```bash
    cargo test
    ```

**Test Structure:**
-   `tests/api_tests.rs`: Shared helpers for user creation and memory management.
-   `tests/*_tests.rs`: Specific tests for each model endpoint.

## Non-Obvious Conventions

-   **Base64 Encoding**: All image and audio inputs (`image_b64`, `audio_b64`) must be standard Base64 encoded strings.
-   **LLM Messages**: The Qwen 3 LLM expects a JSON array of message objects (`[{"role": "User", "content": "..."}]`). The API returns the full conversation history with the new assistant message appended.
-   **Global Runtime**: The native build uses a single global Tokio runtime (`OnceLock`). This is efficient for mobile apps but means all FFI calls share the same thread pool (2 workers).
-   **Memory Ownership**: In native FFI, the Rust side allocates the output buffer and passes the pointer to C. The C side **must** free this memory. The `out_len` parameter is always populated, even if the pointer is `NULL` (in which case `len` is 0).