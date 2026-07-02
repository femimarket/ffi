# Rust FFI AI API Client

A cross-platform Rust library providing a unified interface to the **Femi Market** AI API. It exposes image generation, video generation, text-to-speech, and large language model capabilities via **C FFI** (for native integration) and **WebAssembly** (for browser integration).

The library handles authentication, HTTP communication, response parsing, and fallback asset management automatically.

## Features

- **Multi-Modal AI Support**:
  - **Image Generation**: Flux 2 Pro, Nano Banana 2, Z Image Turbo.
  - **Image-to-Image**: Flux 2 Dev (I2I), Flux 2 Klein (I2I).
  - **Video Generation**: LTX 2 (Image + Audio to Video).
  - **Text Generation**: Qwen 3 (6.35B / 35B A3B).
  - **Audio Transcription**: Qwen 3 ASR Flash (Lyrics/Transcription).
- **Cross-Platform Targets**:
  - **Native**: Exposes `extern "C"` functions for use in C, C++, Rust, Go, Swift, Kotlin, etc.
  - **WebAssembly**: Exposes `async` functions via `wasm-bindgen` for use in JavaScript/TypeScript environments.
- **Robust Error Handling**:
  - Automatically returns embedded fallback images/videos on error or insufficient credits (HTTP 402).
  - Supports cancellation via atomic flags in native builds.
- **Zero-Config Runtime**: Manages its own Tokio runtime and HTTP client internally.

## Architecture

The project is structured around a shared core logic and platform-specific bindings.

### Core Logic (`src/lib.rs` & `src/*.rs`)
Each AI model has its own module (e.g., `flux2_pro.rs`, `qwen3_6_35b_a3b.rs`). These modules contain:
1.  **`core_*` function**: The async Rust implementation that builds the JSON payload, sends the request to `https://femi.market/api`, and parses the response.
2.  **`native` module**: Contains the `#[no_mangle] extern "C"` function. It converts C strings to Rust strings, runs the async core function, and returns a raw pointer to the result bytes.
3.  **`wasm` module**: Contains the `#[wasm_bindgen]` async function for browser use.

### Shared Utilities (`src/lib.rs`)
-   **`client()`**: A singleton `reqwest::Client` with a 600-second timeout.
-   **`rt()`**: A singleton `tokio::Runtime` (native only) to execute async functions from synchronous C callbacks.
-   **`resolve_image()` / `resolve_video()`**: Helper functions that decode the base64 `action.file` from the JSON response. If the status is 402, it returns an embedded "Top Up" asset; otherwise, it returns a fallback asset.

### Integration Points
-   **`src/jni_api.rs`**: Generates JNI bindings for Android/Kotlin. It uses macros to wrap the native FFI functions, handling `JString` conversion and byte array creation.
-   **`tests/`**: Integration tests that verify the FFI interface against the live API using funded test accounts.

## Installation & Build

### Prerequisites
-   Rust Toolchain (stable)
-   `cargo`

### Building for Native (Linux/macOS/Windows)
```bash
cargo build --release
```
This produces a static library (`.a` or `.lib`) or dynamic library (`.so`, `.dylib`, `.dll`) depending on your `Cargo.toml` configuration. The FFI symbols are exported at the crate root.

### Building for WebAssembly
```bash
cargo build --target wasm32-unknown-unknown --release
```
This produces a `.wasm` file compatible with browsers.

## Usage

### 1. Native (C/C++/Rust/Go/etc.)

The library exposes C-compatible functions. You do not need to link against the Rust code directly if you are using the pre-built binary; you just need the header definitions.

#### Key FFI Functions

All native FFI functions follow this signature pattern:
```c
uint8_t* rust_ffi_<model_name>(
    const char* user,
    const char* password,
    const char* param1,
    const char* param2, // optional, depends on model
    const char* param3, // optional, depends on model
    const uint8_t* cancel_flag, // pointer to atomic u8; 0 = no cancel, 1 = cancel
    size_t* out_len
);
```

**Return Value**: A pointer to a heap-allocated byte array containing the result (image bytes, video bytes, or JSON string). The caller **must** free this memory using `free()` or equivalent. The length is written to `out_len`.

#### Model-Specific Functions

| Function | Description | Parameters |
| :--- | :--- | :--- |
| `rust_ffi_flux2_pro` | Text-to-Image | `user`, `password`, `prompt` |
| `rust_ffi_nano_banana2` | Text-to-Image | `user`, `password`, `prompt` |
| `rust_ffi_z_image_turbo` | Text-to-Image | `user`, `password`, `prompt` |
| `rust_ffi_flux2_dev_i2i` | Image-to-Image | `user`, `password`, `image_b64`, `prompt` |
| `rust_ffi_flux2_klein_i2i` | Image-to-Image (Dual) | `user`, `password`, `image_b64`, `image2_b64`, `prompt` |
| `rust_ffi_ltx2_3a2v` | Audio+Image-to-Video | `user`, `password`, `image_b64`, `audio_b64`, `prompt` |
| `rust_ffi_qwen3_6_35b_a3b` | LLM Chat | `user`, `password`, `messages_json` |
| `rust_ffi_qwen3_asr_flash` | Audio Transcription | `user`, `password`, `audio_b64` |

#### C Example

```c
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// Declare the FFI function (signature varies by model)
extern uint8_t* rust_ffi_flux2_pro(const char* user, const char* password, const char* prompt, const uint8_t* cancel_flag, size_t* out_len);

int main() {
    size_t len = 0;
    // Call the function
    uint8_t* result = rust_ffi_pro("my_user", "my_pass", "a cat", NULL, &len);

    if (result && len > 0) {
        // Process the image bytes (e.g., save to file)
        FILE* f = fopen("output.png", "wb");
        fwrite(result, 1, len, f);
        fclose(f);
        
        // Free the memory allocated by Rust
        free(result);
    }
    return 0;
}
```

#### Cancellation
To cancel a long-running request, pass a pointer to an atomic `u8` variable. Set the value to `1` from another thread. The function will return the fallback image/video immediately.

### 2. WebAssembly (JavaScript/TypeScript)

Import the generated JS bindings.

```javascript
import init, { wasm_flux2_pro } from './pkg/rust_ffi.js';

async function generateImage() {
    await init();
    
    const user = "my_user";
    const password = "my_pass";
    const prompt = "a futuristic city";
    
    // Returns a Uint8Array
    const bytes = await wasm_flux2_pro(user, password, prompt);
    
    // Convert to Blob for display
    const blob = new Blob([bytes], { type: 'image/png' });
    const url = URL.createObjectURL(blob);
    
    document.getElementById('img').src = url;
}
```

### 3. Android (Kotlin/Java)

The library includes a `jni_api` module that generates JNI bindings. You must link the native library and call the generated methods.

```kotlin
class FemiApiJvm {
    companion object {
        init {
            System.loadLibrary("rust_ffi")
        }
    }

    external fun rustFfiFlux2Pro(
        user: String,
        password: String,
        prompt: String,
        cancelFlag: Long
    ): ByteArray

    external fun rustFfiQwen3635bA3b(
        user: String,
        password: String,
        messagesJson: String,
        cancelFlag: Long
    ): ByteArray
}
```

## API Response Behavior

The library abstracts away the HTTP response details.

1.  **Success (HTTP 200)**: The `action.file` field in the JSON response is base64-decoded and returned as the raw bytes (image/video) or processed text.
2.  **Insufficient Credits (HTTP 402)**: The library returns an embedded fallback asset (`topup.jpg` or `topup-video.mp4`) to indicate the user needs to top up.
3.  **Error/Timeout**: The library returns an embedded fallback asset (`fallback.png` or `could-not-generate.mp4`).
4.  **Cancellation**: If the `cancel_flag` is set, the library returns the appropriate fallback asset immediately.

## Testing

Run the integration tests against the live API. Note that these tests create temporary funded accounts on the server.

```bash
cargo test
```

## Key Files

-   `src/lib.rs`: Crate root, shared utilities, runtime management, fallback assets.
-   `src/flux2_pro.rs`: Flux 2 Pro implementation (Native + WASM).
-   `src/flux2_dev_i2i.rs`: Flux 2 Dev Image-to-Image implementation.
-   `src/flux2_klein_i2i.rs`: Flux 2 Klein Image-to-Image implementation.
-   `src/ltx2_3a2v.rs`: LTX 2 Audio+Image-to-Video implementation.
-   `src/qwen3_6_35b_a3b.rs`: Qwen 3 LLM implementation.
-   `src/qwen3_asr_flash.rs`: Qwen 3 ASR implementation.
-   `src/nano_banana2.rs`: Nano Banana 2 implementation.
-   `src/z_image_turbo.rs`: Z Image Turbo implementation.
-   `src/jni_api.rs`: JNI bindings for Android.
-   `tests/api_tests.rs`: Shared test helpers.
-   `tests/*.rs`: Individual integration tests for each model.