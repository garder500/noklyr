mod config;
mod mcp;
mod sync;

use config::NodeConfig;
use sync::PairingUri;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let cfg = NodeConfig::default();

    match args.first().map(String::as_str) {
        Some("serve") => {
            if args.iter().any(|a| a == "--stdio") {
                if let Err(err) = mcp::run_stdio_loop() {
                    eprintln!("noklyr-mcp stdio error: {err}");
                    std::process::exit(1);
                }
            } else {
                println!(
                    "noklyr-mcp daemon scaffold ready (MCP HTTP: {}, Sync/Pairing: {})",
                    cfg.mcp_http_bind, cfg.sync_bind
                );
            }
        }
        Some("pair") => {
            let endpoint = args
                .windows(2)
                .find(|w| w[0] == "--endpoint")
                .map(|w| w[1].clone())
                .unwrap_or_else(|| format!("http://{}", cfg.sync_bind));

            let uri = PairingUri {
                version: 1,
                endpoint,
                server_public_key_b64: "PENDING_X25519_KEYGEN_V02".to_string(),
                token_b64: "PENDING_EPHEMERAL_TOKEN_V02".to_string(),
            };
            println!("Pairing URI (v0.2 scaffold):\n{}", uri.to_uri());
        }
        Some("status") | None => {
            println!("noklyr-mcp v0.1.0");
            println!("  data_dir      : {}", cfg.data_dir.display());
            println!("  mcp_http_bind : {}", cfg.mcp_http_bind);
            println!("  sync_bind     : {}", cfg.sync_bind);
            println!("Usage: noklyr-mcp <status|pair [--endpoint URL]|serve [--stdio]>");
        }
        Some(other) => {
            eprintln!("Unknown command: {other}");
            eprintln!("Usage: noklyr-mcp <status|pair [--endpoint URL]|serve [--stdio]>");
            std::process::exit(2);
        }
    }
}
