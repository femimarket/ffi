# Rust FFI AI API Client

A cross-platform Rust library providing a unified interface to the **Femi Market** AI API. It exposes image generation, video generation, and LLM/ASR capabilities via **C FFI** (for native integration) and **Wasm-bindgen** (for browser integration).

## Overview

This crate acts as a thin, high-performance wrapper around the `https://femi.market/api` endpoint. It handles:
- Authentication (Basic Auth).
- Request serialization (JSON).
- Response parsing and fallback logic (handling errors, top-ups, and empty results).
- Platform-specific bindings for Android (JNI), Native (C), and WebAssembly.

### Supported Models

| Model | Type | Input | Output |
| :--- | :--- | :--- | :--- |
| **Flux 2 Dev I2I** | Image-to-Image | Image, Prompt | Image |
| **Flux 2 Klein I2I** | Image-to-Image (Dual) | Image 1, Image 2, Prompt | Image |
| **Flux 2 Pro** | Text-to-Image | Prompt | Image |
| **LTX-2 3A2V** | Audio-to-Video | Image, Audio, Prompt | Video |
| **Nano Banana 2** | Text-to-Image | Prompt | Image |
| **Z-Image Turbo** | Text-to-Image | Prompt | Image |
| **Qwen 3 6.35B A3B** | LLM Chat | JSON Messages | JSON Messages |
| **Qwen 3 ASR Flash** | Audio-to-Text | Audio | Text (Lyrics) |

## Architecture

The project is structured into modular feature files, each handling a specific API action.

### Key Files

- **`src/lib.rs`**: The crate root. Defines shared utilities (`client()`, `resolve_image()`, `resolve_video()`), constants (fallback assets), and re-exports FFI symbols.
- **`src/flux2_dev_i2i.rs`**, **`src/flux2_pro.rs`**, etc.: Feature-specific modules. Each contains:
    - `core_<feature>()`: The async logic that builds the JSON payload, sends the HTTP request, and processes the response.
    - `native` module: Exposes `extern "C"` functions for native platforms.
    - `wasm` module: Exposes `async` functions for WebAssembly.
- **`src/jni_api.rs`**: Generates JNI bindings for Android. Uses macros to map Java method signatures to the underlying C FFI functions.
- **`tests/api_tests.rs`**: Shared test helpers (credential generation, memory management).
- **`tests/*.rs`**: Integration tests for each model.

### Response Resolution Logic

The `resolve_image` and `resolve_video` functions in `src/lib.rs` implement a standard fallback strategy:
1. **Status 200**: Attempts to decode the `action.file` field from the JSON response (Base64 encoded). If successful, returns the decoded bytes.
2. **Status 402**: Returns an embedded "Top Up" image/video (`assets/topup.jpg` / `assets/topup-video.mp4`).
3. **Other/Errors**: Returns an embedded "Fallback" image/video (`assets/fallback.png` / `assets/could-not-generate.mp4`).

## Installation & Build

### Prerequisites
- Rust Toolchain (stable)
- For Android: `ndk` and `cargo-ndk`
- For WebAssembly: `wasm-pack`

### Building Native (Linux/macOS/Windows)

```bash
cargo build --release
```

This produces a static library (`.a`/`.lib`) or dynamic library (`.so`/`.dylib`) depending on your `Cargo.toml` configuration.

### Building for Android (JNI)

```bash
cargo ndk -t arm64-v8a -t armeabi-v7a build --release
```

The resulting library can be loaded via `System.loadLibrary()` in Android. The JNI entry points are defined in `src/jni_api.rs`.

### Building for WebAssembly

```bash
wasm-pack build --target web
```

This produces a `.wasm` file and JS bindings compatible with browsers.

## Usage

### Native (C/C++/Rust)

The library exposes C-compatible functions. You must link against the compiled library.

#### Example: Flux 2 Pro (Text-to-Image)

```c
#include <stdio.h>
#include <stdlib.h>
#include "rust_ffi.h" // Generated header or manual definition

int main() {
    const char* user = "your_username";
    const char* password = "your_password";
    const char* prompt = "a red apple on a wooden table";
    
    // Cancel flag and output length pointers
    uint8_t cancel = 0;
    size_t len = 0;
    
    // Call the FFI function
    uint8_t* result = rust_ffi_flux2_pro(user, password, prompt, &cancel, &len);
    
    if (result && len > 0) {
        // Process the image bytes (result) of length (len)
        // ...
        
        // IMPORTANT: Free the memory allocated by the Rust side
        // This is handled automatically in Rust via Box::into_raw, 
        // but the caller must free it if they take ownership.
        // In this specific implementation, the Rust side returns a raw pointer
        // that the caller is responsible for freeing if they want to keep it,
        // or the JNI/Wasm layer handles it. 
        // For pure C, you typically need a corresponding free function 
        // or use the provided helper if available.
    }
    
    return 0;
}
```

#### Cancellation

All native FFI functions accept a `cancel_flag` pointer. If you set the byte at this address to `1`, the background task will stop after the current iteration (checked every 10ms) and return a fallback response.

### WebAssembly (JavaScript/TypeScript)

```javascript
import init, { wasm_flux2_pro } from './pkg/rust_ffi.js';

async function generate() {
    await init();
    
    const user = "your_username";
    const password = "your_password";
    const prompt = "a futuristic city";
    
    const uint8Array = await wasm_flux2_pro(user, password, prompt);
    
    // Convert Uint8Array to Blob or Image
    const blob = new Blob([uint8Array], { type: 'image/png' });
    const url = URL.createObjectURL(blob);
    console.log(url);
}
```

### Android (Kotlin/Java)

The library registers JNI functions automatically. You can call them from Java/Kotlin using the standard `System.loadLibrary`.

```kotlin
class FemiApiJvm {
    companion object {
        init {
            System.loadLibrary("rust_ffi")
        }
    }

    external fun rustFfiFlux2Pro(user: String, password: String, prompt: String, cancelFlag: Long): ByteArray
}

// Usage
val result = FemiApiJvm().rustFfiFlux2Pro("user", "pass", "prompt", 0)
```

## Testing

Run the integration tests against the live API. Note that tests create temporary user accounts on the server.

```bash
cargo test
```

### Test Structure
- Tests use unique usernames (`funded-test-{uuid}`) to avoid collisions.
- The server auto-funds new accounts with 50 credits.
- Tests verify that valid inputs return non-empty, non-fallback results.

## Conventions & Non-Obvious Details

1. **Memory Management**: 
   - Native FFI functions return `*mut u8`. The caller is responsible for freeing this memory if they retain it. The Rust side uses `Box::into_raw` to transfer ownership.
   - In `jni_api.rs`, the memory is freed immediately after copying to the Java `byte[]`.
   - In `wasm` modules, the memory is managed by the JS garbage collector via `js_sys::Uint8Array`.

2. **Runtime**: 
   - Native builds use a single-threaded Tokio runtime with 2 workers (`src/lib.rs::rt()`).
   - WASM builds use the default async executor.

3. **Fallback Assets**: 
   - Embedded assets are included via `include_bytes!` in `src/lib.rs`. These are used for error states (402, network errors, etc.).

4. **JSON Structure**: 
   - All requests follow a consistent JSON schema:
     ```json
     {
       "id": "<uuid>",
       "user_id": "",
       "action": {
         "type": "<ModelType>",
         // ... model-specific fields
       }
     }
     ```

5. **Cancellation**: 
   - Cancellation is cooperative. The Rust side polls a memory address pointed to by `cancel_flag`. If the value is non-zero, it aborts and returns a fallback asset.