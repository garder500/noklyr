use std::io::{self, BufRead, Write};
use std::process::Command;

use serde_json::{json, Value};
use tiny_http::{Header, Method, Response, Server, StatusCode};

use crate::config::{NodeStore, ToolPolicy};

/// Runs the MCP JSON-RPC 2.0 server over `stdio` (for local agent harnesses).
pub fn run_stdio_loop(store: &NodeStore) -> io::Result<()> {
    let stdin = io::stdin();
    let mut stdout = io::stdout();

    for line in stdin.lock().lines() {
        let line = line?;
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }

        if let Some(response) = handle_jsonrpc_message(trimmed, store) {
            writeln!(stdout, "{response}")?;
            stdout.flush()?;
        }
    }

    Ok(())
}

/// Runs the local Streamable HTTP MCP endpoint (`POST /mcp` on `127.0.0.1:8786`).
pub fn run_mcp_http_server(bind_addr: &str, store: NodeStore) -> Result<(), String> {
    let server = Server::http(bind_addr)
        .map_err(|e| format!("failed to bind MCP HTTP server on {bind_addr}: {e}"))?;

    eprintln!("noklyr-mcp local MCP HTTP listening on http://{bind_addr}/mcp");

    for mut req in server.incoming_requests() {
        if req.method() == &Method::Post && req.url() == "/mcp" {
            let mut body = String::new();
            let _ = req.as_reader().read_to_string(&mut body);
            let reply = handle_jsonrpc_message(&body, &store)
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
pub fn handle_jsonrpc_message(raw: &str, store: &NodeStore) -> Option<String> {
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
                "tools": [
                    {
                        "name": "noklyr_list_profiles",
                        "description": "List SSH and S3 profiles synced from the paired Noklyr mobile app (metadata & policies only, no secrets).",
                        "inputSchema": { "type": "object", "properties": {} }
                    },
                    {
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
                    },
                    {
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
                    }
                ]
            }
        }),
        "tools/call" => {
            let params = req.get("params").cloned().unwrap_or(Value::Null);
            let name = params.get("name").and_then(Value::as_str).unwrap_or("");
            let args = params.get("arguments").cloned().unwrap_or(Value::Null);
            let result = execute_tool(name, &args, store);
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

fn execute_tool(name: &str, args: &Value, store: &NodeStore) -> Value {
    let vault = match store.load_encrypted_vault() {
        Ok(v) => v,
        Err(e) => return tool_error(&format!("Failed to load synced vault: {e}")),
    };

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
            let s3: Vec<Value> = vault
                .s3_profiles
                .iter()
                .map(|p| {
                    json!({
                        "id": p.id,
                        "label": p.label,
                        "endpoint": p.endpoint,
                        "region": p.region,
                        "bucket": p.bucket,
                        "policies": p.policies,
                    })
                })
                .collect();

            tool_text(&json!({ "ssh_profiles": ssh, "s3_profiles": s3 }).to_string())
        }
        "noklyr_ssh_exec_readonly" | "noklyr_ssh_exec" => {
            let profile_id = args.get("profile_id").and_then(Value::as_str).unwrap_or("");
            let command = args.get("command").and_then(Value::as_str).unwrap_or("");
            let policy_key = if name == "noklyr_ssh_exec_readonly" {
                "ssh.exec_readonly"
            } else {
                "ssh.exec"
            };

            let Some(profile) = vault
                .ssh_profiles
                .iter()
                .find(|p| p.id == profile_id || p.label == profile_id)
            else {
                return tool_error(&format!("SSH profile not found: {profile_id}"));
            };

            let policy = profile
                .policies
                .get(policy_key)
                .copied()
                .unwrap_or(ToolPolicy::Confirm);

            match policy {
                ToolPolicy::Deny => tool_error(&format!(
                    "Permission denied: policy for {policy_key} on {} is DENY.",
                    profile.label
                )),
                ToolPolicy::Confirm => tool_error(&format!(
                    "Approval required: policy for {policy_key} on {} is CONFIRM. Approve on Noklyr mobile before running `{command}`.",
                    profile.label
                )),
                ToolPolicy::Auto => {
                    let output = Command::new("ssh")
                        .arg("-o")
                        .arg("BatchMode=yes")
                        .arg("-o")
                        .arg("ConnectTimeout=5")
                        .arg("-p")
                        .arg(profile.port.to_string())
                        .arg(format!("{}@{}", profile.username, profile.host))
                        .arg(command)
                        .output();

                    match output {
                        Ok(out) => {
                            let stdout = String::from_utf8_lossy(&out.stdout);
                            let stderr = String::from_utf8_lossy(&out.stderr);
                            tool_text(&format!(
                                "exit={}\n{}{}",
                                out.status.code().unwrap_or(-1),
                                stdout,
                                stderr
                            ))
                        }
                        Err(e) => tool_error(&format!("Failed to run ssh: {e}")),
                    }
                }
            }
        }
        _ => tool_error(&format!("Unknown tool: {name}")),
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

    #[test]
    fn responds_to_initialize_tools_list_and_enforces_policies() {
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

        let init = handle_jsonrpc_message(
            r#"{"jsonrpc":"2.0","id":1,"method":"initialize"}"#,
            &store,
        )
        .unwrap();
        assert!(init.contains("noklyr-mcp"));

        let list = handle_jsonrpc_message(
            r#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#,
            &store,
        )
        .unwrap();
        assert!(list.contains("noklyr_list_profiles"));

        let confirm_call = handle_jsonrpc_message(
            r#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"noklyr_ssh_exec","arguments":{"profile_id":"vps-prod","command":"reboot"}}}"#,
            &store,
        )
        .unwrap();
        assert!(confirm_call.contains("Approval required"));
        let _ = std::fs::remove_dir_all(&tmp);
    }
}
