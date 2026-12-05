//! Analyse des arguments et commandes locales (`add-project`, `list`).

use std::net::{SocketAddr, TcpStream, ToSocketAddrs};
use std::path::{Path, PathBuf};
use std::time::Duration;

use crate::config::{self, Config, ProjectConfig};
use crate::error::CliError;
use crate::paths;

#[derive(Debug)]
pub enum Command {
    Serve,
    Pair { json: bool, host: Option<String> },
    AddProject { path: String, name: Option<String>, write: bool, exec: bool, allow: Vec<String> },
    List,
    Help,
    Version,
}

#[derive(Debug)]
pub struct Invocation {
    pub config: Option<PathBuf>,
    pub command: Command,
}

pub fn parse(args: Vec<String>) -> Result<Invocation, CliError> {
    let mut config: Option<PathBuf> = None;
    let mut json = false;
    let mut write = false;
    let mut exec = false;
    let mut name: Option<String> = None;
    let mut host: Option<String> = None;
    let mut allow: Vec<String> = Vec::new();
    let mut positional: Vec<String> = Vec::new();

    let mut iter = args.into_iter();
    while let Some(arg) = iter.next() {
        match arg.as_str() {
            "--config" => {
                let value = iter
                    .next()
                    .ok_or_else(|| CliError::new("--config attend un chemin de fichier"))?;
                config = Some(PathBuf::from(value));
            }
            "--json" => json = true,
            "--write" => write = true,
            "--exec" => exec = true,
            "--name" => {
                name = Some(next_value(&mut iter, "--name")?);
            }
            "--host" => host = Some(next_value(&mut iter, "--host")?),
            "--allow" => {
                let value = next_value(&mut iter, "--allow")?;
                allow = value
                    .split(',')
                    .map(str::trim)
                    .filter(|item| !item.is_empty())
                    .map(str::to_string)
                    .collect();
            }
            "-h" | "--help" => positional.push("help".to_string()),
            "-V" | "--version" => positional.push("version".to_string()),
            other if other.starts_with("--config=") => {
                config = Some(PathBuf::from(&other["--config=".len()..]));
            }
            other if other.starts_with("--name=") => {
                name = Some(other["--name=".len()..].to_string());
            }
            other if other.starts_with("--host=") => {
                host = Some(other["--host=".len()..].to_string());
            }
            other if other.starts_with("--allow=") => {
                allow = other["--allow=".len()..]
                    .split(',')
                    .map(str::trim)
                    .filter(|item| !item.is_empty())
                    .map(str::to_string)
                    .collect();
            }
            other if other.starts_with('-') => {
                return Err(CliError::new(format!("option inconnue : {other}")));
            }
            other => positional.push(other.to_string()),
        }
    }

    let command = match positional.first().map(String::as_str) {
        None | Some("serve") => Command::Serve,
        Some("pair") => Command::Pair { json, host },
        Some("add-project") => {
            let path = positional
                .get(1)
                .ok_or_else(|| CliError::new("add-project attend un chemin"))?
                .clone();
            Command::AddProject { path, name, write, exec, allow }
        }
        Some("list") => Command::List,
        Some("help") => Command::Help,
        Some("version") => Command::Version,
        Some(other) => {
            return Err(CliError::new(format!(
                "commande inconnue : {other} (essayez --help)"
            )));
        }
    };

    Ok(Invocation { config, command })
}

fn next_value(iter: &mut impl Iterator<Item = String>, flag: &str) -> Result<String, CliError> {
    iter.next()
        .ok_or_else(|| CliError::new(format!("{flag} attend une valeur")))
}

pub fn config_path(explicit: Option<&Path>) -> PathBuf {
    explicit.map(Path::to_path_buf).unwrap_or_else(config::default_config_path)
}

pub fn add_project(
    explicit_config: Option<&Path>,
    raw_path: &str,
    name: Option<String>,
    write: bool,
    exec: bool,
    allow: Vec<String>,
) -> Result<(), CliError> {
    let root = paths::canonical_root(raw_path).map_err(CliError::new)?;
    let label = name
        .filter(|value| !value.trim().is_empty())
        .unwrap_or_else(|| {
            root.file_name()
                .map(|part| part.to_string_lossy().into_owned())
                .unwrap_or_else(|| "projet".to_string())
        });

    if !exec && !allow.is_empty() {
        eprintln!("--allow ignoré : sans --exec, aucune commande n'est autorisée");
    }
    let entry = ProjectConfig {
        name: label.clone(),
        path: root.to_string_lossy().into_owned(),
        write,
        exec,
        allow: if exec { allow } else { Vec::new() },
    };

    let path = config_path(explicit_config);
    let mut config = Config::load_or_create(&path)?;
    let replaced = config.upsert_project(entry.clone());
    config.validate()?;
    config.save(&path)?;

    println!(
        "{} « {} » → {}",
        if replaced { "projet mis à jour" } else { "projet ajouté" },
        entry.name,
        entry.path
    );
    println!(
        "  accès : {}   exec : {}   config : {}",
        if entry.write { "lecture-écriture" } else { "lecture seule" },
        if entry.exec { format!("oui ({})", entry.allow.join(", ")) } else { "non".to_string() },
        path.display()
    );
    Ok(())
}

pub fn list(explicit_config: Option<&Path>) -> Result<(), CliError> {
    let path = config_path(explicit_config);
    let config = Config::load_or_create(&path)?;
    println!("compagnon noklyr — {}", path.display());
    println!("écoute : {}:{}", config.bind, config.port);
    println!(
        "serveur : {}",
        if server_online(&config.bind, config.port) { "en ligne" } else { "hors ligne" }
    );

    if config.projects.is_empty() {
        println!("\naucun projet exposé — ajoutez-en un avec : noklyr-companion add-project <chemin>");
        return Ok(());
    }

    println!("\n{} projet(s) :", config.projects.len());
    for project in &config.projects {
        match paths::canonical_root(&project.path) {
            Ok(root) => println!(
                "  {}  {:<16} {}\n    accès : {}   exec : {}",
                paths::project_id(&root),
                project.name,
                root.display(),
                if project.write { "lecture-écriture" } else { "lecture seule" },
                if project.exec {
                    format!("oui ({})", project.allow.join(", "))
                } else {
                    "non".to_string()
                }
            ),
            Err(reason) => println!(
                "  ????????  {:<16} {}\n    indisponible : {reason}",
                project.name, project.path
            ),
        }
    }
    Ok(())
}

fn server_online(bind: &str, port: u16) -> bool {
    let host = if bind.trim().is_empty() || bind == "0.0.0.0" || bind == "::" || bind == "[::]" {
        "127.0.0.1"
    } else {
        bind
    };
    let Ok(addresses) = (host, port).to_socket_addrs() else { return false };
    addresses
        .map(SocketAddr::from)
        .any(|address| TcpStream::connect_timeout(&address, Duration::from_millis(300)).is_ok())
}

pub fn help_text() -> &'static str {
    "noklyr-companion — expose des dossiers et des commandes autorisées au téléphone

USAGE :
    noklyr-companion [--config <fichier>]        démarre le serveur
    noklyr-companion pair [--json] [--host IP]   QR code + URL d'appairage
    noklyr-companion add-project <chemin> [--name N] [--write] [--exec] [--allow git,rg]
    noklyr-companion list                        projets + état du serveur

OPTIONS :
    --config <fichier>   autre fichier de configuration
    --json               sortie JSON (pair)
    --write              autorise l'écriture (défaut : lecture seule)
    --exec               autorise les commandes listées par --allow
    --allow a,b          binaires autorisés (nécessite --exec)
    -h, --help           cette aide
    -V, --version        version

Configuration par défaut : ~/.config/noklyr/companion.toml
Jeton (0600) : ~/.config/noklyr/companion.token, ou à côté du fichier --config."
}
