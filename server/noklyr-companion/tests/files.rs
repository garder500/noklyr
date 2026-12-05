//! Tests des opérations fichier : lecture, troncature, encodage, écriture,
//! et surtout confinement des chemins.

mod common;

use base64::engine::general_purpose::STANDARD;
use base64::Engine;
use common::{enc, Env, TestServer};

#[tokio::test]
async fn lecture_utf8_et_metadonnees() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(0);

    let response = server
        .get(&format!("/v1/projects/{id}/file?path={}", enc("README.md")))
        .await;
    assert_eq!(response.status, 200);
    let body = response.json();
    assert_eq!(body["path"], "README.md");
    assert_eq!(body["size"], 8);
    assert_eq!(body["truncated"], false);
    assert_eq!(body["encoding"], "utf-8");
    assert_eq!(body["content"], "bonjour\n");
}

#[tokio::test]
async fn troncature_sur_frontiere_de_caractere() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(0);

    // « é » fait 2 octets : couper à 3 octets doit rendre un seul « é ».
    let response = server
        .get(&format!("/v1/projects/{id}/file?path=accents.txt&max_bytes=3"))
        .await;
    assert_eq!(response.status, 200);
    let body = response.json();
    assert_eq!(body["truncated"], true);
    assert_eq!(body["encoding"], "utf-8");
    assert_eq!(body["content"], "é");
    assert_eq!(body["size"], 10);

    let complet = server
        .get(&format!("/v1/projects/{id}/file?path=accents.txt&max_bytes=10"))
        .await;
    let body = complet.json();
    assert_eq!(body["truncated"], false);
    assert_eq!(body["content"], "ééééé");
}

#[tokio::test]
async fn binaire_renvoye_en_base64() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(0);

    let response = server
        .get(&format!("/v1/projects/{id}/file?path=binaire.dat"))
        .await;
    assert_eq!(response.status, 200);
    let body = response.json();
    assert_eq!(body["encoding"], "base64");
    let decoded = STANDARD.decode(body["content"].as_str().unwrap()).unwrap();
    assert_eq!(decoded, vec![0u8, 1, 2, 255, 254]);
}

#[tokio::test]
async fn lecture_parametres_et_cibles_invalides() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(0);

    for max in ["0", "1048577", "abc"] {
        let response = server
            .get(&format!("/v1/projects/{id}/file?path=README.md&max_bytes={max}"))
            .await;
        assert_eq!(response.status, 400, "max_bytes={max}");
        assert_eq!(response.error_code(), "bad_request");
    }

    let absent = server
        .get(&format!("/v1/projects/{id}/file?path=absent.txt"))
        .await;
    assert_eq!(absent.status, 404);
    assert_eq!(absent.error_code(), "not_found");

    let dossier = server.get(&format!("/v1/projects/{id}/file?path=src")).await;
    assert_eq!(dossier.status, 400);

    let sans_path = server.get(&format!("/v1/projects/{id}/file")).await;
    assert_eq!(sans_path.status, 400);
}

#[tokio::test]
async fn chemins_hors_projet_refuses() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(0);

    for chemin in ["../hors-projet/secret.txt", "src/../../hors-projet/secret.txt", ".."] {
        let response = server
            .get(&format!("/v1/projects/{id}/file?path={}", enc(chemin)))
            .await;
        assert_eq!(response.status, 400, "chemin={chemin}");
        assert_eq!(response.error_code(), "bad_request");
    }

    let absolu = server
        .get(&format!("/v1/projects/{id}/file?path={}", enc("/etc/passwd")))
        .await;
    assert_eq!(absolu.status, 400);
    assert_eq!(absolu.error_code(), "bad_request");

    // Lien symbolique interne qui pointe hors du projet : canonicalisation refusée.
    let evasion = server
        .get(&format!("/v1/projects/{id}/file?path={}", enc("evasion/secret.txt")))
        .await;
    assert_eq!(evasion.status, 403);
    assert_eq!(evasion.error_code(), "forbidden");
    assert!(!evasion.body.contains("secret"));
}

#[tokio::test]
async fn ecriture_refusee_sur_projet_en_lecture_seule() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(0);

    let body = r#"{"content":"interdit","encoding":"utf-8"}"#;
    let response = server
        .put(&format!("/v1/projects/{id}/file?path=notes/nouveau.md"), body)
        .await;
    assert_eq!(response.status, 403);
    assert_eq!(response.error_code(), "forbidden");
    assert_eq!(response.error_message(), "projet en lecture seule");
    assert!(!env.root.join("notes/nouveau.md").exists());
}

#[tokio::test]
async fn ecriture_cree_les_dossiers_parents_et_remplace() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(1);

    let body = r##"{"content":"# todo\n- un\n","encoding":"utf-8"}"##;
    let response = server
        .put(&format!("/v1/projects/{id}/file?path={}", enc("notes/todo.md")), body)
        .await;
    assert_eq!(response.status, 200);
    let result = response.json();
    assert_eq!(result["path"], "notes/todo.md");
    assert_eq!(result["size"], 12);
    let written = std::fs::read_to_string(env.work.join("notes/todo.md")).unwrap();
    assert_eq!(written, "# todo\n- un\n");

    let remplace = server
        .put(&format!("/v1/projects/{id}/file?path={}", enc("existant.md")), r#"{"content":"apres\n","encoding":"utf-8"}"#)
        .await;
    assert_eq!(remplace.status, 200);
    assert_eq!(std::fs::read_to_string(env.work.join("existant.md")).unwrap(), "apres\n");

    // Aucun fichier temporaire ne doit rester.
    let leftovers: Vec<String> = std::fs::read_dir(&env.work)
        .unwrap()
        .flatten()
        .map(|entry| entry.file_name().to_string_lossy().into_owned())
        .filter(|name| name.contains(".tmp"))
        .collect();
    assert!(leftovers.is_empty(), "temporaires restants : {leftovers:?}");
}

#[tokio::test]
async fn ecriture_base64_et_refus_divers() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(1);

    let payload = STANDARD.encode([0u8, 9, 8, 7]);
    let body = format!("{{\"content\":\"{payload}\",\"encoding\":\"base64\"}}");
    let response = server
        .put(&format!("/v1/projects/{id}/file?path=donnees.bin"), &body)
        .await;
    assert_eq!(response.status, 200);
    assert_eq!(response.json()["size"], 4);
    assert_eq!(std::fs::read(env.work.join("donnees.bin")).unwrap(), vec![0u8, 9, 8, 7]);

    let mauvais_base64 = server
        .put(
            &format!("/v1/projects/{id}/file?path=x.bin"),
            r#"{"content":"@@@","encoding":"base64"}"#,
        )
        .await;
    assert_eq!(mauvais_base64.status, 400);

    let mauvais_encodage = server
        .put(
            &format!("/v1/projects/{id}/file?path=x.txt"),
            r#"{"content":"x","encoding":"utf-16"}"#,
        )
        .await;
    assert_eq!(mauvais_encodage.status, 400);

    let sur_dossier = server
        .put(&format!("/v1/projects/{id}/file?path=dossier"), r#"{"content":"x","encoding":"utf-8"}"#)
        .await;
    assert_eq!(sur_dossier.status, 400);

    let sans_path = server.put(&format!("/v1/projects/{id}/file"), r#"{"content":"x"}"#).await;
    assert_eq!(sans_path.status, 400);
}

#[tokio::test]
async fn ecriture_hors_projet_refusee() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(1);
    let body = r#"{"content":"evasion","encoding":"utf-8"}"#;

    for chemin in ["../evasion.txt", "sous/../../evasion.txt", "/tmp/evasion.txt"] {
        let response = server
            .put(&format!("/v1/projects/{id}/file?path={}", enc(chemin)), body)
            .await;
        assert_eq!(response.status, 400, "chemin={chemin}");
    }

    assert!(!env.base.path().join("evasion.txt").exists());
    assert!(!std::path::Path::new("/tmp/evasion.txt").exists());
}

#[tokio::test]
async fn lecture_dun_projet_sans_ecriture_reste_possible_sur_son_jumeau() {
    let env = Env::new();
    let server = TestServer::start(env.config.clone()).await;
    let id = env.project_id(1);

    let response = server
        .get(&format!("/v1/projects/{id}/file?path={}", enc("existant.md")))
        .await;
    assert_eq!(response.status, 200);
    assert_eq!(response.json()["content"], "avant\n");
}
