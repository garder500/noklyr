//! Noklyr Relay — publie une salle de mini-jeu sur un hôte public, pour
//! qu'un ami joue depuis n'importe quel navigateur, sans application.

use std::net::SocketAddr;

use noklyr_relay::config::Config;
use noklyr_relay::rooms::Relay;
use noklyr_relay::routes;

#[tokio::main]
async fn main() {
    if let Err(error) = run().await {
        eprintln!("noklyr-relay : {error}");
        std::process::exit(1);
    }
}

async fn run() -> Result<(), String> {
    let config = Config::from_env()?;
    let relay = Relay::new(config.clone());
    let reaper = relay.spawn_reaper();
    let app = routes::router(relay);

    let listener = tokio::net::TcpListener::bind(config.address())
        .await
        .map_err(|error| format!("impossible d'écouter sur {} : {error}", config.address()))?;
    let bound = listener
        .local_addr()
        .map(|address| address.to_string())
        .unwrap_or_else(|_| config.address());

    println!("noklyr-relay {} — relais public", env!("CARGO_PKG_VERSION"));
    println!("  écoute   : http://{bound}");
    println!("  public   : {}", config.public_base_url);
    println!("  limites  : {} salles, {} invités/salle", config.max_rooms, config.max_guests);

    let served = axum::serve(
        listener,
        app.into_make_service_with_connect_info::<SocketAddr>(),
    )
    .with_graceful_shutdown(shutdown())
    .await
    .map_err(|error| format!("serveur arrêté : {error}"));

    reaper.abort();
    served
}

/// `SIGTERM` (systemd) ou `Ctrl-C` : arrêt propre, connexions en cours closes.
async fn shutdown() {
    #[cfg(unix)]
    {
        use tokio::signal::unix::{SignalKind, signal};
        match signal(SignalKind::terminate()) {
            Ok(mut terminate) => {
                tokio::select! {
                    _ = tokio::signal::ctrl_c() => {}
                    _ = terminate.recv() => {}
                }
            }
            Err(_) => {
                let _ = tokio::signal::ctrl_c().await;
            }
        }
    }
    #[cfg(not(unix))]
    {
        let _ = tokio::signal::ctrl_c().await;
    }
    println!("\narrêt demandé, fermeture du relais");
}
