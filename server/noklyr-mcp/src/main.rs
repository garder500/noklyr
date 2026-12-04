mod code_mode;
mod compact;
mod config;
mod mcp;
mod s3;
mod sync;

use std::thread;

use config::{NodeConfig, NodeStore};
use mcp::McpMode;
use sync::{
    encode_pk, generate_pairing_token, public_key_fingerprint, run_sync_http_server, PairingUri,
};

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let cfg = NodeConfig::default();
    let store = match NodeStore::new(&cfg.data_dir) {
        Ok(s) => s,
        Err(e) => {
            eprintln!("Failed to initialize data_dir {:?}: {e}", cfg.data_dir);
            std::process::exit(1);
        }
    };

    match args.first().map(String::as_str) {
        Some("serve") => {
            let mode = if args.iter().any(|a| a == "--classic-tools") {
                McpMode::Classic
            } else {
                McpMode::Code
            };
            if args.iter().any(|a| a == "--stdio") {
                if let Err(err) = mcp::run_stdio_loop(&store, mode) {
                    eprintln!("noklyr-mcp stdio error: {err}");
                    std::process::exit(1);
                }
            } else {
                let mcp_bind = cfg.mcp_http_bind.clone();
                let mcp_dir = cfg.data_dir.clone();
                thread::spawn(move || {
                    if let Ok(mcp_store) = NodeStore::new(&mcp_dir)
                        && let Err(e) = mcp::run_mcp_http_server(&mcp_bind, mcp_store, mode)
                    {
                        eprintln!("MCP HTTP error: {e}");
                    }
                });

                if let Err(e) = run_sync_http_server(&cfg.sync_bind, store) {
                    eprintln!("Sync HTTP error: {e}");
                    std::process::exit(1);
                }
            }
        }
        Some("pair") => {
            let endpoint = args
                .windows(2)
                .find(|w| w[0] == "--endpoint")
                .map(|w| w[1].clone())
                .unwrap_or_else(|| format!("http://{}", cfg.sync_bind));

            let sk = store.load_or_create_keypair().expect("keypair init failed");
            let token = generate_pairing_token();
            store
                .save_pairing_token(&token)
                .expect("failed to save pairing token");

            let uri = PairingUri {
                version: 1,
                endpoint,
                server_public_key_b64: encode_pk(&sk.public_key()),
                token_b64: token.token_b64,
            };

            if let Some(qr) = uri.render_ascii_qr() {
                println!("{qr}");
            }
            println!("Pairing URI (valid 5 min):\n{}", uri.to_uri());
            println!("Fingerprint: {}", public_key_fingerprint(&sk.public_key()));
        }
        Some("status") | None => {
            let sk = store.load_or_create_keypair().expect("keypair init failed");
            let peers = store.load_peers().unwrap_or_default();
            let vault = store.load_encrypted_vault().unwrap_or_default();

            println!("noklyr-mcp v{}", env!("CARGO_PKG_VERSION"));
            println!("  data_dir      : {}", cfg.data_dir.display());
            println!("  fingerprint   : {}", public_key_fingerprint(&sk.public_key()));
            println!("  paired_peers  : {}", peers.len());
            println!(
                "  synced_vault  : {} SSH, {} S3",
                vault.ssh_profiles.len(),
                vault.s3_profiles.len()
            );
            println!("  mcp_http_bind : {}", cfg.mcp_http_bind);
            println!("  sync_bind     : {}", cfg.sync_bind);
            println!(
                "Usage: noklyr-mcp <status|pair [--endpoint URL]|serve [--stdio] [--classic-tools]>"
            );
        }
        Some(other) => {
            eprintln!("Unknown command: {other}");
            eprintln!(
                "Usage: noklyr-mcp <status|pair [--endpoint URL]|serve [--stdio] [--classic-tools]>"
            );
            std::process::exit(2);
        }
    }
}
