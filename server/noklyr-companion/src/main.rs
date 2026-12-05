//! Noklyr Companion — expose des dossiers et des commandes autorisées
//! depuis un PC vers l'application Noklyr (protocole v1).

use std::path::Path;
use std::sync::Arc;

use noklyr_companion::cli::{self, Command};
use noklyr_companion::config::{self, Config};
use noklyr_companion::error::CliError;
use noklyr_companion::state::AppState;
use noklyr_companion::{http, pair, token};

#[tokio::main]
async fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if let Err(err) = run(args).await {
        eprintln!("noklyr-companion : {err}");
        std::process::exit(1);
    }
}

async fn run(args: Vec<String>) -> Result<(), CliError> {
    let invocation = cli::parse(args)?;
    let explicit = invocation.config.as_deref();

    match invocation.command {
        Command::Help => {
            println!("{}", cli::help_text());
            Ok(())
        }
        Command::Version => {
            println!("noklyr-companion {}", env!("CARGO_PKG_VERSION"));
            Ok(())
        }
        Command::List => cli::list(explicit),
        Command::AddProject { path, name, write, exec, allow } => {
            cli::add_project(explicit, &path, name, write, exec, allow)
        }
        Command::Pair { json, host } => {
            let config = Config::load_or_create(&cli::config_path(explicit))?;
            let token = token::load_or_create(&config::token_path(explicit))?;
            pair::run(&config, &token, json, host)
        }
        Command::Serve => serve(explicit).await,
    }
}

async fn serve(explicit: Option<&Path>) -> Result<(), CliError> {
    let config_path = cli::config_path(explicit);
    let config = Config::load_or_create(&config_path)?;
    config.validate()?;

    let token_path = config::token_path(explicit);
    let token = token::load_or_create(&token_path)?;

    let state = Arc::new(AppState::build(&config, token, pair::hostname()));
    let app = http::router(state.clone());

    let address = format!("{}:{}", config.bind, config.port);
    let listener = tokio::net::TcpListener::bind(&address).await.map_err(|err| {
        CliError::new(format!("impossible d'écouter sur {address} : {err}"))
    })?;
    let bound = listener
        .local_addr()
        .map(|addr| addr.to_string())
        .unwrap_or_else(|_| address.clone());

    println!("noklyr-companion {} — protocole 1", env!("CARGO_PKG_VERSION"));
    println!("  écoute  : http://{bound}");
    println!("  config  : {}", config_path.display());
    println!("  jeton   : {} (0600)", token_path.display());
    println!("  projets : {}", state.projects.len());

    axum::serve(listener, app)
        .with_graceful_shutdown(shutdown())
        .await
        .map_err(|err| CliError::new(format!("serveur arrêté : {err}")))
}

async fn shutdown() {
    let _ = tokio::signal::ctrl_c().await;
    println!("\narrêt demandé, fermeture du compagnon");
}
