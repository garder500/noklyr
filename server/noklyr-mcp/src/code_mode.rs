use std::cell::RefCell;
use std::rc::Rc;

use boa_engine::{
    gc::{Finalize, Trace, Tracer},
    js_string, Context, JsNativeError, JsResult, JsValue, NativeFunction, Source,
};
use serde_json::{json, Value};

use crate::config::{NodeStore, SyncedVaultPayload};
use crate::mcp::execute_raw_tool;

const MAX_CALLS_PER_SCRIPT: usize = 25;
const MAX_LOG_LINES: usize = 200;
const MAX_OUTPUT_CHARS: usize = 16_384;
const LOOP_ITERATION_LIMIT: u64 = 100_000;
const RECURSION_LIMIT: usize = 128;

struct SdkEntry {
    namespace: &'static str,
    sdk_path: &'static str,
    raw_name: &'static str,
    signature: &'static str,
    description: &'static str,
}

const SDK_ENTRIES: &[SdkEntry] = &[
    SdkEntry {
        namespace: "noklyr.profiles",
        sdk_path: "noklyr.profiles.list",
        raw_name: "noklyr_list_profiles",
        signature: "noklyr.profiles.list(): Promise<{ ssh_profiles: any[]; s3_profiles: any[] }>;",
        description: "List synced SSH and S3 profiles (metadata and policies only, no secrets).",
    },
    SdkEntry {
        namespace: "noklyr.ssh",
        sdk_path: "noklyr.ssh.execReadonly",
        raw_name: "noklyr_ssh_exec_readonly",
        signature: "noklyr.ssh.execReadonly(args: { profile: string; command: string }): Promise<string>;",
        description: "Run a read-only command on a synced SSH profile (policy: ssh.exec_readonly).",
    },
    SdkEntry {
        namespace: "noklyr.ssh",
        sdk_path: "noklyr.ssh.exec",
        raw_name: "noklyr_ssh_exec",
        signature: "noklyr.ssh.exec(args: { profile: string; command: string }): Promise<string>;",
        description: "Run a mutating/administrative command on a synced SSH profile (policy: ssh.exec).",
    },
    SdkEntry {
        namespace: "noklyr.s3",
        sdk_path: "noklyr.s3.listBuckets",
        raw_name: "noklyr_s3_list_buckets",
        signature: "noklyr.s3.listBuckets(args: { profile: string }): Promise<{ profile: string; buckets: { name: string; creation_date?: string }[] }>;",
        description: "Discover buckets accessible on a synced S3 account profile (policy: s3.list).",
    },
    SdkEntry {
        namespace: "noklyr.s3",
        sdk_path: "noklyr.s3.list",
        raw_name: "noklyr_s3_list",
        signature: "noklyr.s3.list(args: { profile: string; bucket?: string; prefix?: string; continuation_token?: string; max_keys?: number }): Promise<{ bucket: string; prefix: string; prefixes: string[]; objects: any[]; is_truncated: boolean; next_continuation_token?: string }>;",
        description: "List prefixes and objects in a synced S3 bucket (policy: s3.list).",
    },
    SdkEntry {
        namespace: "noklyr.s3",
        sdk_path: "noklyr.s3.get",
        raw_name: "noklyr_s3_get",
        signature: "noklyr.s3.get(args: { profile: string; bucket?: string; key: string }): Promise<string>;",
        description: "Read a UTF-8 text/JSON/YAML/log object from a synced S3 bucket (policy: s3.get).",
    },
    SdkEntry {
        namespace: "noklyr.s3",
        sdk_path: "noklyr.s3.put",
        raw_name: "noklyr_s3_put",
        signature: "noklyr.s3.put(args: { profile: string; bucket?: string; key: string; content: string; content_type?: string }): Promise<{ ok: boolean; bucket: string; key: string; bytes: number }>;",
        description: "Write a text object to a synced S3 bucket (policy: s3.put).",
    },
    SdkEntry {
        namespace: "noklyr.s3",
        sdk_path: "noklyr.s3.delete",
        raw_name: "noklyr_s3_delete",
        signature: "noklyr.s3.delete(args: { profile: string; bucket?: string; key: string }): Promise<{ ok: boolean; bucket: string; key: string }>;",
        description: "Delete an object from a synced S3 bucket (policy: s3.delete).",
    },
];

pub fn compact_sdk_reference() -> String {
    let mut lines = Vec::with_capacity(SDK_ENTRIES.len());
    for entry in SDK_ENTRIES {
        lines.push(format!("{} // {}", entry.signature, entry.description));
    }
    lines.join("\n")
}

pub fn search_tools(query: &str, namespace: &str) -> String {
    let q = query.trim().to_ascii_lowercase();
    let ns = namespace.trim().to_ascii_lowercase();
    let tokens: Vec<&str> = q
        .split(|c: char| !c.is_ascii_alphanumeric())
        .filter(|t| !t.is_empty())
        .collect();

    let mut matched = Vec::new();
    for entry in SDK_ENTRIES {
        let entry_ns = entry.namespace.to_ascii_lowercase();
        if !ns.is_empty() && entry_ns != ns && !entry_ns.starts_with(&format!("{ns}.")) {
            continue;
        }
        if q.is_empty() || q == "*" {
            matched.push(entry);
            continue;
        }
        let hay = format!(
            "{} {} {} {}",
            entry.sdk_path, entry.raw_name, entry.signature, entry.description
        )
        .to_ascii_lowercase();
        if hay.contains(&q) || (!tokens.is_empty() && tokens.iter().all(|t| hay.contains(t))) {
            matched.push(entry);
        }
    }

    if matched.is_empty() {
        return format!(
            "No tools matched query=\"{query}\" namespace=\"{namespace}\".\nAvailable namespaces: noklyr.profiles, noklyr.ssh, noklyr.s3"
        );
    }

    let mut out = format!("// Matched {} tool(s):\n", matched.len());
    for entry in matched {
        out.push_str(entry.signature);
        out.push_str(" // ");
        out.push_str(entry.description);
        out.push('\n');
    }
    out.trim_end().to_string()
}

struct SandboxState {
    vault: SyncedVaultPayload,
    calls: usize,
    logs: Vec<String>,
}

#[derive(Clone)]
struct SharedState(Rc<RefCell<SandboxState>>);

impl Finalize for SharedState {}

// SAFETY: `SandboxState` holds only plain Rust data and zero Boa GC handles.
unsafe impl Trace for SharedState {
    #[inline]
    unsafe fn trace(&self, _tracer: &mut Tracer) {}
    #[inline]
    unsafe fn trace_non_roots(&self) {}
    #[inline]
    fn run_finalizer(&self) {}
}

const SDK_PRELUDE_JS: &str = r#"
const __parseOut = (raw) => {
  if (typeof raw !== 'string') return raw;
  const t = raw.trim();
  if (!t) return '';
  if ((t[0] === '{' && t[t.length - 1] === '}') || (t[0] === '[' && t[t.length - 1] === ']')) {
    try { return JSON.parse(t); } catch (_) {}
  }
  return raw;
};
const __fmtLog = (v) => {
  if (typeof v === 'string') return v;
  try { return JSON.stringify(v); } catch (_) { return String(v); }
};
globalThis.console = {
  log: (...a) => globalThis.__noklyr_log(a.map(__fmtLog).join(' ')),
  warn: (...a) => globalThis.__noklyr_log('[warn] ' + a.map(__fmtLog).join(' ')),
  error: (...a) => globalThis.__noklyr_log('[error] ' + a.map(__fmtLog).join(' ')),
};
globalThis.callTool = async (rawName, args) => {
  const payload = JSON.stringify(args && typeof args === 'object' ? args : {});
  const res = globalThis.__noklyr_call(String(rawName), payload);
  return __parseOut(res);
};
globalThis.noklyr = {
  profiles: {
    list: () => globalThis.callTool('noklyr_list_profiles', {}),
  },
  ssh: {
    execReadonly: (args = {}) => globalThis.callTool('noklyr_ssh_exec_readonly', args),
    exec: (args = {}) => globalThis.callTool('noklyr_ssh_exec', args),
  },
  s3: {
    listBuckets: (args = {}) => globalThis.callTool('noklyr_s3_list_buckets', args),
    list: (args = {}) => globalThis.callTool('noklyr_s3_list', args),
    get: (args = {}) => globalThis.callTool('noklyr_s3_get', args),
    put: (args = {}) => globalThis.callTool('noklyr_s3_put', args),
    delete: (args = {}) => globalThis.callTool('noklyr_s3_delete', args),
  },
};
"#;

fn build_wrapped_script(code: &str) -> String {
    format!(
        r#"
globalThis.__noklyrDone = false;
globalThis.__noklyrOk = false;
globalThis.__noklyrResultJson = 'null';
globalThis.__noklyrErr = null;
(async function __noklyrMain() {{
{code}
}})().then(
  (val) => {{
    globalThis.__noklyrOk = true;
    try {{
      const s = JSON.stringify(val === undefined ? null : val);
      globalThis.__noklyrResultJson = s === undefined ? 'null' : s;
    }} catch (_) {{
      globalThis.__noklyrResultJson = JSON.stringify(String(val));
    }}
    globalThis.__noklyrDone = true;
  }},
  (err) => {{
    globalThis.__noklyrOk = false;
    globalThis.__noklyrErr = err && err.stack ? String(err.stack) : String(err);
    globalThis.__noklyrDone = true;
  }}
);
"#
    )
}

pub fn execute_code(code: &str, store: &NodeStore) -> Value {
    if code.trim().is_empty() {
        return json!({ "ok": false, "error": "Missing non-empty 'code' parameter." });
    }
    let vault = match store.load_encrypted_vault() {
        Ok(v) => v,
        Err(e) => return json!({ "ok": false, "error": format!("Failed to load synced vault: {e}") }),
    };
    execute_code_with_vault(code, vault)
}

pub fn execute_code_with_vault(code: &str, vault: SyncedVaultPayload) -> Value {
    if code.trim().is_empty() {
        return json!({ "ok": false, "error": "Missing non-empty 'code' parameter." });
    }

    let state = Rc::new(RefCell::new(SandboxState {
        vault,
        calls: 0,
        logs: Vec::new(),
    }));
    let shared = SharedState(Rc::clone(&state));

    let mut context = Context::default();
    context
        .runtime_limits_mut()
        .set_loop_iteration_limit(LOOP_ITERATION_LIMIT);
    context
        .runtime_limits_mut()
        .set_recursion_limit(RECURSION_LIMIT);

    let call_fn = NativeFunction::from_copy_closure_with_captures(
        |_this, args, cap: &SharedState, ctx| -> JsResult<JsValue> {
            let raw_name = args
                .first()
                .cloned()
                .unwrap_or_default()
                .to_string(ctx)?
                .to_std_string_escaped();
            let raw_args_json = args
                .get(1)
                .cloned()
                .unwrap_or_default()
                .to_string(ctx)?
                .to_std_string_escaped();

            let parsed_args: Value =
                serde_json::from_str(&raw_args_json).unwrap_or_else(|_| json!({}));

            let vault_snapshot = {
                let mut st = cap.0.borrow_mut();
                if st.calls >= MAX_CALLS_PER_SCRIPT {
                    return Err(JsNativeError::error()
                        .with_message(format!(
                            "Exceeded max tool calls per script ({MAX_CALLS_PER_SCRIPT})."
                        ))
                        .into());
                }
                st.calls += 1;
                st.vault.clone()
            };

            match execute_raw_tool(&raw_name, &parsed_args, &vault_snapshot) {
                Ok(out) => Ok(JsValue::from(js_string!(out))),
                Err(err_msg) => Err(JsNativeError::error().with_message(err_msg).into()),
            }
        },
        shared.clone(),
    );

    let log_fn = NativeFunction::from_copy_closure_with_captures(
        |_this, args, cap: &SharedState, ctx| -> JsResult<JsValue> {
            let line = args
                .first()
                .cloned()
                .unwrap_or_default()
                .to_string(ctx)?
                .to_std_string_escaped();
            let mut st = cap.0.borrow_mut();
            if st.logs.len() < MAX_LOG_LINES {
                st.logs.push(line);
            }
            Ok(JsValue::undefined())
        },
        shared,
    );

    if let Err(e) = context.register_global_builtin_callable(
        js_string!("__noklyr_call"),
        2,
        call_fn,
    ) {
        return json!({ "ok": false, "error": format!("Sandbox init error: {e}") });
    }
    if let Err(e) = context.register_global_builtin_callable(
        js_string!("__noklyr_log"),
        1,
        log_fn,
    ) {
        return json!({ "ok": false, "error": format!("Sandbox init error: {e}") });
    }

    if let Err(e) = context.eval(Source::from_bytes(SDK_PRELUDE_JS)) {
        return json!({ "ok": false, "error": format!("SDK prelude error: {e}") });
    }

    let wrapped = build_wrapped_script(code);
    if let Err(e) = context.eval(Source::from_bytes(&wrapped)) {
        return json!({ "ok": false, "error": format!("Script execution error: {e}") });
    }

    let jobs_err = context.run_jobs().err();

    let global = context.global_object();
    let done = global
        .get(js_string!("__noklyrDone"), &mut context)
        .ok()
        .and_then(|v| v.as_boolean())
        .unwrap_or(false);
    let ok = global
        .get(js_string!("__noklyrOk"), &mut context)
        .ok()
        .and_then(|v| v.as_boolean())
        .unwrap_or(false);
    let result_json = global
        .get(js_string!("__noklyrResultJson"), &mut context)
        .ok()
        .and_then(|v| v.to_string(&mut context).ok())
        .map(|s| s.to_std_string_escaped())
        .unwrap_or_else(|| "null".to_string());
    let err_str = global
        .get(js_string!("__noklyrErr"), &mut context)
        .ok()
        .filter(|v| !v.is_null_or_undefined())
        .and_then(|v| v.to_string(&mut context).ok())
        .map(|s| s.to_std_string_escaped())
        .or_else(|| jobs_err.map(|e| e.to_string()));

    let st = state.borrow();
    let mut payload = if !done {
        json!({
            "ok": false,
            "error": "Async script did not settle (unresolved Promise or execution limit exceeded).",
            "calls": st.calls,
        })
    } else if ok {
        let parsed_result: Value =
            serde_json::from_str(&result_json).unwrap_or(Value::String(result_json));
        json!({
            "ok": true,
            "result": parsed_result,
            "calls": st.calls,
        })
    } else {
        json!({
            "ok": false,
            "error": err_str.unwrap_or_else(|| "Execution failed.".to_string()),
            "calls": st.calls,
        })
    };

    let cleaned_logs: Vec<String> = st
        .logs
        .iter()
        .map(|l| crate::compact::clean_plain_text(l))
        .filter(|l| !l.is_empty())
        .collect();
    if !cleaned_logs.is_empty()
        && let Some(obj) = payload.as_object_mut()
    {
        obj.insert("logs".to_string(), json!(cleaned_logs));
    }

    let serialized = payload.to_string();
    if serialized.chars().count() <= MAX_OUTPUT_CHARS {
        payload
    } else {
        let preview = crate::compact::head_tail_truncate(&serialized, MAX_OUTPUT_CHARS - 512);
        json!({
            "ok": payload["ok"],
            "truncated": true,
            "note": format!("Output exceeded {MAX_OUTPUT_CHARS} chars; filter or summarize data in JavaScript before returning."),
            "preview": preview,
            "calls": st.calls,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::{SyncedS3Profile, SyncedSshProfile, ToolPolicy};
    use std::collections::HashMap;
    use std::thread;
    use tiny_http::{Response, Server, StatusCode};

    fn test_vault(s3_endpoint: &str) -> SyncedVaultPayload {
        SyncedVaultPayload {
            sync_id: "s1".to_string(),
            timestamp: "2026-12-04T13:20:00Z".to_string(),
            ssh_profiles: vec![
                SyncedSshProfile {
                    id: "n1".to_string(),
                    label: "vps-prod".to_string(),
                    host: "100.64.0.12".to_string(),
                    port: 22,
                    username: "deploy".to_string(),
                    auth_kind: "ed25519Key".to_string(),
                    private_key_pem: None,
                    policies: HashMap::from([
                        ("ssh.exec_readonly".to_string(), ToolPolicy::Auto),
                        ("ssh.exec".to_string(), ToolPolicy::Confirm),
                    ]),
                },
                SyncedSshProfile {
                    id: "n2".to_string(),
                    label: "vps-locked".to_string(),
                    host: "100.64.0.13".to_string(),
                    port: 22,
                    username: "root".to_string(),
                    auth_kind: "ed25519Key".to_string(),
                    private_key_pem: None,
                    policies: HashMap::from([("ssh.exec".to_string(), ToolPolicy::Deny)]),
                },
            ],
            s3_profiles: vec![SyncedS3Profile {
                id: "b1".to_string(),
                label: "backups".to_string(),
                endpoint: s3_endpoint.to_string(),
                region: "eu-west-3".to_string(),
                bucket: "prod-bak".to_string(),
                access_key_id: "AKIAEXAMPLE".to_string(),
                secret_access_key: "SECRETEXAMPLE".to_string(),
                path_style: true,
                policies: HashMap::from([
                    ("s3.list".to_string(), ToolPolicy::Auto),
                    ("s3.get".to_string(), ToolPolicy::Auto),
                    ("s3.put".to_string(), ToolPolicy::Confirm),
                    ("s3.delete".to_string(), ToolPolicy::Deny),
                ]),
            }],
        }
    }

    #[test]
    fn search_filters_by_namespace_and_keywords() {
        let s3_only = search_tools("", "noklyr.s3");
        assert!(s3_only.contains("noklyr.s3.list"));
        assert!(s3_only.contains("noklyr.s3.delete"));
        assert!(!s3_only.contains("noklyr.ssh.exec"));

        let ssh_ro = search_tools("readonly", "");
        assert!(ssh_ro.contains("noklyr.ssh.execReadonly"));
        assert!(!ssh_ro.contains("noklyr.s3.list"));
    }

    #[test]
    fn boa_chains_profiles_and_s3_with_promise_all_and_filtering() {
        let server = Server::http("127.0.0.1:0").unwrap();
        let addr = server.server_addr().to_ip().unwrap();
        let endpoint = format!("http://{addr}");

        let handle = thread::spawn(move || {
            for _ in 0..2 {
                let req = server.recv().unwrap();
                let url = req.url().to_string();
                if url.starts_with("/prod-bak?") && url.contains("list-type=2") {
                    let xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<ListBucketResult>
  <Contents><Key>app.log</Key><LastModified>2026-12-04T13:20:00Z</LastModified><ETag>"1"</ETag><Size>22</Size></Contents>
  <Contents><Key>ignore.tmp</Key><LastModified>2026-12-04T13:20:00Z</LastModified><ETag>"2"</ETag><Size>5</Size></Contents>
</ListBucketResult>"#;
                    let _ = req.respond(Response::from_string(xml).with_status_code(StatusCode(200)));
                } else if url == "/prod-bak/app.log" {
                    let _ = req.respond(
                        Response::from_string("INFO boot\nERROR disk full").with_status_code(StatusCode(200)),
                    );
                } else {
                    panic!("Unexpected S3 path: {url}");
                }
            }
        });

        let js = r#"
const profs = await noklyr.profiles.list();
const bucketLabel = profs.s3_profiles[0].label;
const listed = await noklyr.s3.list({ profile: bucketLabel });
const logs = listed.objects.filter(o => o.key.endsWith('.log'));
const contents = await Promise.all(logs.map(o => noklyr.s3.get({ profile: bucketLabel, key: o.key })));
const errors = contents[0].split('\n').filter(l => l.includes('ERROR'));
console.log('scanned', logs.length);
return { bucket: bucketLabel, errors, sshCount: profs.ssh_profiles.length };
"#;
        let out = execute_code_with_vault(js, test_vault(&endpoint));
        handle.join().unwrap();

        assert_eq!(out["ok"], true, "unexpected error: {out}");
        assert_eq!(out["calls"], 3);
        assert_eq!(out["logs"][0], "scanned 1");
        assert_eq!(out["result"]["bucket"], "backups");
        assert_eq!(out["result"]["errors"][0], "ERROR disk full");
        assert_eq!(out["result"]["sshCount"], 2);
    }

    #[test]
    fn boa_enforces_confirm_and_deny_policies_and_loop_limit() {
        let vault = test_vault("http://127.0.0.1:1");
        let js_policy = r#"
let confirmErr = '';
let denyErr = '';
try {
  await noklyr.ssh.exec({ profile: 'vps-prod', command: 'reboot' });
} catch (e) {
  confirmErr = String(e);
}
try {
  await noklyr.s3.delete({ profile: 'backups', key: 'x' });
} catch (e) {
  denyErr = String(e);
}
return { confirmErr, denyErr };
"#;
        let out = execute_code_with_vault(js_policy, vault.clone());
        assert_eq!(out["ok"], true);
        assert!(out["result"]["confirmErr"]
            .as_str()
            .unwrap()
            .contains("Approval required"));
        assert!(out["result"]["denyErr"]
            .as_str()
            .unwrap()
            .contains("Permission denied"));

        // Infinite loop must fail cleanly via loop_iteration_limit.
        let inf = execute_code_with_vault("while (true) {}", vault);
        assert_eq!(inf["ok"], false);
    }
}
