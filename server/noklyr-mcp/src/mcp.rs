use std::fs;
use std::io::{self, BufRead, Write};
use std::path::PathBuf;
use std::process::Command;

use serde_json::{json, Value};
use tiny_http::{Header, Method, Response, Server, StatusCode};

use crate::code_mode;
use crate::config::{NodeStore, SyncedS3Profile, SyncedVaultPayload, ToolPolicy};
use crate::s3;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum McpMode {
    #[default]
    Code,
    Classic,
}

/// Runs the MCP JSON-RPC 2.0 server over `stdio` (for local agent harnesses).
pub fn run_stdio_loop(store: &NodeStore, mode: McpMode) -> io::Result<()> {
    let stdin = io::stdin();
    let mut stdout = io::stdout();

    for line in stdin.lock().lines() {
        let line = line?;
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }

        if let Some(response) = handle_jsonrpc_message(trimmed, store, mode) {
            writeln!(stdout, "{response}")?;
            stdout.flush()?;
        }
    }

    Ok(())
}

/// Runs the local Streamable HTTP MCP endpoint (`POST /mcp` on `127.0.0.1:8786`).
pub fn run_mcp_http_server(
    bind_addr: &str,
    store: NodeStore,
    mode: McpMode,
) -> Result<(), String> {
    let server = Server::http(bind_addr)
        .map_err(|e| format!("failed to bind MCP HTTP server on {bind_addr}: {e}"))?;

    eprintln!("noklyr-mcp local MCP HTTP listening on http://{bind_addr}/mcp (mode: {mode:?})");

    for mut req in server.incoming_requests() {
        if req.method() == &Method::Post && req.url() == "/mcp" {
            let mut body = String::new();
            let _ = req.as_reader().read_to_string(&mut body);
            let reply = handle_jsonrpc_message(&body, &store, mode)
                .unwrap_or_else(|| json!({"jsonrpc": "2.0", "result": {}}).to_string());
            let header = Header::from_bytes("Content-Type", "application/json").unwrap();
            let _ = req.respond(
                Response::from_string(reply)
                    .with_status_code(StatusCode(200))
                    .with_header(header),
            );
        } else {
            let _ = req.respond(Response::from_string("Not Found").with_status_code(StatusCode(404)));
        }
    }

    Ok(())
}

/// Dispatches MCP JSON-RPC 2.0 requests (`initialize`, `ping`, `tools/list`, `tools/call`).
pub fn handle_jsonrpc_message(raw: &str, store: &NodeStore, mode: McpMode) -> Option<String> {
    let req: Value = serde_json::from_str(raw).ok()?;
    let id = req.get("id").cloned()?;
    let method = req.get("method")?.as_str()?;

    let response = match method {
        "initialize" => json!({
            "jsonrpc": "2.0",
            "id": id,
            "result": {
                "protocolVersion": "2025-03-26",
                "capabilities": { "tools": {} },
                "serverInfo": {
                    "name": "noklyr-mcp",
                    "version": env!("CARGO_PKG_VERSION")
                }
            }
        }),
        "ping" => json!({
            "jsonrpc": "2.0",
            "id": id,
            "result": {}
        }),
        "tools/list" => json!({
            "jsonrpc": "2.0",
            "id": id,
            "result": {
                "tools": match mode {
                    McpMode::Code => code_mode_tools(),
                    McpMode::Classic => classic_tools(),
                }
            }
        }),
        "tools/call" => {
            let params = req.get("params").cloned().unwrap_or(Value::Null);
            let name = params.get("name").and_then(Value::as_str).unwrap_or("");
            let args = params.get("arguments").cloned().unwrap_or(Value::Null);
            let result = dispatch_tool_call(name, &args, store, mode);
            json!({
                "jsonrpc": "2.0",
                "id": id,
                "result": result
            })
        }
        _ => json!({
            "jsonrpc": "2.0",
            "id": id,
            "error": { "code": -32601, "message": format!("Method not found: {method}") }
        }),
    };

    Some(response.to_string())
}

fn code_mode_tools() -> Vec<Value> {
    let sdk_ref = code_mode::compact_sdk_reference();
    vec![
        json!({
            "name": "search",
            "description": "Search available Noklyr SDK functions (`noklyr.profiles`, `noklyr.ssh`, `noklyr.s3`) and return their TypeScript signatures.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "query": { "type": "string", "description": "Keywords or '*' to list matching functions" },
                    "namespace": { "type": "string", "description": "Optional namespace filter: noklyr.profiles, noklyr.ssh, or noklyr.s3" }
                }
            }
        }),
        json!({
            "name": "execute",
            "description": format!(
                "Execute an async ES2023 JavaScript script against synced SSH & S3 profiles in a sandboxed Boa JS runtime (policies enforced per call). Chain calls, filter data in JS, and `return` a compact result.\n\nSDK:\n{sdk_ref}"
            ),
            "inputSchema": {
                "type": "object",
                "properties": {
                    "code": { "type": "string", "description": "Async JavaScript body supporting await and return" }
                },
                "required": ["code"]
            }
        }),
    ]
}

fn classic_tools() -> Vec<Value> {
    vec![
        json!({
            "name": "noklyr_list_profiles",
            "description": "List SSH and S3 profiles synced from the paired Noklyr mobile app (metadata & policies only, no secrets).",
            "inputSchema": { "type": "object", "properties": {} }
        }),
        json!({
            "name": "noklyr_ssh_exec_readonly",
            "description": "Execute a read-only inspection command on a synced SSH profile (subject to profile ssh.exec_readonly policy).",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "profile_id": { "type": "string" },
                    "command": { "type": "string" }
                },
                "required": ["profile_id", "command"]
            }
        }),
        json!({
            "name": "noklyr_ssh_exec",
            "description": "Execute a general command on a synced SSH profile (subject to profile ssh.exec policy).",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "profile_id": { "type": "string" },
                    "command": { "type": "string" }
                },
                "required": ["profile_id", "command"]
            }
        }),
        json!({
            "name": "noklyr_s3_list_buckets",
            "description": "Discover buckets accessible on a synced S3 account profile (subject to profile s3.list policy).",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "profile": { "type": "string" }
                },
                "required": ["profile"]
            }
        }),
        json!({
            "name": "noklyr_s3_list",
            "description": "List prefixes and objects in a synced S3 profile (subject to profile s3.list policy).",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "profile": { "type": "string" },
                    "bucket": { "type": "string" },
                    "prefix": { "type": "string" },
                    "continuation_token": { "type": "string" },
                    "max_keys": { "type": "integer" }
                },
                "required": ["profile"]
            }
        }),
        json!({
            "name": "noklyr_s3_get",
            "description": "Read a UTF-8 text object from a synced S3 profile (subject to profile s3.get policy).",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "profile": { "type": "string" },
                    "bucket": { "type": "string" },
                    "key": { "type": "string" }
                },
                "required": ["profile", "key"]
            }
        }),
        json!({
            "name": "noklyr_s3_put",
            "description": "Write a text object to a synced S3 profile (subject to profile s3.put policy).",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "profile": { "type": "string" },
                    "bucket": { "type": "string" },
                    "key": { "type": "string" },
                    "content": { "type": "string" },
                    "content_type": { "type": "string" }
                },
                "required": ["profile", "key", "content"]
            }
        }),
        json!({
            "name": "noklyr_s3_delete",
            "description": "Delete an object from a synced S3 profile (subject to profile s3.delete policy).",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "profile": { "type": "string" },
                    "bucket": { "type": "string" },
                    "key": { "type": "string" }
                },
                "required": ["profile", "key"]
            }
        }),
    ]
}

fn dispatch_tool_call(name: &str, args: &Value, store: &NodeStore, mode: McpMode) -> Value {
    if mode == McpMode::Code {
        match name {
            "search" | "search_tools" => {
                let query = args.get("query").and_then(Value::as_str).unwrap_or("");
                let ns = args.get("namespace").and_then(Value::as_str).unwrap_or("");
                return tool_text(&code_mode::search_tools(query, ns));
            }
            "execute" | "execute_code" => {
                let code = args.get("code").and_then(Value::as_str).unwrap_or("");
                let out = code_mode::execute_code(code, store);
                return if out["ok"] == true {
                    tool_text(&out.to_string())
                } else {
                    tool_error(&out.to_string())
                };
            }
            _ => {}
        }
    }

    let vault = match store.load_encrypted_vault() {
        Ok(v) => v,
        Err(e) => return tool_error(&format!("Failed to load synced vault: {e}")),
    };

    match execute_raw_tool(name, args, &vault) {
        Ok(text) => tool_text(&crate::compact::compact_tool_output(&text, 16_384)),
        Err(err) => tool_error(&err),
    }
}

struct TempKeyFile {
    path: PathBuf,
}

impl TempKeyFile {
    fn create(pem: &str) -> Result<Self, String> {
        let mut path = std::env::temp_dir();
        path.push(format!(
            "noklyr_ssh_key_{}_{}.pem",
            std::process::id(),
            rand::random::<u64>()
        ));
        let mut content = pem.trim().to_string();
        content.push('\n');
        fs::write(&path, content.as_bytes())
            .map_err(|e| format!("Failed writing temp SSH key: {e}"))?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let _ = fs::set_permissions(&path, fs::Permissions::from_mode(0o600));
        }
        Ok(Self { path })
    }
}

impl Drop for TempKeyFile {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.path);
    }
}

fn resolve_s3_target<'a>(
    vault: &'a SyncedVaultPayload,
    args: &Value,
) -> Result<(&'a SyncedS3Profile, Option<String>), String> {
    let profile_ref = args
        .get("profile")
        .or_else(|| args.get("profile_id"))
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or("");
    let bucket_arg = args
        .get("bucket")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());

    let match_profile = |needle: &str| -> Option<&'a SyncedS3Profile> {
        let lower = needle.to_ascii_lowercase();
        vault.s3_profiles.iter().find(|p| {
            p.id == needle
                || p.label.to_ascii_lowercase() == lower
                || (!p.bucket.trim().is_empty() && p.bucket.to_ascii_lowercase() == lower)
        })
    };

    if !profile_ref.is_empty() {
        let profile =
            match_profile(profile_ref).ok_or_else(|| format!("S3 profile not found: {profile_ref}"))?;
        return Ok((profile, bucket_arg.map(str::to_string)));
    }

    if let Some(b) = bucket_arg {
        if let Some(profile) = match_profile(b) {
            let override_bucket = if profile.bucket.trim().is_empty() {
                Some(b.to_string())
            } else {
                None
            };
            return Ok((profile, override_bucket));
        }
        let discovery: Vec<&SyncedS3Profile> = vault
            .s3_profiles
            .iter()
            .filter(|p| p.bucket.trim().is_empty())
            .collect();
        if discovery.len() == 1 {
            return Ok((discovery[0], Some(b.to_string())));
        }
        return Err(format!("S3 profile not found: {b}"));
    }

    Err("S3 profile not found: ".to_string())
}

fn find_s3_profile<'a>(vault: &'a SyncedVaultPayload, args: &Value) -> Result<&'a SyncedS3Profile, String> {
    resolve_s3_target(vault, args).map(|(p, _)| p)
}

fn check_policy(
    policies: &std::collections::HashMap<String, ToolPolicy>,
    policy_key: &str,
    label: &str,
    action_desc: &str,
) -> Result<(), String> {
    let policy = policies
        .get(policy_key)
        .copied()
        .unwrap_or(ToolPolicy::Confirm);
    match policy {
        ToolPolicy::Auto => Ok(()),
        ToolPolicy::Deny => Err(format!(
            "Permission denied: policy for {policy_key} on {label} is DENY."
        )),
        ToolPolicy::Confirm => Err(format!(
            "Approval required: policy for {policy_key} on {label} is CONFIRM. Approve on Noklyr mobile before running `{action_desc}`."
        )),
    }
}

/// Shared policy-enforced implementation used by both Code Mode (`boa_engine`)
/// and `--classic-tools` MCP dispatch.
pub fn execute_raw_tool(
    name: &str,
    args: &Value,
    vault: &SyncedVaultPayload,
) -> Result<String, String> {
    match name {
        "noklyr_list_profiles" => {
            let ssh: Vec<Value> = vault
                .ssh_profiles
                .iter()
                .map(|p| {
                    json!({
                        "id": p.id,
                        "label": p.label,
                        "host": p.host,
                        "port": p.port,
                        "username": p.username,
                        "policies": p.policies,
                    })
                })
                .collect();
            let s3_list: Vec<Value> = vault
                .s3_profiles
                .iter()
                .map(|p| {
                    json!({
                        "id": p.id,
                        "label": p.label,
                        "endpoint": p.endpoint,
                        "region": p.region,
                        "bucket": p.bucket,
                        "mode": if p.bucket.trim().is_empty() { "discovery" } else { "pinned" },
                        "policies": p.policies,
                    })
                })
                .collect();

            Ok(json!({ "ssh_profiles": ssh, "s3_profiles": s3_list }).to_string())
        }
        "noklyr_ssh_exec_readonly" | "noklyr_ssh_exec" => {
            let profile_ref = args
                .get("profile_id")
                .or_else(|| args.get("profile"))
                .and_then(Value::as_str)
                .unwrap_or("");
            let command = args.get("command").and_then(Value::as_str).unwrap_or("");
            if command.trim().is_empty() {
                return Err("command is required".to_string());
            }
            let policy_key = if name == "noklyr_ssh_exec_readonly" {
                "ssh.exec_readonly"
            } else {
                "ssh.exec"
            };

            let profile = vault
                .ssh_profiles
                .iter()
                .find(|p| p.id == profile_ref || p.label == profile_ref)
                .ok_or_else(|| format!("SSH profile not found: {profile_ref}"))?;

            check_policy(&profile.policies, policy_key, &profile.label, command)?;

            let _temp_key = match profile.private_key_pem.as_deref() {
                Some(pem) if !pem.trim().is_empty() => Some(TempKeyFile::create(pem)?),
                _ => None,
            };

            let mut cmd = Command::new("ssh");
            cmd.arg("-o")
                .arg("BatchMode=yes")
                .arg("-o")
                .arg("ConnectTimeout=5")
                .arg("-p")
                .arg(profile.port.to_string());

            if let Some(ref key_file) = _temp_key {
                cmd.arg("-i")
                    .arg(&key_file.path)
                    .arg("-o")
                    .arg("IdentitiesOnly=yes");
            }

            let output = cmd
                .arg(format!("{}@{}", profile.username, profile.host))
                .arg(command)
                .output()
                .map_err(|e| format!("Failed to run ssh: {e}"))?;

            let stdout =
                crate::compact::clean_plain_text(&String::from_utf8_lossy(&output.stdout));
            let stderr =
                crate::compact::clean_plain_text(&String::from_utf8_lossy(&output.stderr));
            Ok(format!(
                "exit={}\n{}{}",
                output.status.code().unwrap_or(-1),
                stdout,
                stderr
            ))
        }
        "noklyr_s3_list_buckets" => {
            let profile = find_s3_profile(vault, args)?;
            check_policy(&profile.policies, "s3.list", &profile.label, "s3.listBuckets")?;
            let val = s3::s3_list_buckets(profile)?;
            Ok(val.to_string())
        }
        "noklyr_s3_list" => {
            let (profile, bucket_override) = resolve_s3_target(vault, args)?;
            let prefix = args.get("prefix").and_then(Value::as_str).unwrap_or("");
            let token = args.get("continuation_token").and_then(Value::as_str);
            let max_keys = args
                .get("max_keys")
                .and_then(Value::as_u64)
                .map(|n| n as u32);
            check_policy(&profile.policies, "s3.list", &profile.label, "s3.list")?;
            let val = s3::s3_list_with(
                profile,
                bucket_override.as_deref(),
                prefix,
                token,
                max_keys,
            )?;
            Ok(val.to_string())
        }
        "noklyr_s3_get" => {
            let (profile, bucket_override) = resolve_s3_target(vault, args)?;
            let key = args.get("key").and_then(Value::as_str).unwrap_or("");
            check_policy(&profile.policies, "s3.get", &profile.label, key)?;
            s3::s3_get_with(profile, bucket_override.as_deref(), key)
        }
        "noklyr_s3_put" => {
            let (profile, bucket_override) = resolve_s3_target(vault, args)?;
            let key = args.get("key").and_then(Value::as_str).unwrap_or("");
            let content = args.get("content").and_then(Value::as_str).unwrap_or("");
            let ct = args.get("content_type").and_then(Value::as_str);
            check_policy(&profile.policies, "s3.put", &profile.label, key)?;
            let val = s3::s3_put_with(profile, bucket_override.as_deref(), key, content, ct)?;
            Ok(val.to_string())
        }
        "noklyr_s3_delete" => {
            let (profile, bucket_override) = resolve_s3_target(vault, args)?;
            let key = args.get("key").and_then(Value::as_str).unwrap_or("");
            check_policy(&profile.policies, "s3.delete", &profile.label, key)?;
            let val = s3::s3_delete_with(profile, bucket_override.as_deref(), key)?;
            Ok(val.to_string())
        }
        _ => Err(format!("Unknown tool: {name}")),
    }
}

fn tool_text(text: &str) -> Value {
    json!({
        "content": [{ "type": "text", "text": text }]
    })
}

fn tool_error(message: &str) -> Value {
    json!({
        "isError": true,
        "content": [{ "type": "text", "text": message }]
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::{SyncedSshProfile, SyncedVaultPayload};
    use std::collections::HashMap;

    fn make_store() -> (PathBuf, NodeStore) {
        let tmp = std::env::temp_dir().join(format!("noklyr-mcp-test-{}", rand::random::<u64>()));
        let store = NodeStore::new(&tmp).unwrap();
        store
            .save_encrypted_vault(&SyncedVaultPayload {
                sync_id: "s1".to_string(),
                timestamp: "2026-12-04T01:30:00Z".to_string(),
                ssh_profiles: vec![SyncedSshProfile {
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
                }],
                s3_profiles: vec![],
            })
            .unwrap();
        (tmp, store)
    }

    #[test]
    fn code_mode_exposes_search_and_execute_and_runs_boa() {
        let (tmp, store) = make_store();

        let init = handle_jsonrpc_message(
            r#"{"jsonrpc":"2.0","id":1,"method":"initialize"}"#,
            &store,
            McpMode::Code,
        )
        .unwrap();
        assert!(init.contains("noklyr-mcp"));

        let list = handle_jsonrpc_message(
            r#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#,
            &store,
            McpMode::Code,
        )
        .unwrap();
        let list_val: Value = serde_json::from_str(&list).unwrap();
        let tools = list_val["result"]["tools"].as_array().unwrap();
        assert_eq!(tools.len(), 2);
        assert_eq!(tools[0]["name"], "search");
        assert_eq!(tools[1]["name"], "execute");
        assert!(tools[1]["description"].as_str().unwrap().contains("noklyr.s3.list"));

        let search_res = handle_jsonrpc_message(
            r#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"search","arguments":{"namespace":"noklyr.ssh"}}}"#,
            &store,
            McpMode::Code,
        )
        .unwrap();
        assert!(search_res.contains("noklyr.ssh.execReadonly"));

        let exec_res = handle_jsonrpc_message(
            r#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"execute","arguments":{"code":"const p = await noklyr.profiles.list(); return p.ssh_profiles[0].label;"}}}"#,
            &store,
            McpMode::Code,
        )
        .unwrap();
        assert!(exec_res.contains("vps-prod"));
        assert!(!exec_res.contains("\"isError\":true"));

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn classic_mode_responds_to_tools_list_and_enforces_policies() {
        let (tmp, store) = make_store();

        let list = handle_jsonrpc_message(
            r#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#,
            &store,
            McpMode::Classic,
        )
        .unwrap();
        assert!(list.contains("noklyr_list_profiles"));
        assert!(list.contains("noklyr_s3_list_buckets"));
        assert!(list.contains("noklyr_s3_list"));

        let confirm_call = handle_jsonrpc_message(
            r#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"noklyr_ssh_exec","arguments":{"profile_id":"vps-prod","command":"reboot"}}}"#,
            &store,
            McpMode::Classic,
        )
        .unwrap();
        assert!(confirm_call.contains("Approval required"));
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn resolves_discovery_s3_profile_and_dispatches_list_buckets() {
        let vault = SyncedVaultPayload {
            sync_id: "s2".to_string(),
            timestamp: "2026-12-06T00:00:00Z".to_string(),
            ssh_profiles: vec![],
            s3_profiles: vec![SyncedS3Profile {
                id: "s3-disc".to_string(),
                label: "r2-account".to_string(),
                endpoint: "https://acc.r2.cloudflarestorage.com".to_string(),
                region: "auto".to_string(),
                bucket: String::new(),
                access_key_id: "AKIA".to_string(),
                secret_access_key: "SECRET".to_string(),
                path_style: true,
                policies: HashMap::from([("s3.list".to_string(), ToolPolicy::Deny)]),
            }],
        };

        let (prof, override_b) = resolve_s3_target(
            &vault,
            &json!({ "profile": "r2-account", "bucket": "assets" }),
        )
        .unwrap();
        assert_eq!(prof.id, "s3-disc");
        assert_eq!(override_b.as_deref(), Some("assets"));

        let denied = execute_raw_tool(
            "noklyr_s3_list_buckets",
            &json!({ "profile": "r2-account" }),
            &vault,
        )
        .unwrap_err();
        assert!(denied.contains("DENY"));
    }
}
