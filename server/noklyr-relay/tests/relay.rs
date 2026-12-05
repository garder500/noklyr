//! Tests d'intégration du relais : vraies sockets, vrai protocole.

mod common;

use common::{
    TestServer, connect, create_room, expect_silence, http, join_guest, recv_close, recv_json,
    send_json,
};
use serde_json::{Value, json};

const ROOM_ALPHABET: &[u8] = b"ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const CSP: &str = "default-src 'none'; script-src 'unsafe-inline'; \
     style-src 'unsafe-inline'; img-src data: blob:; media-src data: blob:; \
     font-src data:; connect-src 'self' ws: wss:";

fn text(value: &Value, key: &str) -> String {
    value[key].as_str().unwrap_or_else(|| panic!("{key} absent : {value}")).to_string()
}

/// (a) créer → publier → servir, et 403 sans le bon jeton.
#[tokio::test]
async fn page_cycle_and_token_guard() {
    let server = TestServer::start().await;
    let client = http();

    let health: Value = client
        .get(format!("{}/health", server.base))
        .send()
        .await
        .expect("GET /health")
        .json()
        .await
        .expect("json health");
    assert_eq!(health["ok"], true);
    assert_eq!(health["version"], env!("CARGO_PKG_VERSION"));
    assert_eq!(health["maxPageBytes"], 2 * 1024 * 1024);

    let created = create_room(&server.base).await;
    let room = text(&created, "roomId");
    let host_token = text(&created, "hostToken");
    let guest_token = text(&created, "guestToken");

    assert_eq!(room.len(), 6);
    assert!(room.bytes().all(|byte| ROOM_ALPHABET.contains(&byte)), "salle : {room}");
    assert_eq!(host_token.len(), 32);
    assert!(host_token.bytes().all(|byte| byte.is_ascii_hexdigit() && !byte.is_ascii_uppercase()));
    assert_eq!(guest_token.len(), 16);
    assert_eq!(
        created["joinUrl"],
        json!(format!("https://relay.test/r/{room}?t={guest_token}"))
    );

    // Un proxy fournit le schéma et l'hôte publics : ils gagnent sur la config.
    let proxied: Value = client
        .post(format!("{}/v1/rooms", server.base))
        .header("x-forwarded-proto", "https")
        .header("x-forwarded-host", "relais.example.org")
        .json(&json!({ "hostName": "Jeremy", "gameId": "chess" }))
        .send()
        .await
        .expect("création via proxy")
        .json()
        .await
        .expect("json proxy");
    assert_eq!(
        proxied["joinUrl"],
        json!(format!(
            "https://relais.example.org/r/{}?t={}",
            text(&proxied, "roomId"),
            text(&proxied, "guestToken")
        ))
    );

    // Rien n'est publié : la page répond 503, mais seulement avec le bon jeton.
    let not_ready = client
        .get(format!("{}/r/{room}?t={guest_token}", server.base))
        .send()
        .await
        .expect("GET page");
    assert_eq!(not_ready.status(), 503);
    let body: Value = not_ready.json().await.expect("json 503");
    assert_eq!(body["error"]["code"], "room_not_ready");

    let html = "<!doctype html><title>jeu</title><script>window.ok=1</script>";
    let published = client
        .put(format!("{}/v1/rooms/{room}/page", server.base))
        .bearer_auth(&host_token)
        .header("content-type", "text/html; charset=utf-8")
        .body(html)
        .send()
        .await
        .expect("PUT page");
    assert_eq!(published.status(), 204);

    // Sans jeton, avec un mauvais jeton : jamais la page.
    for url in [
        format!("{}/r/{room}", server.base),
        format!("{}/r/{room}?t=0000000000000000", server.base),
    ] {
        let denied = client.get(url).send().await.expect("GET refusée");
        assert_eq!(denied.status(), 403);
        let body: Value = denied.json().await.expect("json 403");
        assert_eq!(body["error"]["code"], "room_forbidden");
    }

    let served = client
        .get(format!("{}/r/{room}?t={guest_token}", server.base))
        .send()
        .await
        .expect("GET page autorisée");
    assert_eq!(served.status(), 200);
    for (name, expected) in [
        ("content-type", "text/html; charset=utf-8"),
        ("cache-control", "no-store"),
        ("x-frame-options", "DENY"),
        ("referrer-policy", "no-referrer"),
        ("content-security-policy", CSP),
    ] {
        assert_eq!(
            served.headers()[name].to_str().expect("en-tête"),
            expected,
            "en-tête {name}"
        );
    }
    assert_eq!(served.text().await.expect("corps"), html);

    // Mauvais jeton d'hôte et salle inconnue.
    let wrong_host = client
        .put(format!("{}/v1/rooms/{room}/page", server.base))
        .bearer_auth("f".repeat(32))
        .header("content-type", "text/html")
        .body("<p>x</p>")
        .send()
        .await
        .expect("PUT mauvais jeton");
    assert_eq!(wrong_host.status(), 403);
    let unknown = client
        .get(format!("{}/r/ZZZZZZ?t={guest_token}", server.base))
        .send()
        .await
        .expect("GET salle inconnue");
    assert_eq!(unknown.status(), 404);
    let body: Value = unknown.json().await.expect("json 404");
    assert_eq!(body["error"]["code"], "room_not_found");
    let unknown_put = client
        .put(format!("{}/v1/rooms/ZZZZZZ/page", server.base))
        .bearer_auth(&host_token)
        .header("content-type", "text/html")
        .body("<p>x</p>")
        .send()
        .await
        .expect("PUT salle inconnue");
    assert_eq!(unknown_put.status(), 404);
}

/// (b) relais hôte ↔ 2 invités, `from` réécrit par le serveur.
#[tokio::test]
async fn relays_messages_between_host_and_two_guests() {
    let server = TestServer::start().await;
    let created = create_room(&server.base).await;
    let room = text(&created, "roomId");
    let host_token = text(&created, "hostToken");
    let guest_token = text(&created, "guestToken");

    let mut host = connect(
        &server.base,
        &format!("/v1/rooms/{room}/ws?ht={host_token}"),
    )
    .await;
    let welcome = recv_json(&mut host).await;
    assert_eq!(welcome["t"], "welcome");
    assert_eq!(welcome["id"], "host");
    assert_eq!(
        recv_json(&mut host).await["players"],
        json!([{ "id": "host", "name": "Jeremy", "host": true }])
    );

    let (mut g1, id1) = join_guest(&server.base, &room, &guest_token, "Bob").await;
    assert_eq!(id1, "g1");
    let with_bob = json!([
        { "id": "host", "name": "Jeremy", "host": true },
        { "id": "g1", "name": "Bob" },
    ]);
    assert_eq!(recv_json(&mut g1).await["players"], with_bob);
    assert_eq!(recv_json(&mut host).await["players"], with_bob);

    let (mut g2, id2) = join_guest(&server.base, &room, &guest_token, "Alice").await;
    assert_eq!(id2, "g2");
    let roster = json!([
        { "id": "host", "name": "Jeremy", "host": true },
        { "id": "g1", "name": "Bob" },
        { "id": "g2", "name": "Alice" },
    ]);
    assert_eq!(recv_json(&mut g2).await["players"], roster);
    assert_eq!(recv_json(&mut g1).await["players"], roster);
    assert_eq!(recv_json(&mut host).await["players"], roster);

    // L'invité tente d'usurper `from: host` : le serveur réécrit en `g1`.
    send_json(
        &mut g1,
        json!({ "t": "msg", "from": "host", "payload": { "move": "e4" } }),
    )
    .await;
    let relayed = recv_json(&mut host).await;
    assert_eq!(relayed["t"], "msg");
    assert_eq!(relayed["from"], "g1", "from réécrit côté hôte");
    assert_eq!(relayed["payload"]["move"], "e4");
    assert_eq!(recv_json(&mut g2).await["from"], "g1");
    expect_silence(&mut g1).await;

    // L'hôte diffuse : `from` vaut toujours `host`.
    send_json(&mut host, json!({ "t": "msg", "payload": { "turn": "black" } })).await;
    let to_g1 = recv_json(&mut g1).await;
    assert_eq!(to_g1["from"], "host");
    assert_eq!(to_g1["payload"]["turn"], "black");
    assert_eq!(recv_json(&mut g2).await["from"], "host");
    expect_silence(&mut host).await;
}

/// (c) `to` ciblé : seul le destinataire reçoit.
#[tokio::test]
async fn targeted_messages_reach_only_their_recipient() {
    let server = TestServer::start().await;
    let created = create_room(&server.base).await;
    let room = text(&created, "roomId");
    let host_token = text(&created, "hostToken");
    let guest_token = text(&created, "guestToken");

    let mut host = connect(
        &server.base,
        &format!("/v1/rooms/{room}/ws?ht={host_token}"),
    )
    .await;
    recv_json(&mut host).await;
    recv_json(&mut host).await;

    let (mut g1, _) = join_guest(&server.base, &room, &guest_token, "Bob").await;
    recv_json(&mut g1).await;
    recv_json(&mut host).await;
    let (mut g2, _) = join_guest(&server.base, &room, &guest_token, "Alice").await;
    recv_json(&mut g2).await;
    recv_json(&mut g1).await;
    recv_json(&mut host).await;

    // Invité → invité : l'hôte ne voit rien.
    send_json(
        &mut g1,
        json!({ "t": "msg", "from": "g1", "payload": { "secret": 42 }, "to": "g2" }),
    )
    .await;
    let targeted = recv_json(&mut g2).await;
    assert_eq!(targeted["from"], "g1");
    assert_eq!(targeted["payload"]["secret"], 42);
    expect_silence(&mut g1).await;
    expect_silence(&mut host).await;

    // Hôte → un seul invité : l'autre ne voit rien.
    send_json(
        &mut host,
        json!({ "t": "msg", "payload": { "card": "as" }, "to": "g2" }),
    )
    .await;
    let to_g2 = recv_json(&mut g2).await;
    assert_eq!(to_g2["from"], "host");
    assert_eq!(to_g2["payload"]["card"], "as");
    expect_silence(&mut g1).await;
}

/// (d) mauvais jeton WebSocket → close 1008 `peer_refused`.
#[tokio::test]
async fn bad_ws_token_closes_1008() {
    let server = TestServer::start().await;
    let created = create_room(&server.base).await;
    let room = text(&created, "roomId");

    for path in [
        format!("/v1/rooms/{room}/ws?t=deadbeefdeadbeef"),
        format!("/v1/rooms/{room}/ws?ht=00000000000000000000000000000000"),
        format!("/v1/rooms/{room}/ws"),
        "/v1/rooms/ZZZZZZ/ws?t=0000000000000000".to_string(),
    ] {
        let mut socket = connect(&server.base, &path).await;
        let (code, reason) = recv_close(&mut socket).await.expect("fermeture attendue");
        assert_eq!(code, 1008, "chemin {path}");
        assert_eq!(reason, "peer_refused", "chemin {path}");
    }
}

/// (e) 512 Kio acceptés, 513 Kio refusés en 413.
#[tokio::test]
async fn page_size_limit_is_enforced() {
    let server = TestServer::start().await;
    let created = create_room(&server.base).await;
    let room = text(&created, "roomId");
    let host_token = text(&created, "hostToken");
    let client = http();

    let at_limit = "x".repeat(2 * 1024 * 1024);
    let accepted = client
        .put(format!("{}/v1/rooms/{room}/page", server.base))
        .bearer_auth(&host_token)
        .header("content-type", "text/html; charset=utf-8")
        .body(at_limit)
        .send()
        .await
        .expect("PUT 2 Mio");
    assert_eq!(accepted.status(), 204);

    let over_limit = "y".repeat(2 * 1024 * 1024 + 1024);
    let refused = client
        .put(format!("{}/v1/rooms/{room}/page", server.base))
        .bearer_auth(&host_token)
        .header("content-type", "text/html; charset=utf-8")
        .body(over_limit)
        .send()
        .await
        .expect("PUT 2 Mio + 1 Kio");
    assert_eq!(refused.status(), 413);
    let body: Value = refused.json().await.expect("json 413");
    assert_eq!(body["error"]["code"], "page_too_large");
}

/// (f) départ de l'hôte → `bye host_left` puis fermeture des invités.
#[tokio::test]
async fn host_disconnect_sends_bye_host_left() {
    let server = TestServer::start().await;
    let created = create_room(&server.base).await;
    let room = text(&created, "roomId");
    let host_token = text(&created, "hostToken");
    let guest_token = text(&created, "guestToken");

    let mut host = connect(
        &server.base,
        &format!("/v1/rooms/{room}/ws?ht={host_token}"),
    )
    .await;
    recv_json(&mut host).await;
    recv_json(&mut host).await;

    let (mut guest, _) = join_guest(&server.base, &room, &guest_token, "Bob").await;
    recv_json(&mut guest).await;
    recv_json(&mut host).await;

    host.close(None).await.expect("fermeture de l'hôte");
    let bye = recv_json(&mut guest).await;
    assert_eq!(bye["t"], "bye");
    assert_eq!(bye["reason"], "host_left");
    let (code, reason) = recv_close(&mut guest).await.expect("fermeture de l'invité");
    assert_eq!(code, 1000);
    assert_eq!(reason, "host_left");
}

/// Une trame au-delà de 64 Kio ferme la connexion en 1009.
#[tokio::test]
async fn oversized_frame_closes_1009() {
    let server = TestServer::start().await;
    let created = create_room(&server.base).await;
    let room = text(&created, "roomId");
    let guest_token = text(&created, "guestToken");
    let mut host = connect(
        &server.base,
        &format!("/v1/rooms/{room}/ws?ht={}", text(&created, "hostToken")),
    )
    .await;
    recv_json(&mut host).await;
    recv_json(&mut host).await;

    let (mut guest, _) = join_guest(&server.base, &room, &guest_token, "Bob").await;
    recv_json(&mut guest).await;

    let big = json!({ "t": "msg", "payload": { "blob": "z".repeat(65 * 1024) } }).to_string();
    common::send_text(&mut guest, &big).await;
    let (code, _) = recv_close(&mut guest).await.expect("fermeture 1009");
    assert_eq!(code, 1009);
}

/// Une trame JSON illisible est ignorée, la connexion reste utilisable.
#[tokio::test]
async fn malformed_json_is_ignored() {
    let server = TestServer::start().await;
    let created = create_room(&server.base).await;
    let room = text(&created, "roomId");
    let guest_token = text(&created, "guestToken");
    let mut host = connect(
        &server.base,
        &format!("/v1/rooms/{room}/ws?ht={}", text(&created, "hostToken")),
    )
    .await;
    recv_json(&mut host).await;
    recv_json(&mut host).await;

    let (mut guest, _) = join_guest(&server.base, &room, &guest_token, "Bob").await;
    recv_json(&mut guest).await;
    recv_json(&mut host).await;

    common::send_text(&mut guest, "{pas du json").await;
    send_json(&mut guest, json!({ "t": "msg", "payload": { "ok": true } })).await;
    let relayed = recv_json(&mut host).await;
    assert_eq!(relayed["payload"]["ok"], true);
}

/// La 6e création de la minute depuis la même IP est refusée en 429.
#[tokio::test]
async fn creation_rate_limit_is_per_ip() {
    let server = TestServer::start().await;
    for _ in 0..5 {
        create_room(&server.base).await;
    }
    let refused = http()
        .post(format!("{}/v1/rooms", server.base))
        .json(&json!({ "hostName": "Jeremy", "gameId": "chess" }))
        .send()
        .await
        .expect("6e création");
    assert_eq!(refused.status(), 429);
    let body: Value = refused.json().await.expect("json 429");
    assert_eq!(body["error"]["code"], "rate_limited");
}

/// Les pseudos d'invités sont rendus uniques sans tenir compte de la casse
/// (y compris contre celui de l'hôte) et `rename` diffuse le nouveau pseudo.
#[tokio::test]
async fn unique_guest_names_and_rename() {
    async fn join_with_welcome(
        base: &str,
        room: &str,
        token: &str,
        name: &str,
    ) -> (tokio_tungstenite::WebSocketStream<tokio_tungstenite::MaybeTlsStream<tokio::net::TcpStream>>, Value) {
        let mut socket = connect(base, &format!("/v1/rooms/{room}/ws?t={token}")).await;
        send_json(&mut socket, json!({ "t": "hello", "name": name, "game": "pong" })).await;
        let welcome = recv_json(&mut socket).await;
        (socket, welcome)
    }

    let server = TestServer::start().await;
    let created: Value = http()
        .post(format!("{}/v1/rooms", server.base))
        .json(&json!({ "hostName": "Jeremy", "gameId": "pong" }))
        .send()
        .await
        .expect("création")
        .json()
        .await
        .expect("json");
    let room = text(&created, "roomId");
    let host_token = text(&created, "hostToken");
    let guest_token = text(&created, "guestToken");

    let mut host = connect(
        &server.base,
        &format!("/v1/rooms/{room}/ws?ht={host_token}"),
    )
    .await;
    let welcome_host = recv_json(&mut host).await;
    assert_eq!(welcome_host["id"], "host");
    assert_eq!(welcome_host["name"], "Jeremy");
    recv_json(&mut host).await;

    let (mut g1, w1) = join_with_welcome(&server.base, &room, &guest_token, "Alex").await;
    assert_eq!(w1["name"], "Alex");
    recv_json(&mut g1).await;
    recv_json(&mut host).await;

    let (mut g2, w2) = join_with_welcome(&server.base, &room, &guest_token, "alex").await;
    assert_eq!(w2["name"], "alex 2");
    recv_json(&mut g2).await;
    recv_json(&mut g1).await;
    recv_json(&mut host).await;

    let (mut g3, w3) = join_with_welcome(&server.base, &room, &guest_token, "jeremy").await;
    assert_eq!(w3["name"], "jeremy 2");
    recv_json(&mut g3).await;
    recv_json(&mut g2).await;
    recv_json(&mut g1).await;
    let roster_all = recv_json(&mut host).await;
    let names: Vec<&str> = roster_all["players"]
        .as_array()
        .unwrap()
        .iter()
        .map(|p| p["name"].as_str().unwrap())
        .collect();
    assert_eq!(names, vec!["Jeremy", "Alex", "alex 2", "jeremy 2"]);

    // Tentative de renommage vers un pseudo déjà pris puis vers un libre.
    send_json(&mut g2, json!({ "t": "rename", "name": "Alex" })).await;
    let renamed_dup = recv_json(&mut g2).await;
    assert_eq!(renamed_dup["t"], "renamed");
    assert_eq!(renamed_dup["name"], "Alex 2");
    recv_json(&mut g2).await;
    recv_json(&mut g1).await;
    recv_json(&mut g3).await;
    recv_json(&mut host).await;

    send_json(&mut g2, json!({ "t": "rename", "name": "  Sam  " })).await;
    let renamed_ok = recv_json(&mut g2).await;
    assert_eq!(renamed_ok["t"], "renamed");
    assert_eq!(renamed_ok["name"], "Sam");
    let host_after = recv_json(&mut host).await;
    assert!(
        host_after["players"]
            .as_array()
            .unwrap()
            .iter()
            .any(|p| p["name"] == "Sam")
    );
}

/// Un navigateur (`Accept: text/html`) reçoit des pages HTML propres sur `/`,
/// une salle absente, un mauvais jeton, une salle 503 ou une route 404.
#[tokio::test]
async fn browser_accept_html_gets_clean_status_pages() {
    let server = TestServer::start().await;
    let client = http();

    let landing = client
        .get(format!("{}/", server.base))
        .header("accept", "text/html,application/xhtml+xml")
        .send()
        .await
        .expect("GET / html");
    assert_eq!(landing.status(), 200);
    assert!(
        landing.headers().get("content-type").unwrap().to_str().unwrap().contains("text/html")
    );
    let landing_body = landing.text().await.unwrap();
    assert!(landing_body.contains("Relais public Noklyr"));
    assert!(landing_body.contains(env!("CARGO_PKG_VERSION")));

    let missing_html = client
        .get(format!("{}/r/NOPE99?t=0123456789abcdef", server.base))
        .header("accept", "text/html")
        .send()
        .await
        .expect("GET missing html");
    assert_eq!(missing_html.status(), 404);
    let missing_body = missing_html.text().await.unwrap();
    assert!(missing_body.contains("n&#39;existe plus") || missing_body.contains("introuvable"));

    // Client API sans Accept: text/html garde le JSON d'erreur existant.
    let missing_json = client
        .get(format!("{}/r/NOPE99?t=0123456789abcdef", server.base))
        .send()
        .await
        .expect("GET missing json");
    assert_eq!(missing_json.status(), 404);
    let json_err: Value = missing_json.json().await.unwrap();
    assert_eq!(json_err["error"]["code"], "room_not_found");

    let created = create_room(&server.base).await;
    let room = text(&created, "roomId");
    let guest_token = text(&created, "guestToken");
    let not_ready_html = client
        .get(format!("{}/r/{room}?t={guest_token}", server.base))
        .header("accept", "text/html")
        .send()
        .await
        .expect("GET 503 html");
    assert_eq!(not_ready_html.status(), 503);
    assert!(not_ready_html.text().await.unwrap().contains("refresh"));

    let bad_token_html = client
        .get(format!("{}/r/{room}?t=deadbeef", server.base))
        .header("accept", "text/html")
        .send()
        .await
        .expect("GET 403 html");
    assert_eq!(bad_token_html.status(), 403);
}
