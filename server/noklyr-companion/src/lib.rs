//! Bibliothèque du compagnon Noklyr : protocole v1 (voir
//! `docs/companion-protocol.md`). Le binaire `noklyr-companion` n'est qu'une
//! CLI mince au-dessus de ces modules, ce qui les rend testables.

pub mod cli;
pub mod config;
pub mod error;
pub mod exec;
pub mod files;
pub mod http;
pub mod pair;
pub mod paths;
pub mod state;
pub mod timefmt;
pub mod token;
pub mod tree;
