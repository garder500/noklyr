use std::io::{self, BufRead, Write};

/// Minimal MCP JSON-RPC stdio skeleton (v0.2 will expose synced SSH & S3 tools).
pub fn run_stdio_loop() -> io::Result<()> {
    let stdin = io::stdin();
    let mut stdout = io::stdout();

    for line in stdin.lock().lines() {
        let line = line?;
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }

        if let Some(response) = handle_jsonrpc_message(trimmed) {
            writeln!(stdout, "{response}")?;
            stdout.flush()?;
        }
    }

    Ok(())
}

/// Handles basic MCP lifecycle requests (`initialize`, `ping`, `tools/list`).
pub fn handle_jsonrpc_message(raw: &str) -> Option<String> {
    if raw.contains("\"initialize\"") {
        Some(
            r#"{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":"2025-03-26","capabilities":{"tools":{}},"serverInfo":{"name":"noklyr-mcp","version":"0.1.0"}}}"#
                .to_string(),
        )
    } else if raw.contains("\"tools/list\"") {
        Some(r#"{"jsonrpc":"2.0","id":1,"result":{"tools":[]}}"#.to_string())
    } else if raw.contains("\"ping\"") {
        Some(r#"{"jsonrpc":"2.0","id":1,"result":{}}"#.to_string())
    } else {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn responds_to_initialize_and_tools_list() {
        let init = handle_jsonrpc_message(r#"{"jsonrpc":"2.0","id":1,"method":"initialize"}"#)
            .expect("initialize should return a response");
        assert!(init.contains("noklyr-mcp"));

        let tools = handle_jsonrpc_message(r#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#)
            .expect("tools/list should return a response");
        assert!(tools.contains("\"tools\":[]"));
    }
}
