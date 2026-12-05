//! État partagé du serveur : jeton, projets résolus, métadonnées `/health`.

use std::path::PathBuf;

use serde_json::{json, Value};

use crate::config::Config;
use crate::error::ApiError;
use crate::paths;

pub const PROTOCOL: u32 = 1;
pub const NAME: &str = "noklyr-companion";

/// Un projet exposé, avec sa racine déjà canonicalisée.
#[derive(Clone, Debug)]
pub struct Project {
    pub id: String,
    pub name: String,
    pub root: PathBuf,
    pub write: bool,
    pub exec: bool,
    pub allow: Vec<String>,
}

impl Project {
    pub fn root_display(&self) -> String {
        self.root.to_string_lossy().into_owned()
    }
}

#[derive(Clone, Debug)]
pub struct AppState {
    pub token: String,
    pub hostname: String,
    pub projects: Vec<Project>,
}

impl AppState {
    /// Construit l'état : un projet dont la racine est introuvable est ignoré
    /// (avec un avertissement) pour ne pas empêcher le serveur de démarrer.
    pub fn build(config: &Config, token: String, hostname: String) -> AppState {
        let mut projects = Vec::new();
        for entry in &config.projects {
            match paths::canonical_root(&entry.path) {
                Ok(root) => projects.push(Project {
                    id: paths::project_id(&root),
                    name: entry.name.clone(),
                    root,
                    write: entry.write,
                    exec: entry.exec,
                    allow: entry.allow.clone(),
                }),
                Err(reason) => eprintln!(
                    "projet « {} » ignoré : {} ({reason})",
                    entry.name, entry.path
                ),
            }
        }
        AppState { token, hostname, projects }
    }

    pub fn project(&self, id: &str) -> Result<&Project, ApiError> {
        self.projects
            .iter()
            .find(|project| project.id == id)
            .ok_or_else(|| ApiError::not_found("projet inconnu"))
    }

    /// Réponse de `GET /health` : aucun chemin, aucun jeton.
    pub fn health(&self) -> Value {
        json!({
            "name": NAME,
            "version": env!("CARGO_PKG_VERSION"),
            "protocol": PROTOCOL,
            "os": std::env::consts::OS,
            "arch": std::env::consts::ARCH,
            "hostname": self.hostname,
            "projects": self.projects.len(),
        })
    }

    /// Liste publique des projets, sans les commandes autorisées.
    pub fn projects_json(&self) -> Value {
        let projects: Vec<Value> = self
            .projects
            .iter()
            .map(|project| {
                json!({
                    "id": project.id,
                    "name": project.name,
                    "path": project.root_display(),
                    "read": true,
                    "write": project.write,
                    "exec": project.exec,
                })
            })
            .collect();
        json!({ "projects": projects })
    }
}
