//! Configuration `companion.toml` : lecture, écriture, emplacements par défaut.

use std::fs;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

use crate::error::CliError;

pub const DEFAULT_PORT: u16 = 8765;

/// Configuration complète du compagnon.
#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(default)]
pub struct Config {
    pub bind: String,
    pub port: u16,
    pub projects: Vec<ProjectConfig>,
}

impl Default for Config {
    fn default() -> Self {
        Self { bind: "127.0.0.1".to_string(), port: DEFAULT_PORT, projects: Vec::new() }
    }
}

/// Un dossier exposé, avec ses droits.
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct ProjectConfig {
    pub name: String,
    pub path: String,
    pub write: bool,
    pub exec: bool,
    pub allow: Vec<String>,
}

impl Config {
    pub fn load(path: &Path) -> Result<Config, CliError> {
        let raw = fs::read_to_string(path).map_err(|e| {
            CliError::new(format!("impossible de lire {} : {e}", path.display()))
        })?;
        toml::from_str(&raw)
            .map_err(|e| CliError::new(format!("configuration invalide ({}) : {e}", path.display())))
    }

    /// Lit la configuration, ou la crée avec des valeurs sûres si elle manque.
    pub fn load_or_create(path: &Path) -> Result<Config, CliError> {
        if path.exists() {
            return Self::load(path);
        }
        let config = Config::default();
        config.save(path)?;
        eprintln!("configuration créée : {}", path.display());
        Ok(config)
    }

    pub fn save(&self, path: &Path) -> Result<(), CliError> {
        if let Some(dir) = path.parent().filter(|d| !d.as_os_str().is_empty()) {
            ensure_private_dir(dir)?;
        }
        let text = toml::to_string_pretty(self)
            .map_err(|e| CliError::new(format!("sérialisation impossible : {e}")))?;
        fs::write(path, text)
            .map_err(|e| CliError::new(format!("impossible d'écrire {} : {e}", path.display())))
    }

    /// Vérifie les champs indispensables avant de démarrer le serveur.
    pub fn validate(&self) -> Result<(), CliError> {
        if self.bind.trim().is_empty() {
            return Err(CliError::new("bind ne peut pas être vide"));
        }
        if self.port == 0 {
            return Err(CliError::new("port doit être compris entre 1 et 65535"));
        }
        for project in &self.projects {
            if project.name.trim().is_empty() {
                return Err(CliError::new("un projet a un nom vide"));
            }
            if project.path.trim().is_empty() {
                return Err(CliError::new(format!(
                    "le projet « {} » n'a pas de chemin",
                    project.name
                )));
            }
        }
        Ok(())
    }

    /// Ajoute un projet, ou remplace celui qui pointe déjà sur le même dossier.
    /// Renvoie `true` si un projet existant a été remplacé.
    pub fn upsert_project(&mut self, project: ProjectConfig) -> bool {
        let position = self
            .projects
            .iter()
            .position(|p| same_path(&p.path, &project.path));
        match position {
            Some(index) => {
                self.projects[index] = project;
                true
            }
            None => {
                self.projects.push(project);
                false
            }
        }
    }
}

fn same_path(a: &str, b: &str) -> bool {
    let ca = fs::canonicalize(a).unwrap_or_else(|_| PathBuf::from(a));
    let cb = fs::canonicalize(b).unwrap_or_else(|_| PathBuf::from(b));
    ca == cb
}

/// Crée un dossier en 0700 (ignoré si présent).
pub fn ensure_private_dir(dir: &Path) -> Result<(), CliError> {
    if dir.as_os_str().is_empty() {
        return Ok(());
    }
    if dir.is_dir() {
        return Ok(());
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::DirBuilderExt;
        fs::DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(dir)
            .map_err(|e| CliError::new(format!("impossible de créer {} : {e}", dir.display())))?;
    }
    #[cfg(not(unix))]
    {
        fs::create_dir_all(dir)
            .map_err(|e| CliError::new(format!("impossible de créer {} : {e}", dir.display())))?;
    }
    Ok(())
}

/// `$XDG_CONFIG_HOME/noklyr`, sinon `%APPDATA%\noklyr` (Windows),
/// sinon `~/.config/noklyr`.
pub fn config_dir() -> PathBuf {
    if let Some(xdg) = std::env::var_os("XDG_CONFIG_HOME").filter(|v| !v.is_empty()) {
        return PathBuf::from(xdg).join("noklyr");
    }
    #[cfg(windows)]
    if let Some(appdata) = std::env::var_os("APPDATA").filter(|v| !v.is_empty()) {
        return PathBuf::from(appdata).join("noklyr");
    }
    if let Some(home) = std::env::var_os("HOME").filter(|v| !v.is_empty()) {
        return PathBuf::from(home).join(".config").join("noklyr");
    }
    PathBuf::from(".noklyr")
}

pub fn default_config_path() -> PathBuf {
    config_dir().join("companion.toml")
}

/// Emplacement du jeton. Par défaut celui du protocole ; quand `--config`
/// désigne un profil précis, le jeton vit à côté de ce fichier pour que le
/// profil reste autonome.
pub fn token_path(explicit_config: Option<&Path>) -> PathBuf {
    match explicit_config {
        Some(path) => path
            .parent()
            .filter(|dir| !dir.as_os_str().is_empty())
            .map(|dir| dir.join("companion.token"))
            .unwrap_or_else(|| PathBuf::from("companion.token")),
        None => config_dir().join("companion.token"),
    }
}
