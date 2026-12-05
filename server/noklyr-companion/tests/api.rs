//! Tests du protocole : `/health`, authentification, `/v1/projects`, arbre.

mod common;

use common::{enc, Env, TestServer, TOKEN};
use serde_json::Value;

#[tokio::test]
async fn health_repond_sans_jeton_sans_chemin_ni_token() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;

    let response = server.get_anon("/health").await;
    assert_eq!(response.status, 200);
    assert!(response.content_type.starts_with("application/json"));

    let body = response.json();
    assert_eq!(body["name"], "noklyr-companion");
    assert_eq!(body["version"], env!("CARGO_PKG_VERSION"));
    assert_eq!(body["protocol"], 1);
    assert_eq!(body["os"], std::env::consts::OS);
    assert_eq!(body["arch"], std::env::consts::ARCH);
    assert_eq!(body["hostname"], "test-pc");
    assert_eq!(body["projects"], 2);

    // Aucun chemin, aucun jeton.
    assert!(!response.body.contains(TOKEN));
    assert!(!response.body.contains(&*env.root.to_string_lossy()));
    assert!(!response.body.contains("travail"));
}

#[tokio::test]
async fn v1_exige_un_bearer_valide() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;

    let anonymous = server.get_anon("/v1/projects").await;
    assert_eq!(anonymous.status, 401);
    assert_eq!(anonymous.error_code(), "unauthorized");
    assert!(anonymous.content_type.starts_with("application/json"));

    let wrong = common::request(server.port, "GET", "/v1/projects", Some("ffff"), None).await;
    assert_eq!(wrong.status, 401);

    let vide = common::request(server.port, "GET", "/v1/projects", Some(""), None).await;
    assert_eq!(vide.status, 401, "jeton vide refusé");

    let good = server.get("/v1/projects").await;
    assert_eq!(good.status, 200);
}

#[tokio::test]
async fn projets_exposes_avec_id_stable() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;

    let response = server.get("/v1/projects").await;
    assert_eq!(response.status, 200);
    let body = response.json();
    let projects = body["projects"].as_array().expect("projects doit être un tableau");
    assert_eq!(projects.len(), 2);

    let first = &projects[0];
    assert_eq!(first["id"], env.project_id(0));
    assert_eq!(first["id"].as_str().unwrap().len(), 8);
    assert_eq!(first["name"], "projet");
    assert_eq!(first["read"], true);
    assert_eq!(first["write"], false);
    assert_eq!(first["exec"], true);
    // La liste des binaires autorisés ne sort pas de la machine.
    assert!(first.get("allow").is_none());

    let second = &projects[1];
    assert_eq!(second["id"], env.project_id(1));
    assert_eq!(second["name"], "travail");
    assert_eq!(second["write"], true);
    assert_eq!(second["exec"], false);
    assert_ne!(first["id"], second["id"]);
}

#[tokio::test]
async fn arbre_profondeur_tri_et_masquage() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(0);

    let depth1 = server
        .get(&format!("/v1/projects/{id}/tree?path=.&depth=1"))
        .await;
    assert_eq!(depth1.status, 200);
    let body = depth1.json();
    assert_eq!(body["path"], ".");
    let names: Vec<String> = body["entries"]
        .as_array()
        .unwrap()
        .iter()
        .map(|entry| entry["name"].as_str().unwrap().to_string())
        .collect();
    assert_eq!(
        names,
        vec!["apps", "src", "accents.txt", "binaire.dat", "gros.txt", "README.md", "zzz.txt"]
    );

    let kinds: Vec<String> = body["entries"]
        .as_array()
        .unwrap()
        .iter()
        .map(|entry| entry["kind"].as_str().unwrap().to_string())
        .collect();
    assert_eq!(kinds[0], "dir");
    assert_eq!(kinds[2], "file");

    let readme = body["entries"]
        .as_array()
        .unwrap()
        .iter()
        .find(|entry| entry["name"] == "README.md")
        .unwrap();
    assert_eq!(readme["size"], 8);
    let modified = readme["modified"].as_str().unwrap();
    assert!(modified.ends_with('Z') && modified.len() == 20, "modified={modified}");

    let depth2 = server.get(&format!("/v1/projects/{id}/tree?depth=2")).await;
    let names: Vec<String> = depth2.json()["entries"]
        .as_array()
        .unwrap()
        .iter()
        .map(|entry| entry["name"].as_str().unwrap().to_string())
        .collect();
    assert_eq!(
        names,
        vec![
            "apps",
            "apps/README.md",
            "src",
            "src/main.rs",
            "accents.txt",
            "binaire.dat",
            "gros.txt",
            "README.md",
            "zzz.txt",
        ]
    );

    let hidden = server.get(&format!("/v1/projects/{id}/tree?hidden=1")).await;
    let names: Vec<String> = hidden.json()["entries"]
        .as_array()
        .unwrap()
        .iter()
        .map(|entry| entry["name"].as_str().unwrap().to_string())
        .collect();
    assert!(names.contains(&".git".to_string()));
    assert!(names.contains(&"node_modules".to_string()));
    assert!(names.contains(&"target".to_string()));
    // Le lien symbolique qui sort du projet n'apparaît jamais.
    assert!(!names.contains(&"evasion".to_string()));
}

#[tokio::test]
async fn arbre_parametres_invalides() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(0);

    for query in ["depth=0", "depth=4", "depth=999"] {
        let response = server.get(&format!("/v1/projects/{id}/tree?{query}")).await;
        assert_eq!(response.status, 400, "query={query}");
        assert_eq!(response.error_code(), "bad_request");
    }

    let bad_type = server.get(&format!("/v1/projects/{id}/tree?depth=abc")).await;
    assert_eq!(bad_type.status, 400);
    assert_eq!(bad_type.error_code(), "bad_request");

    let traversal = server
        .get(&format!("/v1/projects/{id}/tree?path=..%2F..%2Fetc"))
        .await;
    assert_eq!(traversal.status, 400);

    let inconnu = server.get("/v1/projects/deadbeef/tree").await;
    assert_eq!(inconnu.status, 404);
    assert_eq!(inconnu.error_code(), "not_found");

    let fichier = server
        .get(&format!("/v1/projects/{id}/tree?path={}", enc("README.md")))
        .await;
    assert_eq!(fichier.status, 400);
}

#[tokio::test]
async fn routes_inconnues_et_methodes_refusees_en_json() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;

    let inconnue = server.get("/v1/inexistant").await;
    assert_eq!(inconnue.status, 404);
    assert_eq!(inconnue.error_code(), "not_found");
    assert!(inconnue.content_type.starts_with("application/json"));
    assert!(!inconnue.body.contains("<html"));

    let methode = server.post("/health", "{}").await;
    assert_eq!(methode.status, 405);
    assert_eq!(methode.error_code(), "method_not_allowed");
    assert!(methode.content_type.starts_with("application/json"));

    let bad_body = server
        .post("/v1/projects/deadbeef/exec", "{pas du json")
        .await;
    assert_eq!(bad_body.status, 400);
    assert_eq!(bad_body.error_code(), "bad_request");
}

#[tokio::test]
async fn jeton_invalide_dans_le_fichier_regenere() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("companion.token");
    std::fs::write(&path, "trop court\n").unwrap();
    let token = noklyr_companion::token::load_or_create(&path).unwrap();
    assert_eq!(token.len(), 32);
    assert!(token.bytes().all(|b| b.is_ascii_hexdigit()));
    assert_eq!(noklyr_companion::token::load(&path), Some(token.clone()));
    assert_ne!(noklyr_companion::token::load(&path), Some("trop court".into()));

    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let mode = std::fs::metadata(&path).unwrap().permissions().mode() & 0o777;
        assert_eq!(mode, 0o600, "le jeton doit être en 0600");
    }
}

#[tokio::test]
async fn comparaison_de_jeton_est_stricte() {
    assert!(noklyr_companion::token::constant_time_eq(TOKEN, TOKEN));
    assert!(!noklyr_companion::token::constant_time_eq(TOKEN, "autre"));
    assert!(!noklyr_companion::token::constant_time_eq("", TOKEN));
    let mut altered = TOKEN.to_string();
    altered.pop();
    altered.push('0');
    assert!(!noklyr_companion::token::constant_time_eq(&altered, TOKEN));
}

#[tokio::test]
async fn health_ne_divulgue_rien_meme_avec_projets_absents() {
    let env = Env::new();
    let mut config = env.config.clone();
    config.projects[0].path = "/chemin/qui/n/existe/pas".into();
    let server = TestServer::start(config).await;
    let body: Value = server.get_anon("/health").await.json();
    assert_eq!(body["projects"], 1);
}
