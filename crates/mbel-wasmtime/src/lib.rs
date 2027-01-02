// SPDX-License-Identifier: Apache-2.0

//! Embed the [MBEL](https://github.com/dimon-83/mbel) expression engine in Rust.
//!
//! The crate embeds MBEL's portable **C-ABI** wasm artifact
//! (`playground/mbel-cabi.wasm`, WebAssembly MVP + two tiny imports) together
//! with its ABI manifest and runs it in-process with
//! [wasmtime](https://wasmtime.dev). No JavaScript host, wasm-gc or
//! js-string builtins are involved.
//!
//! ```no_run
//! use mbel_wasmtime::{EngineKind, Mbel};
//!
//! let mbel = Mbel::new()?;
//! let mut evaluator = mbel.evaluator()?; // one per worker/thread
//! let output = evaluator.eval_expr("1 + 2", "{}", EngineKind::Walk)?;
//! assert_eq!(output, "3");
//! # Ok::<(), mbel_wasmtime::Error>(())
//! ```
//!
//! # Version lock
//!
//! The crate version, the embedded manifest's `engineVersion` and the pinned
//! [`WASM_SHA256`] are checked by [`Mbel::new`]. A stale wasm, manifest or
//! crate version fails loudly instead of silently drifting.
//!
//! # Design
//!
//! * [`Mbel`] owns the shared wasmtime [`Engine`](wasmtime::Engine) and
//!   compiled [`Module`](wasmtime::Module); it is `Send + Sync` and compiled
//!   once per process.
//! * [`Evaluator`] owns one wasmtime `Store`, instance and scratch region.
//!   Create one per worker/thread and keep it alive; do not share it across
//!   threads.
//! * Inputs and outputs stay raw JSON strings. The crate never converts a
//!   result through `f64`; it only parses enough JSON to detect MBEL's
//!   `$error` envelope, and returns successful results byte-for-byte.
//! * The scratch region is reused and every argument is rewritten immediately
//!   before each call, following `playground/mbel-cabi.md`. Output strings are
//!   copied out before anything else runs.
//! * MBEL `maxNodes`/`maxDepth`/`maxSteps` budgets map to the engine's own
//!   `RUNTIME_BUDGET` error (`Error::Mbel`). A host-side hard timeout is
//!   available through wasmtime fuel ([`Evaluator::set_fuel`]): exhaustion
//!   returns [`Error::Timeout`] and poisons the evaluator; obtain a fresh one
//!   from [`Mbel::evaluator`].
//!
//! # Errors
//!
//! * [`Error::Mbel`] — the engine's `$error`/`$code`/`$pos` envelope. Match on
//!   [`ErrorCode`], not on message text.
//! * [`Error::Trap`] — any wasm execution trap other than fuel exhaustion.
//! * [`Error::Timeout`] — the wasmtime fuel budget was exhausted.
//! * [`Error::Wasm`] — compile/instantiate/host-call failure.
//! * [`Error::Protocol`] — invalid JSON, UTF-16 or ABI/manifest/version drift.
//! * [`Error::Poisoned`] — the evaluator previously trapped; create a new one.
//! * [`Error::UnknownSession`] — a session handle was released or LRU-evicted.

use std::collections::VecDeque;
use std::fmt;
use std::time::{SystemTime, UNIX_EPOCH};

use serde_json::Value;
use sha2::{Digest, Sha256};
use wasmtime::{
    Config, Engine as WasmtimeEngine, FuncType, Instance, Linker, Memory, Module, Store, Trap, Val,
    ValType,
};

/// Crate version. Kept equal to MBEL's `engineVersion` / manifest version.
pub const CRATE_VERSION: &str = env!("CARGO_PKG_VERSION");

/// The only MBEL C-ABI version this crate knows how to validate.
pub const SUPPORTED_ABI_VERSION: u32 = 1;

/// SHA-256 of the embedded `mbel-cabi.wasm`. Update together with the wasm.
pub const WASM_SHA256: &str = "a7024d6b16ce38a0db5bef757307171438c0fa3d2f2932b72044c1cbbf454045";

const WASM_BYTES: &[u8] = include_bytes!("../wasm/mbel-cabi.wasm");
const MANIFEST_JSON: &str = include_str!("../wasm/mbel.abi.json");

const PAGE_SIZE: usize = 65_536;
const INITIAL_SCRATCH_PAGES: u64 = 4;

/// Raw bytes of the embedded C-ABI wasm artifact.
pub fn wasm_bytes() -> &'static [u8] {
    WASM_BYTES
}

/// The embedded ABI manifest, verbatim.
pub fn manifest_json() -> &'static str {
    MANIFEST_JSON
}

/// The pinned SHA-256 of the embedded wasm artifact.
pub fn wasm_sha256() -> &'static str {
    WASM_SHA256
}

#[derive(Debug, Clone)]
struct Manifest {
    abi_version: u32,
    engine_version: String,
    session_limit: usize,
}

fn parse_manifest(json: &str) -> Result<Manifest, Error> {
    let value: Value = serde_json::from_str(json)
        .map_err(|e| Error::Protocol(format!("embedded mbel.abi.json is invalid: {e}")))?;
    let abi_version = value
        .get("abiVersion")
        .and_then(Value::as_u64)
        .and_then(|v| u32::try_from(v).ok())
        .ok_or_else(|| {
            Error::Protocol("embedded mbel.abi.json has invalid abiVersion".to_string())
        })?;
    let engine_version = value
        .get("engineVersion")
        .and_then(Value::as_str)
        .ok_or_else(|| {
            Error::Protocol("embedded mbel.abi.json has invalid engineVersion".to_string())
        })?
        .to_string();
    let session_limit = value
        .get("sessionLimit")
        .and_then(Value::as_u64)
        .and_then(|v| usize::try_from(v).ok())
        .ok_or_else(|| {
            Error::Protocol("embedded mbel.abi.json has invalid sessionLimit".to_string())
        })?;
    Ok(Manifest {
        abi_version,
        engine_version,
        session_limit,
    })
}

/// Which MBEL evaluation engine executes the expression: the AST walker or
/// the bytecode VM. Both are kept at semantic parity by MBEL.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EngineKind {
    Walk,
    Vm,
}

impl EngineKind {
    pub fn as_str(self) -> &'static str {
        match self {
            EngineKind::Walk => "walk",
            EngineKind::Vm => "vm",
        }
    }
}

impl fmt::Display for EngineKind {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

/// Evaluation mode for function sets and sessions.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Mode {
    /// Dynamic evaluation (`eval` mode).
    Eval,
    /// Static checked mode.
    Checked,
    /// Jexl legacy dialect.
    Legacy,
}

impl Mode {
    pub fn as_str(self) -> &'static str {
        match self {
            Mode::Eval => "eval",
            Mode::Checked => "checked",
            Mode::Legacy => "legacy",
        }
    }
}

impl fmt::Display for Mode {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

/// Per-call or per-session MBEL resource limits. `None` fields are omitted
/// from the JSON sent to the engine.
///
/// `max_steps`/`max_nodes`/`max_depth` are non-negative integers; `0`
/// disables that guard (MBEL semantics). `allow_raise: Some(true)` allows a
/// value above MBEL's compiled default; without it, requests above the
/// default fail with [`ErrorCode::LimitsInvalid`].
///
/// Note MBEL's "lowering only" check compares against the compiled default,
/// not the session's current value; hosts driving sessions from untrusted
/// input must enforce monotonic tightening themselves.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct Limits {
    pub max_nodes: Option<u32>,
    pub max_depth: Option<u32>,
    pub max_steps: Option<u32>,
    pub allow_raise: Option<bool>,
}

impl Limits {
    fn to_json(self) -> String {
        let mut parts: Vec<String> = Vec::new();
        if let Some(v) = self.max_nodes {
            parts.push(format!("\"maxNodes\":{v}"));
        }
        if let Some(v) = self.max_depth {
            parts.push(format!("\"maxDepth\":{v}"));
        }
        if let Some(v) = self.max_steps {
            parts.push(format!("\"maxSteps\":{v}"));
        }
        if let Some(v) = self.allow_raise {
            parts.push(format!("\"allowRaise\":{v}"));
        }
        format!("{{{}}}", parts.join(","))
    }
}

/// Source position attached to parse/check errors.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Position {
    pub line: u32,
    pub col: u32,
}

/// Stable MBEL error codes from the ABI manifest. Unknown future codes are
/// preserved in [`ErrorCode::Unknown`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ErrorCode {
    EnvJson,
    FuncsJson,
    FuncsVersion,
    FuncsInvalid,
    ModeUnknown,
    EngineUnknown,
    HandleUnknown,
    HandleLimit,
    LimitsInvalid,
    ParseSyntax,
    ParseEmpty,
    ParseTooLarge,
    ParseTooDeep,
    CheckType,
    CheckUnknownName,
    CheckUnknownFunction,
    CheckArity,
    CheckFuncBody,
    RuntimeType,
    RuntimeUnknownCall,
    RuntimeRecursion,
    RuntimeBudget,
    Internal,
    Unknown(String),
}

impl ErrorCode {
    /// Map a wire `$code` to a typed code.
    pub fn from_wire(code: &str) -> Self {
        match code {
            "ENV_JSON" => ErrorCode::EnvJson,
            "FUNCS_JSON" => ErrorCode::FuncsJson,
            "FUNCS_VERSION" => ErrorCode::FuncsVersion,
            "FUNCS_INVALID" => ErrorCode::FuncsInvalid,
            "MODE_UNKNOWN" => ErrorCode::ModeUnknown,
            "ENGINE_UNKNOWN" => ErrorCode::EngineUnknown,
            "HANDLE_UNKNOWN" => ErrorCode::HandleUnknown,
            "HANDLE_LIMIT" => ErrorCode::HandleLimit,
            "LIMITS_INVALID" => ErrorCode::LimitsInvalid,
            "PARSE_SYNTAX" => ErrorCode::ParseSyntax,
            "PARSE_EMPTY" => ErrorCode::ParseEmpty,
            "PARSE_TOO_LARGE" => ErrorCode::ParseTooLarge,
            "PARSE_TOO_DEEP" => ErrorCode::ParseTooDeep,
            "CHECK_TYPE" => ErrorCode::CheckType,
            "CHECK_UNKNOWN_NAME" => ErrorCode::CheckUnknownName,
            "CHECK_UNKNOWN_FUNCTION" => ErrorCode::CheckUnknownFunction,
            "CHECK_ARITY" => ErrorCode::CheckArity,
            "CHECK_FUNC_BODY" => ErrorCode::CheckFuncBody,
            "RUNTIME_TYPE" => ErrorCode::RuntimeType,
            "RUNTIME_UNKNOWN_CALL" => ErrorCode::RuntimeUnknownCall,
            "RUNTIME_RECURSION" => ErrorCode::RuntimeRecursion,
            "RUNTIME_BUDGET" => ErrorCode::RuntimeBudget,
            "INTERNAL" => ErrorCode::Internal,
            other => ErrorCode::Unknown(other.to_string()),
        }
    }

    /// The wire form of this code.
    pub fn as_wire(&self) -> &str {
        match self {
            ErrorCode::EnvJson => "ENV_JSON",
            ErrorCode::FuncsJson => "FUNCS_JSON",
            ErrorCode::FuncsVersion => "FUNCS_VERSION",
            ErrorCode::FuncsInvalid => "FUNCS_INVALID",
            ErrorCode::ModeUnknown => "MODE_UNKNOWN",
            ErrorCode::EngineUnknown => "ENGINE_UNKNOWN",
            ErrorCode::HandleUnknown => "HANDLE_UNKNOWN",
            ErrorCode::HandleLimit => "HANDLE_LIMIT",
            ErrorCode::LimitsInvalid => "LIMITS_INVALID",
            ErrorCode::ParseSyntax => "PARSE_SYNTAX",
            ErrorCode::ParseEmpty => "PARSE_EMPTY",
            ErrorCode::ParseTooLarge => "PARSE_TOO_LARGE",
            ErrorCode::ParseTooDeep => "PARSE_TOO_DEEP",
            ErrorCode::CheckType => "CHECK_TYPE",
            ErrorCode::CheckUnknownName => "CHECK_UNKNOWN_NAME",
            ErrorCode::CheckUnknownFunction => "CHECK_UNKNOWN_FUNCTION",
            ErrorCode::CheckArity => "CHECK_ARITY",
            ErrorCode::CheckFuncBody => "CHECK_FUNC_BODY",
            ErrorCode::RuntimeType => "RUNTIME_TYPE",
            ErrorCode::RuntimeUnknownCall => "RUNTIME_UNKNOWN_CALL",
            ErrorCode::RuntimeRecursion => "RUNTIME_RECURSION",
            ErrorCode::RuntimeBudget => "RUNTIME_BUDGET",
            ErrorCode::Internal => "INTERNAL",
            ErrorCode::Unknown(other) => other.as_str(),
        }
    }
}

impl fmt::Display for ErrorCode {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_wire())
    }
}

/// A structured MBEL evaluation error (`$error` envelope).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MbelError {
    pub code: ErrorCode,
    pub message: String,
    pub pos: Option<Position>,
}

/// Everything that can go wrong at the Rust/MBEL boundary.
#[derive(Debug)]
pub enum Error {
    /// MBEL returned its `$error`/`$code`/`$pos` envelope.
    Mbel(MbelError),
    /// Wasm execution trapped (other than fuel exhaustion).
    Trap(String),
    /// The wasmtime fuel budget was exhausted; the evaluator is poisoned.
    Timeout,
    /// wasmtime failed to compile, instantiate or run the host call.
    Wasm(String),
    /// Invalid JSON/UTF-16, an ABI mismatch or a manifest/version drift.
    Protocol(String),
    /// The evaluator trapped earlier and cannot be reused.
    Poisoned,
    /// The session handle was released, LRU-evicted or never created by this
    /// evaluator.
    UnknownSession(String),
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Error::Mbel(e) => match e.pos {
                Some(p) => write!(
                    f,
                    "mbel error {} at {}:{}: {}",
                    e.code, p.line, p.col, e.message
                ),
                None => write!(f, "mbel error {}: {}", e.code, e.message),
            },
            Error::Trap(message) => write!(f, "mbel wasm trap: {message}"),
            Error::Timeout => f.write_str("mbel wasmtime fuel budget exhausted"),
            Error::Wasm(message) => write!(f, "wasmtime error: {message}"),
            Error::Protocol(message) => write!(f, "mbel protocol error: {message}"),
            Error::Poisoned => {
                f.write_str("mbel evaluator is poisoned after a wasm trap; create a new evaluator")
            }
            Error::UnknownSession(handle) => {
                write!(f, "unknown session handle {handle:?} (released or evicted)")
            }
        }
    }
}

impl std::error::Error for Error {}

/// Handle for one live MBEL session, bound to the [`Evaluator`] that created
/// it.
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct SessionId(String);

impl SessionId {
    pub fn as_str(&self) -> &str {
        &self.0
    }
}

impl fmt::Display for SessionId {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.0)
    }
}

/// Shared MBEL runtime: wasmtime engine + compiled C-ABI module + validated
/// manifest. Compile once per process and share it; create one [`Evaluator`]
/// per worker/thread.
pub struct Mbel {
    engine: WasmtimeEngine,
    module: Module,
    abi_version: u32,
    engine_version: String,
    session_limit: usize,
}

impl Mbel {
    /// Verify the embedded wasm hash and manifest, compile the module and
    /// cross-check the manifest compiled into the wasm (`describe_abi()`).
    pub fn new() -> Result<Self, Error> {
        let digest = sha256_hex(WASM_BYTES);
        if digest != WASM_SHA256 {
            return Err(Error::Protocol(format!(
                "embedded mbel-cabi.wasm sha256 {digest} does not match pinned {WASM_SHA256}"
            )));
        }

        let manifest = parse_manifest(MANIFEST_JSON)?;
        if manifest.abi_version != SUPPORTED_ABI_VERSION {
            return Err(Error::Protocol(format!(
                "unsupported MBEL ABI version {} (this crate supports {SUPPORTED_ABI_VERSION})",
                manifest.abi_version
            )));
        }
        if manifest.engine_version != CRATE_VERSION {
            return Err(Error::Protocol(format!(
                "crate version {CRATE_VERSION} does not match embedded engineVersion {}",
                manifest.engine_version
            )));
        }

        let mut config = Config::new();
        config.consume_fuel(true);
        let engine = WasmtimeEngine::new(&config).map_err(|e| Error::Wasm(e.to_string()))?;
        let module =
            Module::from_binary(&engine, WASM_BYTES).map_err(|e| Error::Wasm(e.to_string()))?;

        let mbel = Mbel {
            engine,
            module,
            abi_version: manifest.abi_version,
            engine_version: manifest.engine_version,
            session_limit: manifest.session_limit,
        };

        // The wasm has its manifest compiled in; make sure the embedded copy
        // is exactly the same document.
        let embedded_value: Value = serde_json::from_str(MANIFEST_JSON)
            .map_err(|e| Error::Protocol(format!("embedded mbel.abi.json is invalid: {e}")))?;
        let mut probe = mbel.evaluator()?;
        let runtime_manifest = probe.describe_abi()?;
        let runtime_value: Value = serde_json::from_str(&runtime_manifest)
            .map_err(|e| Error::Protocol(format!("describe_abi() returned invalid JSON: {e}")))?;
        if runtime_value != embedded_value {
            return Err(Error::Protocol(
                "wasm describe_abi() does not match the embedded mbel.abi.json".to_string(),
            ));
        }

        Ok(mbel)
    }

    /// Create a fresh evaluator (one wasmtime instance). Use one per
    /// worker/thread; keep it alive for repeated calls and sessions.
    pub fn evaluator(&self) -> Result<Evaluator, Error> {
        Evaluator::new(self)
    }

    pub fn abi_version(&self) -> u32 {
        self.abi_version
    }

    pub fn engine_version(&self) -> &str {
        &self.engine_version
    }

    pub fn session_limit(&self) -> usize {
        self.session_limit
    }
}

fn sha256_hex(bytes: &[u8]) -> String {
    let digest = Sha256::digest(bytes);
    let mut out = String::with_capacity(digest.len() * 2);
    for byte in digest {
        use std::fmt::Write as _;
        let _ = write!(out, "{byte:02x}");
    }
    out
}

fn align8(value: usize) -> usize {
    (value + 7) & !7
}

/// A live MBEL instance with its own `Store`, scratch region and session
/// registry (LRU, bounded by the manifest's `sessionLimit`).
pub struct Evaluator {
    store: Store<()>,
    memory: Memory,
    instance: Instance,
    scratch_base: usize,
    scratch_end: usize,
    cursor: usize,
    fuel: Option<u64>,
    poisoned: bool,
    session_limit: usize,
    sessions: VecDeque<SessionId>,
}

impl Evaluator {
    fn new(mbel: &Mbel) -> Result<Self, Error> {
        let engine = &mbel.engine;
        let mut store = Store::new(engine, ());
        // Fuel is enabled for the whole module so any call can set a fresh
        // per-call budget. Start with an effectively unlimited budget for the
        // start section / instantiation.
        store
            .set_fuel(u64::MAX)
            .map_err(|e| Error::Wasm(format!("failed to set wasmtime fuel: {e}")))?;

        let mut linker = Linker::new(engine);
        // wasi_snapshot_preview1.fd_write: stub is enough; engine panics on
        // stderr are optional (see playground/mbel-cabi.md).
        linker
            .func_wrap(
                "wasi_snapshot_preview1",
                "fd_write",
                |_fd: i32, _iov: i32, _iovcnt: i32, _nwritten: i32| -> i32 { 0 },
            )
            .map_err(|e| Error::Wasm(e.to_string()))?;
        // __moonbit_time_unstable.now: () -> i64 Unix milliseconds, matching
        // the JS hosts' clock semantics.
        linker
            .func_new(
                "__moonbit_time_unstable",
                "now",
                FuncType::new(engine, Vec::new(), vec![ValType::I64]),
                |_caller, _params, results: &mut [Val]| -> Result<(), wasmtime::Error> {
                    let ms = SystemTime::now()
                        .duration_since(UNIX_EPOCH)
                        .map(|d| d.as_millis() as i64)
                        .unwrap_or(0);
                    results[0] = Val::I64(ms);
                    Ok(())
                },
            )
            .map_err(|e| Error::Wasm(e.to_string()))?;

        let instance = linker
            .instantiate(&mut store, &mbel.module)
            .map_err(|e| Error::Wasm(e.to_string()))?;
        let memory = instance
            .get_memory(&mut store, "memory")
            .ok_or_else(|| Error::Protocol("mbel wasm exports no `memory`".to_string()))?;

        // Reserve a scratch region above the engine's initial heap. It is
        // reused and rewritten before every call.
        let previous_pages = memory
            .grow(&mut store, INITIAL_SCRATCH_PAGES)
            .map_err(|e| Error::Wasm(e.to_string()))?;
        let scratch_base = (previous_pages as usize)
            .checked_mul(PAGE_SIZE)
            .and_then(|v| v.checked_add(8))
            .ok_or_else(|| Error::Protocol("mbel scratch offset overflow".to_string()))?;
        let scratch_end = memory.data_size(&store);

        Ok(Evaluator {
            store,
            memory,
            instance,
            scratch_base,
            scratch_end,
            cursor: scratch_base,
            fuel: None,
            poisoned: false,
            session_limit: mbel.session_limit,
            sessions: VecDeque::new(),
        })
    }

    /// Enable a host-side hard timeout as a wasmtime fuel budget (reset
    /// before every wasm call). `None` (default) leaves only MBEL's own
    /// limits active. When fuel runs out, the call returns
    /// [`Error::Timeout`] and the evaluator becomes [`Error::Poisoned`];
    /// create a fresh evaluator from [`Mbel::evaluator`].
    pub fn set_fuel(&mut self, fuel: Option<u64>) {
        self.fuel = fuel;
    }

    /// Current wasmtime fuel budget, if any.
    pub fn fuel(&self) -> Option<u64> {
        self.fuel
    }

    /// True when a wasm trap poisoned this evaluator.
    pub fn is_poisoned(&self) -> bool {
        self.poisoned
    }

    /// Number of live sessions tracked by this evaluator.
    pub fn session_count(&self) -> usize {
        self.sessions.len()
    }

    /// Maximum live sessions (from the embedded manifest).
    pub fn session_limit(&self) -> usize {
        self.session_limit
    }

    fn ensure_scratch(&mut self, total_len: usize) -> Result<(), Error> {
        if total_len <= self.scratch_end - self.scratch_base {
            self.cursor = self.scratch_base;
            return Ok(());
        }
        let need = total_len
            .checked_add(8)
            .ok_or_else(|| Error::Protocol("mbel input size overflow".to_string()))?;
        let current = self.memory.data_size(&self.store);
        let new_end = current
            .checked_add(need)
            .ok_or_else(|| Error::Protocol("mbel input size overflow".to_string()))?;
        if new_end > i32::MAX as usize {
            return Err(Error::Protocol(
                "mbel input exceeds the wasm32 address space".to_string(),
            ));
        }
        let pages = ((need + PAGE_SIZE - 1) / PAGE_SIZE) as u64;
        self.memory
            .grow(&mut self.store, pages)
            .map_err(|e| Error::Wasm(e.to_string()))?;
        self.scratch_base = current + 8;
        self.scratch_end = self.memory.data_size(&self.store);
        self.cursor = self.scratch_base;
        Ok(())
    }

    /// Write one UTF-16LE string (u32 code-unit count at ptr-4, two NUL
    /// terminator code units) into the scratch region.
    fn write_arg(&mut self, units: &[u16]) -> Result<i32, Error> {
        let ptr = self.cursor;
        if ptr > i32::MAX as usize {
            return Err(Error::Protocol(
                "mbel input exceeds the wasm32 address space".to_string(),
            ));
        }
        let count = u32::try_from(units.len())
            .map_err(|_| Error::Protocol("mbel string exceeds u32 length".to_string()))?;
        self.memory
            .write(&mut self.store, ptr - 4, &count.to_le_bytes())
            .map_err(|e| Error::Wasm(e.to_string()))?;
        let mut bytes = Vec::with_capacity(units.len() * 2 + 4);
        for unit in units {
            bytes.extend_from_slice(&unit.to_le_bytes());
        }
        bytes.extend_from_slice(&[0, 0, 0, 0]);
        self.memory
            .write(&mut self.store, ptr, &bytes)
            .map_err(|e| Error::Wasm(e.to_string()))?;
        // Leave a 4-byte gap after the terminator so the next argument's
        // length header (at next_ptr - 4) never overlaps this terminator.
        self.cursor = align8(ptr + units.len() * 2 + 8);
        Ok(ptr as i32)
    }

    fn read_output(&mut self, ptr: i32) -> Result<String, Error> {
        if ptr < 4 {
            return Err(Error::Protocol(format!(
                "mbel returned invalid string pointer {ptr}"
            )));
        }
        let ptr = ptr as usize;
        let size = self.memory.data_size(&self.store);
        if ptr > size {
            return Err(Error::Protocol(format!(
                "mbel returned string pointer {ptr} outside linear memory ({size} bytes)"
            )));
        }
        let mut header = [0u8; 4];
        self.memory
            .read(&self.store, ptr - 4, &mut header)
            .map_err(|e| Error::Wasm(e.to_string()))?;
        let units = u32::from_le_bytes(header) as usize;
        let byte_len = units
            .checked_mul(2)
            .ok_or_else(|| Error::Protocol("mbel result length overflow".to_string()))?;
        let end = ptr
            .checked_add(byte_len)
            .ok_or_else(|| Error::Protocol("mbel result pointer overflow".to_string()))?;
        if end > size {
            return Err(Error::Protocol(format!(
                "mbel returned a string ({byte_len} bytes at {ptr}) outside linear memory ({size} bytes)"
            )));
        }
        let mut raw = vec![0u8; byte_len];
        self.memory
            .read(&self.store, ptr, &mut raw)
            .map_err(|e| Error::Wasm(e.to_string()))?;
        let code_units: Vec<u16> = raw
            .chunks_exact(2)
            .map(|pair| u16::from_le_bytes([pair[0], pair[1]]))
            .collect();
        String::from_utf16(&code_units)
            .map_err(|e| Error::Protocol(format!("mbel returned invalid UTF-16: {e}")))
    }

    fn call_raw(&mut self, name: &str, args: &[&str]) -> Result<String, Error> {
        if self.poisoned {
            return Err(Error::Poisoned);
        }

        // Encode every argument first so we know the total scratch span.
        let encoded: Vec<Vec<u16>> = args
            .iter()
            .map(|arg| arg.encode_utf16().collect::<Vec<u16>>())
            .collect();
        let mut total = 0usize;
        for units in &encoded {
            if units.len() > u32::MAX as usize {
                return Err(Error::Protocol(
                    "mbel argument exceeds u32 length".to_string(),
                ));
            }
            let span = align8(
                units
                    .len()
                    .checked_mul(2)
                    .and_then(|v| v.checked_add(8))
                    .ok_or_else(|| Error::Protocol("mbel argument size overflow".to_string()))?,
            );
            total = total
                .checked_add(span)
                .ok_or_else(|| Error::Protocol("mbel call input size overflow".to_string()))?;
        }
        self.ensure_scratch(total)?;

        let mut ptrs = Vec::with_capacity(encoded.len());
        for units in &encoded {
            ptrs.push(self.write_arg(units)?);
        }
        let params: Vec<Val> = ptrs.into_iter().map(Val::I32).collect();

        let func = self
            .instance
            .get_func(&mut self.store, name)
            .ok_or_else(|| Error::Protocol(format!("mbel wasm exports no `{name}` function")))?;
        let fuel = self.fuel.unwrap_or(u64::MAX);
        self.store
            .set_fuel(fuel)
            .map_err(|e| Error::Wasm(format!("failed to set wasmtime fuel: {e}")))?;

        let mut results = [Val::I32(0)];
        match func.call(&mut self.store, &params, &mut results) {
            Ok(()) => {
                let ptr = results[0].i32().ok_or_else(|| {
                    Error::Protocol(format!("mbel export `{name}` did not return an i32"))
                })?;
                self.read_output(ptr)
            }
            Err(err) => {
                self.poisoned = true;
                Err(classify_call_error(err))
            }
        }
    }

    fn call(&mut self, name: &str, args: &[&str]) -> Result<String, Error> {
        let raw = self.call_raw(name, args)?;
        decode_response(raw, false)
    }

    /// For the two diagnostic exports (`dump_ast`, `disassemble`), whose
    /// success output is plain text rather than JSON. An actual `$error`
    /// envelope still parses and maps to [`Error::Mbel`].
    fn call_diagnostic(&mut self, name: &str, args: &[&str]) -> Result<String, Error> {
        let raw = self.call_raw(name, args)?;
        decode_response(raw, true)
    }

    /// Evaluate `expr` in dynamic (`eval`) mode with the requested engine.
    /// `env_json` is the raw JSON environment; success returns the engine's
    /// JSON output verbatim.
    pub fn eval_expr(
        &mut self,
        expr: &str,
        env_json: &str,
        engine: EngineKind,
    ) -> Result<String, Error> {
        self.call("eval_expr", &[expr, env_json, engine.as_str()])
    }

    /// Evaluate `expr` in statically checked mode.
    pub fn eval_checked(
        &mut self,
        expr: &str,
        env_json: &str,
        engine: EngineKind,
    ) -> Result<String, Error> {
        self.call("eval_checked", &[expr, env_json, engine.as_str()])
    }

    /// Evaluate `expr` in the legacy Jexl dialect.
    pub fn eval_jexl(
        &mut self,
        expr: &str,
        env_json: &str,
        engine: EngineKind,
    ) -> Result<String, Error> {
        self.call("eval_jexl", &[expr, env_json, engine.as_str()])
    }

    /// Evaluate with per-call MBEL limits.
    pub fn eval_with_limits(
        &mut self,
        expr: &str,
        env_json: &str,
        engine: EngineKind,
        limits: &Limits,
    ) -> Result<String, Error> {
        let limits_json = limits.to_json();
        self.call(
            "eval_with_limits",
            &[expr, env_json, engine.as_str(), &limits_json],
        )
    }

    /// Evaluate with expression-defined functions registered for this call.
    pub fn eval_with_functions(
        &mut self,
        expr: &str,
        env_json: &str,
        funcs_json: &str,
        mode: Mode,
        engine: EngineKind,
    ) -> Result<String, Error> {
        self.call(
            "eval_with_functions",
            &[expr, env_json, funcs_json, mode.as_str(), engine.as_str()],
        )
    }

    /// Resolve the signatures of an expression-defined function set.
    pub fn describe_functions(&mut self, funcs_json: &str) -> Result<String, Error> {
        self.call("describe_functions", &[funcs_json])
    }

    /// The ABI manifest compiled into the wasm.
    pub fn describe_abi(&mut self) -> Result<String, Error> {
        self.call("describe_abi", &[])
    }

    /// The wasm's UTF-16 string layout descriptor.
    pub fn abi_layout(&mut self) -> Result<String, Error> {
        self.call("abi_layout", &[])
    }

    /// Dump the parsed AST of `source` (diagnostic helper; success output is
    /// plain text, not JSON).
    pub fn dump_ast(&mut self, source: &str) -> Result<String, Error> {
        self.call_diagnostic("dump_ast", &[source])
    }

    /// Disassemble the bytecode of `source` under `env_json` (diagnostic
    /// helper; success output is plain text, not JSON).
    pub fn disassemble(&mut self, source: &str, env_json: &str) -> Result<String, Error> {
        self.call_diagnostic("disassemble", &[source, env_json])
    }

    fn touch(&mut self, session: &SessionId) -> Result<(), Error> {
        let Some(index) = self.sessions.iter().position(|s| s == session) else {
            return Err(Error::UnknownSession(session.to_string()));
        };
        if index + 1 != self.sessions.len() {
            if let Some(item) = self.sessions.remove(index) {
                self.sessions.push_back(item);
            }
        }
        Ok(())
    }

    /// Register a function set in a new session. When the manifest's
    /// `sessionLimit` is reached, the least-recently-used session is released
    /// first. `defaults_json` is the engine's default bindings JSON (pass `""`
    /// for none).
    pub fn create_session(
        &mut self,
        funcs_json: &str,
        mode: Mode,
        engine: EngineKind,
        defaults_json: &str,
    ) -> Result<SessionId, Error> {
        if self.poisoned {
            return Err(Error::Poisoned);
        }
        // Make room by releasing the least-recently-used session.
        while self.sessions.len() >= self.session_limit && !self.sessions.is_empty() {
            let oldest =
                self.sessions.front().cloned().ok_or_else(|| {
                    Error::Protocol("session queue unexpectedly empty".to_string())
                })?;
            match self.call("release_session", &[oldest.as_str()]) {
                Ok(_) => {
                    self.sessions.pop_front();
                }
                Err(Error::Mbel(mbel)) if mbel.code == ErrorCode::HandleUnknown => {
                    self.sessions.pop_front();
                }
                Err(err) => return Err(err),
            }
        }
        let raw = self.call(
            "create_session",
            &[funcs_json, mode.as_str(), engine.as_str(), defaults_json],
        )?;
        let parsed: Value = serde_json::from_str(&raw)
            .map_err(|e| Error::Protocol(format!("create_session returned invalid JSON: {e}")))?;
        let handle = parsed
            .get("handle")
            .and_then(Value::as_str)
            .ok_or_else(|| {
                Error::Protocol("create_session response has no string `handle`".to_string())
            })?;
        let session = SessionId(handle.to_string());
        self.sessions.push_back(session.clone());
        Ok(session)
    }

    /// Evaluate an expression in an existing session.
    pub fn eval_session(
        &mut self,
        session: &SessionId,
        expr: &str,
        env_json: &str,
    ) -> Result<String, Error> {
        self.touch(session)?;
        self.call("eval_session", &[session.as_str(), expr, env_json])
    }

    /// Inspect a live session.
    pub fn describe_session(&mut self, session: &SessionId) -> Result<String, Error> {
        self.touch(session)?;
        self.call("describe_session", &[session.as_str()])
    }

    /// Lower (or explicitly raise, within MBEL rules) a live session's limits.
    pub fn configure_session(
        &mut self,
        session: &SessionId,
        limits: &Limits,
    ) -> Result<String, Error> {
        self.touch(session)?;
        let limits_json = limits.to_json();
        self.call("configure_session", &[session.as_str(), &limits_json])
    }

    /// Release a live session. Calling release again (or after LRU eviction)
    /// returns [`Error::UnknownSession`].
    pub fn release_session(&mut self, session: &SessionId) -> Result<(), Error> {
        if !self.sessions.contains(session) {
            return Err(Error::UnknownSession(session.to_string()));
        }
        match self.call("release_session", &[session.as_str()]) {
            Ok(_) => {
                self.sessions.retain(|s| s != session);
                Ok(())
            }
            Err(Error::Mbel(mbel)) if mbel.code == ErrorCode::HandleUnknown => {
                self.sessions.retain(|s| s != session);
                Err(Error::Mbel(mbel))
            }
            Err(err) => Err(err),
        }
    }
}

fn classify_call_error(err: wasmtime::Error) -> Error {
    let trap = err.downcast_ref::<Trap>().copied();
    match trap {
        Some(Trap::OutOfFuel) => Error::Timeout,
        Some(_) => Error::Trap(err.to_string()),
        None => Error::Wasm(err.to_string()),
    }
}

fn decode_response(raw: String, allow_non_json: bool) -> Result<String, Error> {
    let value: Value = match serde_json::from_str(&raw) {
        Ok(value) => value,
        Err(_) if allow_non_json => return Ok(raw),
        Err(e) => return Err(Error::Protocol(format!("mbel returned invalid JSON: {e}"))),
    };
    if let Some(object) = value.as_object() {
        if let (Some(error), Some(code)) = (object.get("$error"), object.get("$code")) {
            if let (Some(message), Some(code)) = (error.as_str(), code.as_str()) {
                let pos = match object.get("$pos") {
                    None | Some(Value::Null) => None,
                    Some(pos) => {
                        let line = pos
                            .get("line")
                            .and_then(Value::as_u64)
                            .and_then(|v| u32::try_from(v).ok())
                            .ok_or_else(|| {
                                Error::Protocol(
                                    "mbel error envelope has invalid `$pos.line`".to_string(),
                                )
                            })?;
                        let col = pos
                            .get("col")
                            .and_then(Value::as_u64)
                            .and_then(|v| u32::try_from(v).ok())
                            .ok_or_else(|| {
                                Error::Protocol(
                                    "mbel error envelope has invalid `$pos.col`".to_string(),
                                )
                            })?;
                        Some(Position { line, col })
                    }
                };
                return Err(Error::Mbel(MbelError {
                    code: ErrorCode::from_wire(code),
                    message: message.to_string(),
                    pos,
                }));
            }
        }
    }
    // Return the original text, never a re-serialization: int/float spelling
    // and formatting stay exactly as MBEL produced them.
    Ok(raw)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn embedded_wasm_hash_matches_pin() {
        assert_eq!(sha256_hex(WASM_BYTES), WASM_SHA256);
        assert_eq!(WASM_SHA256.len(), 64);
    }

    #[test]
    fn error_code_wire_roundtrip() {
        for code in [
            "ENV_JSON",
            "CHECK_TYPE",
            "RUNTIME_BUDGET",
            "HANDLE_UNKNOWN",
            "LIMITS_INVALID",
        ] {
            assert_eq!(ErrorCode::from_wire(code).as_wire(), code);
        }
        let future = ErrorCode::from_wire("SOME_FUTURE_CODE");
        assert_eq!(future, ErrorCode::Unknown("SOME_FUTURE_CODE".to_string()));
        assert_eq!(future.as_wire(), "SOME_FUTURE_CODE");
    }

    #[test]
    fn limits_json_only_contains_set_fields() {
        let limits = Limits {
            max_steps: Some(10),
            allow_raise: Some(true),
            ..Limits::default()
        };
        assert_eq!(limits.to_json(), r#"{"maxSteps":10,"allowRaise":true}"#);
        assert_eq!(Limits::default().to_json(), "{}");
    }

    #[test]
    fn wasmtime_traps_map_to_trap_or_timeout() {
        let trap = classify_call_error(wasmtime::Error::new(Trap::UnreachableCodeReached));
        assert!(matches!(trap, Error::Trap(message) if !message.is_empty()));
        let timeout = classify_call_error(wasmtime::Error::new(Trap::OutOfFuel));
        assert!(matches!(timeout, Error::Timeout));
    }

    #[test]
    fn decode_response_errors_and_raw_passthrough() {
        assert!(matches!(
            decode_response("not json".to_string(), false),
            Err(Error::Protocol(_))
        ));
        assert!(matches!(
            decode_response(r#"{"$error":"x"}"#.to_string(), false),
            Ok(_)
        ));
        assert!(matches!(
            decode_response(r#"{"$error":"x","$code":7}"#.to_string(), false),
            Ok(_)
        ));

        let err = decode_response(
            r#"{"$error":"boom","$code":"RUNTIME_BUDGET","$pos":{"line":2,"col":9}}"#.to_string(),
            false,
        )
        .unwrap_err();
        match err {
            Error::Mbel(m) => {
                assert_eq!(m.code, ErrorCode::RuntimeBudget);
                assert_eq!(m.message, "boom");
                assert_eq!(m.pos, Some(Position { line: 2, col: 9 }));
            }
            other => panic!("expected Mbel error, got {other:?}"),
        }

        assert!(matches!(
            decode_response(
                r#"{"$error":"x","$code":"PARSE_SYNTAX","$pos":{"line":"bad","col":1}}"#
                    .to_string(),
                false
            ),
            Err(Error::Protocol(_))
        ));

        // Huge integers and floats must pass through untouched, never via f64.
        let huge = r#"{"n":123456789012345678901234567890123456789,"f":1.0}"#.to_string();
        assert_eq!(decode_response(huge.clone(), false).unwrap(), huge);
        // Diagnostics may return plain text; strict callers reject it.
        let text = "bin(+,int:1,int:2)".to_string();
        assert_eq!(decode_response(text.clone(), true).unwrap(), text);
        assert!(matches!(
            decode_response(text, false),
            Err(Error::Protocol(_))
        ));
        // ...but a diagnostic error envelope is still mapped to Mbel.
        let envelope =
            r#"{"$error":"parse error","$code":"PARSE_SYNTAX","$pos":{"line":1,"col":1}}"#
                .to_string();
        assert!(matches!(
            decode_response(envelope, true),
            Err(Error::Mbel(_))
        ));
    }
}
