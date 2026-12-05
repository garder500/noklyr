//! Harnais des tests d'intégration : un vrai serveur sur un port éphémère,
//! un vrai client HTTP et de vrais WebSockets (aucune sortie réseau).

use std::net::SocketAddr;
use std::time::Duration;

use futures_util::{SinkExt, StreamExt};
use noklyr_relay::config::Config;
use noklyr_relay::rooms::Relay;
use noklyr_relay::routes;
use serde_json::{Value, json};
use tokio::net::TcpStream;
use tokio_tungstenite::tungstenite::Message;
use tokio_tungstenite::{MaybeTlsStream, WebSocketStream};

pub type Ws = WebSocketStream<MaybeTlsStream<TcpStream>>;

pub struct TestServer {
    pub base: String,
    task: tokio::task::JoinHandle<()>,
}

impl Drop for TestServer {
    fn drop(&mut self) {
        self.task.abort();
    }
}

impl TestServer {
    pub async fn start() -> Self {
        let config = Config {
            public_base_url: "https://relay.test".to_string(),
            ..Config::default()
        };
        let app = routes::router(Relay::new(config));
        let listener = tokio::net::TcpListener::bind(("127.0.0.1", 0))
            .await
            .expect("bind port éphémère");
        let address = listener.local_addr().expect("adresse locale");
        let task = tokio::spawn(async move {
            let service = app.into_make_service_with_connect_info::<SocketAddr>();
            let _ = axum::serve(listener, service).await;
        });
        Self { base: format!("http://{address}"), task }
    }
}

pub fn http() -> reqwest::Client {
    reqwest::Client::builder()
        .timeout(Duration::from_secs(5))
        .build()
        .expect("client HTTP")
}

/// Crée une salle et renvoie le corps JSON (`roomId`, jetons, `joinUrl`).
pub async fn create_room(base: &str) -> Value {
    let response = http()
        .post(format!("{base}/v1/rooms"))
        .json(&json!({ "hostName": "Jeremy", "gameId": "chess" }))
        .send()
        .await
        .expect("POST /v1/rooms");
    assert_eq!(response.status(), 201, "création de salle");
    response.json().await.expect("corps JSON de création")
}

pub async fn connect(base: &str, path: &str) -> Ws {
    let url = format!(
        "ws://{}/{}",
        base.trim_start_matches("http://"),
        path.trim_start_matches('/')
    );
    let (socket, response) = tokio_tungstenite::connect_async(url).await.expect("upgrade ws");
    assert_eq!(response.status().as_u16(), 101);
    socket
}

pub async fn join_guest(base: &str, room: &str, token: &str, name: &str) -> (Ws, String) {
    let mut socket = connect(base, &format!("/v1/rooms/{room}/ws?t={token}")).await;
    send_json(&mut socket, json!({ "t": "hello", "name": name, "game": "chess" })).await;
    let welcome = recv_json(&mut socket).await;
    assert_eq!(welcome["t"], "welcome");
    let id = welcome["id"].as_str().expect("id d'invité").to_string();
    (socket, id)
}

pub async fn send_json(socket: &mut Ws, value: Value) {
    send_text(socket, &value.to_string()).await;
}

pub async fn send_text(socket: &mut Ws, text: &str) {
    socket
        .send(Message::Text(text.to_string().into()))
        .await
        .expect("envoi ws");
}

pub async fn recv_json(socket: &mut Ws) -> Value {
    loop {
        let message = tokio::time::timeout(Duration::from_secs(3), socket.next())
            .await
            .expect("délai d'attente d'une trame")
            .expect("flux ws terminé")
            .expect("erreur ws");
        match message {
            Message::Text(text) => return serde_json::from_str(&text).expect("trame JSON"),
            Message::Ping(_) | Message::Pong(_) => continue,
            other => panic!("trame inattendue : {other:?}"),
        }
    }
}

/// Vérifie qu'aucune trame applicative n'arrive pendant 300 ms.
pub async fn expect_silence(socket: &mut Ws) {
    let deadline = tokio::time::Instant::now() + Duration::from_millis(300);
    loop {
        match tokio::time::timeout_at(deadline, socket.next()).await {
            Err(_) => return,
            Ok(Some(Ok(Message::Ping(_) | Message::Pong(_)))) => continue,
            Ok(other) => panic!("trame inattendue : {other:?}"),
        }
    }
}

/// Lit jusqu'au Close et renvoie `(code, raison)`.
pub async fn recv_close(socket: &mut Ws) -> Option<(u16, String)> {
    loop {
        let message = tokio::time::timeout(Duration::from_secs(3), socket.next())
            .await
            .ok()??;
        if let Message::Close(frame) = message.ok()? {
            return frame.map(|frame| (u16::from(frame.code), frame.reason.to_string()));
        }
    }
}
