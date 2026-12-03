use std::path::PathBuf;

/// Per-tool execution policy enforced by `noklyr-mcp`.
#[allow(dead_code)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ToolPolicy {
    Auto,
    Confirm,
    Deny,
}

#[allow(dead_code)]
impl ToolPolicy {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Auto => "auto",
            Self::Confirm => "confirm",
            Self::Deny => "deny",
        }
    }
}

/// Runtime configuration for the `noklyr-mcp` companion node.
#[derive(Debug, Clone)]
pub struct NodeConfig {
    pub data_dir: PathBuf,
    pub mcp_http_bind: String,
    pub sync_bind: String,
}

impl Default for NodeConfig {
    fn default() -> Self {
        let data_dir = std::env::var("NOKLYR_DATA_DIR")
            .map(PathBuf::from)
            .unwrap_or_else(|_| PathBuf::from(".noklyr-mcp"));

        Self {
            data_dir,
            mcp_http_bind: "127.0.0.1:8786".to_string(),
            sync_bind: "0.0.0.0:8787".to_string(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn default_config_binds_mcp_to_loopback() {
        let cfg = NodeConfig::default();
        assert!(cfg.mcp_http_bind.starts_with("127.0.0.1:"));
        assert_eq!(ToolPolicy::Confirm.as_str(), "confirm");
    }
}
