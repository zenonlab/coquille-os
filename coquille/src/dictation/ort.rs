//! ONNX Runtime through its OFFICIAL C API (`onnxruntime_c_api.h`), the SYSTEM's library (Arch package
//! `onnxruntime-cpu`, `/usr/lib/libonnxruntime.so.1`) OPENED ON DEMAND (`dlopen`) and CLOSED when the model is
//! released (`dlclose`): at rest, nothing of ONNX Runtime is in memory, not even its code pages.
//! 🛑 No Rust library (the shell's rule, operator 28/11/2026): FFI written by hand.
//!
//! 🔑 `OrtApi` is an array of function pointers whose ORDER is guaranteed stable (ONNX Runtime only appends at
//! the end, `OrtApi` doc: « ABI stable »). Indices below counted on 28/11/2026 in header 1.29.0 (API
//! version 29) by a script that enumerates the members of `struct OrtApi`; we ask for API version `VERSION_API` (17,
//! ONNX Runtime 1.17 of 2024): any library ≥ 1.17 provides it, with the same indices.
//! ⚠️ NEVER change an index without counting it again in the header: a wrong index calls ANOTHER function.
//! Signatures copied from the header (ORTCHAR_T = char under Linux).

use coquille_foundation::tr;
use std::ffi::{CStr, CString, c_char, c_void};
use std::path::{Path, PathBuf};
use std::sync::Arc;

const VERSION_API: u32 = 17;
const LIBRARY: &CStr = c"libonnxruntime.so.1";

// Indices in `struct OrtApi` (header 1.29.0, 425 members).
const GET_ERROR_MESSAGE: usize = 2;
const CREATE_ENV: usize = 3;
const CREATE_SESSION: usize = 7;
const RUN: usize = 9;
const CREATE_SESSION_OPTIONS: usize = 10;
const DISABLE_CPU_MEM_ARENA: usize = 19;
const SET_SESSION_GRAPH_OPTIMIZATION_LEVEL: usize = 23;
const SET_INTRA_OP_NUM_THREADS: usize = 24;
const SET_INTER_OP_NUM_THREADS: usize = 25;
const SET_OPTIMIZED_MODEL_FILE_PATH: usize = 11;
const ADD_SESSION_CONFIG_ENTRY: usize = 130;
const CREATE_TENSOR_WITH_DATA_AS_ORT_VALUE: usize = 49;
const GET_TENSOR_MUTABLE_DATA: usize = 51;
const GET_TENSOR_ELEMENT_TYPE: usize = 60;
const GET_DIMENSIONS_COUNT: usize = 61;
const GET_DIMENSIONS: usize = 62;
const GET_TENSOR_TYPE_AND_SHAPE: usize = 65;
const CREATE_CPU_MEMORY_INFO: usize = 69;
const RELEASE_ENV: usize = 92;
const RELEASE_STATUS: usize = 93;
const RELEASE_MEMORY_INFO: usize = 94;
const RELEASE_SESSION: usize = 95;
const RELEASE_VALUE: usize = 96;
const RELEASE_TENSOR_TYPE_AND_SHAPE_INFO: usize = 99;
const RELEASE_SESSION_OPTIONS: usize = 100;

const LOG_ERROR: i32 = 3; // ORT_LOGGING_LEVEL_ERROR
const OPTIMIZATION_TOTAL: i32 = 99; // ORT_ENABLE_ALL
// ORT_ENABLE_EXTENDED: the only level whose SAVED model stays portable (beyond, ONNX Runtime warns
// « hardware specific optimizations »; measured on 28/11: same computation speed as ENABLE_ALL on Canary).
const OPTIMIZATION_LAPTOP: i32 = 2;
const ALLOCATOR_ARENA: i32 = 1; // OrtArenaAllocator
const MEMORY_DEFAULT: i32 = 0; // OrtMemTypeDefault
const TYPE_F32: i32 = 1;
const TYPE_I32: i32 = 6;
const TYPE_I64: i32 = 7;
const TYPE_BOOL: i32 = 9; // 1 byte 0/1: same representation as Rust's `bool`

#[repr(C)]
struct OrtApiBase {
    get_api: unsafe extern "C" fn(u32) -> *const *const c_void,
    get_version_string: unsafe extern "C" fn() -> *const c_char,
}

type Status = *mut c_void;

/// Library opened + ONNX Runtime environment. Closed (`dlclose`) when the last `Arc` drops: the sessions
/// keep one, so they are ALWAYS released before.
pub struct Runtime {
    library: *mut c_void,
    api: *const *const c_void,
    env: *mut c_void,
    memory: *mut c_void,
    /// Version of the library (« 1.29.0 »): names the saved optimised model (`path_optimized`).
    pub version: String,
}

// SAFETY: ONNX Runtime guarantees an environment and sessions usable from several threads (doc of `Run`:
// « thread-safe »). The shell uses them only from ONE thread at a time (dictation's computation thread).
unsafe impl Send for Runtime {}
unsafe impl Sync for Runtime {}

impl Runtime {
    fn f<F: Copy>(&self, i: usize) -> F {
        const { assert!(size_of::<F>() == size_of::<*const c_void>()) };
        // SAFETY: index counted in the header (see this file's header), signature `F` copied.
        unsafe { std::mem::transmute_copy(&*self.api.add(i)) }
    }

    /// ONNX Runtime status ⇒ named error (status released).
    fn check(&self, s: Status, what: &str) -> Result<(), String> {
        if s.is_null() {
            return Ok(());
        }
        let message: unsafe extern "C" fn(Status) -> *const c_char = self.f(GET_ERROR_MESSAGE);
        let free: unsafe extern "C" fn(Status) = self.f(RELEASE_STATUS);
        let m = unsafe { CStr::from_ptr(message(s)) }.to_string_lossy().into_owned();
        unsafe { free(s) };
        Err(format!("ONNX Runtime ({what}): {m}"))
    }

    /// Opens the system's library. Absent ⇒ named refusal with the package to install.
    pub fn open() -> Result<Arc<Runtime>, String> {
        let library = unsafe { libc::dlopen(LIBRARY.as_ptr(), libc::RTLD_NOW | libc::RTLD_LOCAL) };
        if library.is_null() {
            return Err(tr!("ONNX Runtime missing: install the onnxruntime-cpu package").into());
        }
        let base = unsafe { libc::dlsym(library, c"OrtGetApiBase".as_ptr()) };
        if base.is_null() {
            unsafe { libc::dlclose(library) };
            return Err("ONNX Runtime: OrtGetApiBase missing".into());
        }
        let get_base: unsafe extern "C" fn() -> *const OrtApiBase = unsafe { std::mem::transmute(base) };
        let b = unsafe { &*get_base() };
        let version = unsafe { CStr::from_ptr((b.get_version_string)()) }.to_string_lossy().into_owned();
        let api = unsafe { (b.get_api)(VERSION_API) };
        if api.is_null() {
            unsafe { libc::dlclose(library) };
            return Err(format!("ONNX Runtime {version} too old (API {VERSION_API} required)"));
        }
        eprintln!("coquille: dictation: ONNX Runtime {version} opened");
        let mut r = Runtime { library, api, env: std::ptr::null_mut(), memory: std::ptr::null_mut(), version };
        let create_env: unsafe extern "C" fn(i32, *const c_char, *mut *mut c_void) -> Status = r.f(CREATE_ENV);
        let s = unsafe { create_env(LOG_ERROR, c"coquille-dictee".as_ptr(), &mut r.env) };
        r.check(s, "environnement")?;
        let create_mem: unsafe extern "C" fn(i32, i32, *mut *mut c_void) -> Status = r.f(CREATE_CPU_MEMORY_INFO);
        let s = unsafe { create_mem(ALLOCATOR_ARENA, MEMORY_DEFAULT, &mut r.memory) };
        r.check(s, "memory")?;
        Ok(Arc::new(r))
    }
}

impl Drop for Runtime {
    fn drop(&mut self) {
        unsafe {
            if !self.memory.is_null() {
                let l: unsafe extern "C" fn(*mut c_void) = self.f(RELEASE_MEMORY_INFO);
                l(self.memory);
            }
            if !self.env.is_null() {
                let l: unsafe extern "C" fn(*mut c_void) = self.f(RELEASE_ENV);
                l(self.env);
            }
            libc::dlclose(self.library);
        }
    }
}

/// A tensor returned by a session (copied: ONNX Runtime's value is released at once).
#[derive(Debug)]
pub enum Tensor {
    F32(Vec<i64>, Vec<f32>),
    I32(Vec<i32>),
    I64(Vec<i64>),
    Bool(Vec<bool>),
}

impl Tensor {
    pub fn bool(self) -> Result<Vec<bool>, String> {
        match self {
            Tensor::Bool(v) => Ok(v),
            other => Err(format!("boolean tensor expected, got {other:?}").chars().take(80).collect()),
        }
    }
    pub fn f32(self) -> Result<(Vec<i64>, Vec<f32>), String> {
        match self {
            Tensor::F32(f, v) => Ok((f, v)),
            other => Err(format!("f32 tensor expected, got {other:?}").chars().take(80).collect()),
        }
    }
    pub fn first_integer(&self) -> Option<i64> {
        match self {
            Tensor::I32(v) => v.first().map(|&x| x as i64),
            Tensor::I64(v) => v.first().copied(),
            Tensor::F32(..) | Tensor::Bool(..) => None,
        }
    }
}

/// An input: data (borrowed for the time of `execute`) + shape.
pub enum Input<'a> {
    F32(&'a [f32], &'a [i64]),
    I32(&'a [i32], &'a [i64]),
    I64(&'a [i64], &'a [i64]),
    Bool(&'a [bool], &'a [i64]),
}

/// A loaded ONNX model.
pub struct Session {
    rt: Arc<Runtime>,
    s: *mut c_void,
}

unsafe impl Send for Session {}

impl Drop for Session {
    fn drop(&mut self) {
        let l: unsafe extern "C" fn(*mut c_void) = self.rt.f(RELEASE_SESSION);
        unsafe { l(self.s) };
    }
}

/// How a session is created (`Session::create`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode<'a> {
    /// ONNX file read into the heap (small model: Silero; or fallback if the optimised model is unreadable).
    Onnx,
    /// ONNX file optimised ONCE and SAVED in ORT format into this file (the created session is dropped).
    Save(&'a Path),
    /// File in ORT format MAPPED in memory (`mmap`): the weights stay pages of the FILE (clean, shared,
    /// reclaimable by the kernel), never copied into the heap.
    OrtProjected,
}

/// Settings of a session, as configuration keys (`AddSessionConfigEntry`, header
/// `onnxruntime_session_options_config_keys.h` 1.29, read on 28/11/2026). PURE: the list is tested.
/// 🔑 Measured on 28/11 on Canary-180M int8 (600 frames, 1 thread, ext4): ONNX in the heap 394 MiB anonymous;
/// ORT mapped WITHOUT prepacking 68 MiB anonymous (+210 MiB of file pages), loading 1.00 ⇒ 0.42 s, computation
/// 0.91 ⇒ 1.26 s (prepacking copies the rearranged weights into the heap: it is what cost 326 MiB).
/// ⚠️ DO NOT re-enable prepacking nor remove the mapping without measuring again (the piece's doc).
pub fn keys(mode: Mode<'_>) -> Vec<(&'static CStr, &'static CStr)> {
    let mut v = vec![(c"session.disable_prepacking", c"1")];
    match mode {
        Mode::Onnx => {}
        Mode::Save(_) => v.push((c"session.save_model_format", c"ORT")),
        Mode::OrtProjected => {
            v.push((c"session.load_model_format", c"ORT"));
            v.push((c"session.use_memory_mapped_ort_model", c"1"));
            v.push((c"session.use_ort_model_bytes_for_initializers", c"1"));
        }
    }
    v
}

/// Name of the optimised model saved next to `onnx`: `<name>.onnx.<ONNX Runtime version>.ort`. Another version
/// of the library (pacman update) ⇒ another name ⇒ optimised again, the old one deleted (`old_optimized`).
pub fn path_optimized(onnx: &Path, version: &str) -> PathBuf {
    let name = onnx.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    onnx.with_file_name(format!("{name}.{version}.ort"))
}

/// PURE: among the names of a folder, the optimised models of `onnx` of ANOTHER version (to delete: only one
/// kept, bounded space).
pub fn old_optimized<'a>(onnx: &str, guard: &str, names: impl Iterator<Item = &'a str>) -> Vec<&'a str> {
    let prefix = format!("{onnx}.");
    names.filter(|n| n.starts_with(&prefix) && (n.ends_with(".ort") || n.ends_with(".partiel")) && *n != guard).collect()
}

impl Session {
    /// Loads a small ONNX model (heap). Big ones go through `load_optimized`.
    pub fn load(rt: &Arc<Runtime>, path: &Path, children: i32) -> Result<Session, String> {
        Session::create(rt, path, children, Mode::Onnx)
    }

    /// Big model: optimised and saved in ORT format at the FIRST load (once per ONNX Runtime
    /// version), then always loaded MAPPED. Unreadable optimised model ⇒ deleted, fallback on the ONNX (doc of the key
    /// `use_memory_mapped_ort_model`: « fallbacks should be caller-handled »).
    pub fn load_optimized(rt: &Arc<Runtime>, onnx: &Path, children: i32) -> Result<Session, String> {
        let cache = path_optimized(onnx, &rt.version);
        if !cache.is_file() {
            let partial = cache.with_extension("partiel");
            let r = Session::create(rt, onnx, children, Mode::Save(&partial)).map(drop);
            // Written under another name then renamed: a stop during the write never leaves a truncated .ort.
            r.and_then(|_| std::fs::rename(&partial, &cache).map_err(|e| format!("optimised model: {e}")))?;
            if let (Some(d), Some(n), Some(g)) = (onnx.parent(), onnx.file_name(), cache.file_name()) {
                let names: Vec<String> = std::fs::read_dir(d).into_iter().flatten().flatten().map(|e| e.file_name().to_string_lossy().into_owned()).collect();
                for a in old_optimized(&n.to_string_lossy(), &g.to_string_lossy(), names.iter().map(String::as_str)) {
                    let _ = std::fs::remove_file(d.join(a));
                }
            }
        }
        Session::create(rt, &cache, children, Mode::OrtProjected).or_else(|e| {
            eprintln!("coquille: dictation: {} unreadable ({e}): removed, falling back to the ONNX", cache.display());
            let _ = std::fs::remove_file(&cache);
            Session::create(rt, onnx, children, Mode::Onnx)
        })
    }

    /// Creates a session on the PROCESSOR, `fils` computation threads (ONNX Runtime creates and destroys them with the session).
    /// 🔑 Processor memory arena OFF: without it the memory released by a computation returns to the system instead of
    /// staying reserved at the highest level reached (measure in the piece's doc).
    pub fn create(rt: &Arc<Runtime>, path: &Path, children: i32, mode: Mode<'_>) -> Result<Session, String> {
        let mut opts: *mut c_void = std::ptr::null_mut();
        let create: unsafe extern "C" fn(*mut *mut c_void) -> Status = rt.f(CREATE_SESSION_OPTIONS);
        rt.check(unsafe { create(&mut opts) }, "options")?;
        let free_opts: unsafe extern "C" fn(*mut c_void) = rt.f(RELEASE_SESSION_OPTIONS);
        let set = || -> Result<(), String> {
            let intra: unsafe extern "C" fn(*mut c_void, i32) -> Status = rt.f(SET_INTRA_OP_NUM_THREADS);
            rt.check(unsafe { intra(opts, children) }, "fils")?;
            let inter: unsafe extern "C" fn(*mut c_void, i32) -> Status = rt.f(SET_INTER_OP_NUM_THREADS);
            rt.check(unsafe { inter(opts, 1) }, "fils")?;
            let level = if matches!(mode, Mode::Save(_)) { OPTIMIZATION_LAPTOP } else { OPTIMIZATION_TOTAL };
            let optim: unsafe extern "C" fn(*mut c_void, i32) -> Status = rt.f(SET_SESSION_GRAPH_OPTIMIZATION_LEVEL);
            rt.check(unsafe { optim(opts, level) }, "optimisation")?;
            let arena: unsafe extern "C" fn(*mut c_void) -> Status = rt.f(DISABLE_CPU_MEM_ARENA);
            rt.check(unsafe { arena(opts) }, "arena")?;
            let key: unsafe extern "C" fn(*mut c_void, *const c_char, *const c_char) -> Status = rt.f(ADD_SESSION_CONFIG_ENTRY);
            for (k, v) in keys(mode) {
                rt.check(unsafe { key(opts, k.as_ptr(), v.as_ptr()) }, "setting")?;
            }
            if let Mode::Save(dest) = mode {
                let c = CString::new(dest.to_string_lossy().as_bytes()).map_err(|_| "invalid model path".to_string())?;
                let path_opt: unsafe extern "C" fn(*mut c_void, *const c_char) -> Status = rt.f(SET_OPTIMIZED_MODEL_FILE_PATH);
                rt.check(unsafe { path_opt(opts, c.as_ptr()) }, "enregistrement")?;
            }
            Ok(())
        };
        if let Err(e) = set() {
            unsafe { free_opts(opts) };
            return Err(e);
        }
        let c = CString::new(path.to_string_lossy().as_bytes()).map_err(|_| "invalid model path".to_string())?;
        let mut s: *mut c_void = std::ptr::null_mut();
        let create_session: unsafe extern "C" fn(*mut c_void, *const c_char, *mut c_void, *mut *mut c_void) -> Status = rt.f(CREATE_SESSION);
        let r = rt.check(unsafe { create_session(rt.env, c.as_ptr(), opts, &mut s) }, "model");
        unsafe { free_opts(opts) };
        r?;
        Ok(Session { rt: rt.clone(), s })
    }

    /// Computes the named `exited` from the named `inputs`. Everything is copied and released before returning.
    pub fn execute(&self, inputs: &[(&CStr, Input<'_>)], exited: &[&CStr]) -> Result<Vec<Tensor>, String> {
        let rt = &*self.rt;
        let create: unsafe extern "C" fn(*mut c_void, *mut c_void, usize, *const i64, usize, i32, *mut *mut c_void) -> Status =
            rt.f(CREATE_TENSOR_WITH_DATA_AS_ORT_VALUE);
        let free: unsafe extern "C" fn(*mut c_void) = rt.f(RELEASE_VALUE);
        let mut values: Vec<*mut c_void> = Vec::with_capacity(inputs.len());
        let mut all = || -> Result<Vec<Tensor>, String> {
            for (_, e) in inputs {
                let (p, bytes, shape, t) = match e {
                    Input::F32(d, f) => (d.as_ptr() as *mut c_void, std::mem::size_of_val(*d), f, TYPE_F32),
                    Input::I32(d, f) => (d.as_ptr() as *mut c_void, std::mem::size_of_val(*d), f, TYPE_I32),
                    Input::I64(d, f) => (d.as_ptr() as *mut c_void, std::mem::size_of_val(*d), f, TYPE_I64),
                    Input::Bool(d, f) => (d.as_ptr() as *mut c_void, std::mem::size_of_val(*d), f, TYPE_BOOL),
                };
                let mut v: *mut c_void = std::ptr::null_mut();
                // ⚠️ ONNX Runtime READS the data without copying it: it lives until the return (borrowed).
                rt.check(unsafe { create(rt.memory, p, bytes, shape.as_ptr(), shape.len(), t, &mut v) }, "tenseur")?;
                values.push(v);
            }
            let names_e: Vec<*const c_char> = inputs.iter().map(|(n, _)| n.as_ptr()).collect();
            let names_s: Vec<*const c_char> = exited.iter().map(|n| n.as_ptr()).collect();
            let mut res: Vec<*mut c_void> = vec![std::ptr::null_mut(); exited.len()];
            let run: unsafe extern "C" fn(*mut c_void, *const c_void, *const *const c_char, *const *mut c_void, usize, *const *const c_char, usize, *mut *mut c_void) -> Status =
                rt.f(RUN);
            let s = unsafe { run(self.s, std::ptr::null(), names_e.as_ptr(), values.as_ptr(), values.len(), names_s.as_ptr(), names_s.len(), res.as_mut_ptr()) };
            let r = rt.check(s, "calcul");
            let read_count = r.and_then(|_| res.iter().map(|&v| self.read(v)).collect::<Result<Vec<_>, _>>());
            for v in res.into_iter().filter(|v| !v.is_null()) {
                unsafe { free(v) };
            }
            read_count
        };
        let r = all();
        for v in values {
            unsafe { free(v) };
        }
        r
    }

    fn read(&self, v: *mut c_void) -> Result<Tensor, String> {
        let rt = &*self.rt;
        let mut info: *mut c_void = std::ptr::null_mut();
        let type_shape: unsafe extern "C" fn(*mut c_void, *mut *mut c_void) -> Status = rt.f(GET_TENSOR_TYPE_AND_SHAPE);
        rt.check(unsafe { type_shape(v, &mut info) }, "forme")?;
        let free_info: unsafe extern "C" fn(*mut c_void) = rt.f(RELEASE_TENSOR_TYPE_AND_SHAPE_INFO);
        let read_info = || -> Result<(i32, Vec<i64>), String> {
            let mut t = 0i32;
            let genre: unsafe extern "C" fn(*mut c_void, *mut i32) -> Status = rt.f(GET_TENSOR_ELEMENT_TYPE);
            rt.check(unsafe { genre(info, &mut t) }, "type")?;
            let mut n = 0usize;
            let count: unsafe extern "C" fn(*mut c_void, *mut usize) -> Status = rt.f(GET_DIMENSIONS_COUNT);
            rt.check(unsafe { count(info, &mut n) }, "dimensions")?;
            let mut shape = vec![0i64; n];
            let dims: unsafe extern "C" fn(*mut c_void, *mut i64, usize) -> Status = rt.f(GET_DIMENSIONS);
            rt.check(unsafe { dims(info, shape.as_mut_ptr(), n) }, "dimensions")?;
            Ok((t, shape))
        };
        let r = read_info();
        unsafe { free_info(info) };
        let (t, shape) = r?;
        let elements = shape.iter().map(|&d| d.max(0) as usize).product::<usize>();
        let mut p: *mut c_void = std::ptr::null_mut();
        let data: unsafe extern "C" fn(*mut c_void, *mut *mut c_void) -> Status = rt.f(GET_TENSOR_MUTABLE_DATA);
        rt.check(unsafe { data(v, &mut p) }, "data")?;
        if p.is_null() && elements > 0 {
            return Err("ONNX Runtime: tensor without data".into());
        }
        // SAFETY: `elements` elements of the announced type, contiguous (doc of GetTensorMutableData).
        Ok(match t {
            TYPE_F32 => Tensor::F32(shape, unsafe { std::slice::from_raw_parts(p as *const f32, elements) }.to_vec()),
            TYPE_I32 => Tensor::I32(unsafe { std::slice::from_raw_parts(p as *const i32, elements) }.to_vec()),
            TYPE_I64 => Tensor::I64(unsafe { std::slice::from_raw_parts(p as *const i64, elements) }.to_vec()),
            // Read as bytes then compared to 0: never a Rust `bool` made from a byte that would not be 0/1.
            TYPE_BOOL => Tensor::Bool(unsafe { std::slice::from_raw_parts(p as *const u8, elements) }.iter().map(|&b| b != 0).collect()),
            other => return Err(format!("ONNX Runtime: tensor type {other} not handled")),
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn measured_session_settings() {
        let projected = keys(Mode::OrtProjected);
        for k in [c"session.disable_prepacking", c"session.use_memory_mapped_ort_model", c"session.use_ort_model_bytes_for_initializers", c"session.load_model_format"] {
            assert!(projected.iter().any(|(c, _)| *c == k), "{k:?} absent: +326 MiB of heap (measure of 28/11)");
        }
        assert!(keys(Mode::Onnx).contains(&(c"session.disable_prepacking", c"1")), "prepacking off everywhere");
        assert!(keys(Mode::Save(Path::new("/x"))).contains(&(c"session.save_model_format", c"ORT")));
        assert!(OPTIMIZATION_LAPTOP < OPTIMIZATION_TOTAL, "the saved model MUST stay portable");
    }

    #[test]
    fn optimized_model_named_by_version_and_old_ones_removed() {
        let c = path_optimized(Path::new("/m/encoder.int8.onnx"), "1.29.0");
        assert_eq!(c, Path::new("/m/encoder.int8.onnx.1.29.0.ort"));
        assert_eq!(c.with_extension("partiel"), Path::new("/m/encoder.int8.onnx.1.29.0.partiel"));
        let names = ["encoder.int8.onnx", "encoder.int8.onnx.1.28.0.ort", "encoder.int8.onnx.1.29.0.ort", "encoder.int8.onnx.1.29.0.partiel", "decoder.int8.onnx.1.28.0.ort", "tokens.txt"];
        assert_eq!(
            old_optimized("encoder.int8.onnx", "encoder.int8.onnx.1.29.0.ort", names.into_iter()),
            ["encoder.int8.onnx.1.28.0.ort", "encoder.int8.onnx.1.29.0.partiel"],
            "never the source ONNX, never another model, never the kept one"
        );
    }
}
