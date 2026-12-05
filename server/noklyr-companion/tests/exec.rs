//! Tests de `POST /v1/projects/{id}/exec` : argv direct, allow-list,
//! délai, plafond de sortie.

mod common;

use common::{Env, TestServer};

const MAX_STREAM: usize = 128 * 1024;

fn body(argv: &[&str], timeout_ms: Option<u64>) -> String {
    let argv: Vec<String> = argv.iter().map(|item| format!("\"{item}\"")).collect();
    match timeout_ms {
        Some(timeout) => format!(
            "{{\"argv\":[{}],\"timeout_ms\":{timeout}}}",
            argv.join(",")
        ),
        None => format!("{{\"argv\":[{}]}}", argv.join(",")),
    }
}

#[tokio::test]
async fn exec_refuse_si_desactive() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(1);

    let response = server
        .post(&format!("/v1/projects/{id}/exec"), &body(&["echo", "x"], None))
        .await;
    assert_eq!(response.status, 403);
    assert_eq!(response.error_code(), "forbidden");
    assert_eq!(response.error_message(), "exécution désactivée pour ce projet");
}

#[tokio::test]
async fn exec_refuse_un_binaire_hors_allow_list() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(0);

    let response = server
        .post(&format!("/v1/projects/{id}/exec"), &body(&["git", "status"], None))
        .await;
    assert_eq!(response.status, 400);
    assert_eq!(response.error_code(), "binary_not_allowed");
    assert!(response.error_message().contains("git"));

    // Un chemin absolu ne contourne pas l'allow-list (correspondance exacte).
    let absolu = server
        .post(&format!("/v1/projects/{id}/exec"), &body(&["/bin/ls"], None))
        .await;
    assert_eq!(absolu.status, 400);
    assert_eq!(absolu.error_code(), "binary_not_allowed");
}

#[tokio::test]
async fn exec_argv_direct_sans_shell() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(0);

    // Les métacaractères restent des arguments : aucun shell n'interprète.
    let response = server
        .post(
            &format!("/v1/projects/{id}/exec"),
            &body(&["echo", "a; rm -rf /", "$HOME", "|"], None),
        )
        .await;
    assert_eq!(response.status, 200);
    let result = response.json();
    assert_eq!(result["code"], 0);
    assert_eq!(result["stdout"], "a; rm -rf / $HOME |\n");
    assert_eq!(result["stderr"], "");
    assert_eq!(result["truncated"], false);
    assert_eq!(result["timed_out"], false);
}

#[tokio::test]
async fn exec_travaille_dans_la_racine_du_projet() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(0);

    let response = server
        .post(&format!("/v1/projects/{id}/exec"), &body(&["ls"], None))
        .await;
    assert_eq!(response.status, 200);
    let result = response.json();
    assert_eq!(result["code"], 0);
    let stdout = result["stdout"].as_str().unwrap();
    assert!(stdout.contains("README.md"), "stdout={stdout}");
    assert!(stdout.contains("src"));
    assert!(stdout.lines().count() <= 10);

    // Le code de sortie non nul est transmis tel quel.
    let sortie = server
        .post(&format!("/v1/projects/{id}/exec"), &body(&["ls", "absent-xyz"], None))
        .await;
    assert_eq!(sortie.json()["code"], 2);
    assert!(!sortie.json()["stderr"].as_str().unwrap().is_empty());
}

#[tokio::test]
async fn exec_plafonne_la_sortie_a_128_kio() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(0);

    let response = server
        .post(&format!("/v1/projects/{id}/exec"), &body(&["cat", "gros.txt"], None))
        .await;
    assert_eq!(response.status, 200);
    let result = response.json();
    assert_eq!(result["code"], 0);
    assert_eq!(result["truncated"], true);
    assert_eq!(result["stdout"].as_str().unwrap().len(), MAX_STREAM);
}

#[tokio::test]
async fn exec_depasse_le_delai() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(0);

    let response = server
        .post(
            &format!("/v1/projects/{id}/exec"),
            &body(&["sleep", "5"], Some(200)),
        )
        .await;
    assert_eq!(response.status, 200);
    let result = response.json();
    assert_eq!(result["code"], -1);
    assert_eq!(result["timed_out"], true);
}

#[tokio::test]
async fn exec_parametres_invalides() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(0);

    for timeout in [0u64, 99, 120_001, 9_999_999] {
        let response = server
            .post(
                &format!("/v1/projects/{id}/exec"),
                &body(&["echo", "x"], Some(timeout)),
            )
            .await;
        assert_eq!(response.status, 400, "timeout={timeout}");
        assert_eq!(response.error_code(), "bad_request");
    }

    let vide = server
        .post(&format!("/v1/projects/{id}/exec"), r#"{"argv":[]}"#)
        .await;
    assert_eq!(vide.status, 400);
    assert_eq!(vide.error_code(), "bad_request");

    let sans_argv = server
        .post(&format!("/v1/projects/{id}/exec"), "{}")
        .await;
    assert_eq!(sans_argv.status, 400);

    let inconnu = server
        .post("/v1/projects/zzzzzzzz/exec", &body(&["echo"], None))
        .await;
    assert_eq!(inconnu.status, 404);
}

#[tokio::test]
async fn exec_binaire_autorise_mais_absent() {
    let env = Env::new();
    let mut config = env.config.clone();
    config.projects[0].allow.push("commande-inexistante-xyz".into());
    let server = TestServer::start(config).await;
    let id = env.project_id(0);

    let response = server
        .post(
            &format!("/v1/projects/{id}/exec"),
            &body(&["commande-inexistante-xyz"], None),
        )
        .await;
    assert_eq!(response.status, 400);
    assert_eq!(response.error_code(), "bad_request");
    assert!(response.error_message().contains("introuvable"));
}
