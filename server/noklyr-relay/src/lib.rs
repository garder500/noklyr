//! Bibliothèque du relais public Noklyr (protocole v1, voir
//! `docs/relay-protocol.md`). Le binaire `noklyr-relay` est une enveloppe
//! mince autour de ces modules, ce qui les rend testables sans processus.

pub mod config;
pub mod error;
pub mod pages;
pub mod rooms;
pub mod routes;
pub mod ws;
