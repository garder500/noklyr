//! Pages HTML Obsidian servies par le relais lorsqu'un navigateur visite
//! `/`, une salle absente/expirée ou une URL inconnue (`Accept: text/html`).

use axum::body::Body;
use axum::http::{HeaderMap, StatusCode, header};
use axum::response::Response;

const STATUS_CSP: &str = "default-src 'none'; style-src 'unsafe-inline'";

/// Vrai si le client demande explicitement du HTML (`text/html`). Les clients
/// API/CLI sans `Accept` ou avec `*/*` ou `application/json` gardent le JSON.
pub fn accepts_html(headers: &HeaderMap) -> bool {
    let Some(raw) = headers.get(header::ACCEPT).and_then(|v| v.to_str().ok()) else {
        return false;
    };
    raw.split(',').any(|part| {
        let media = part.split(';').next().unwrap_or_default().trim();
        media.eq_ignore_ascii_case("text/html")
            || media.eq_ignore_ascii_case("application/xhtml+xml")
    })
}

/// Page d'accueil `/` pour un navigateur.
pub fn landing_page(version: &str, max_page_bytes: usize) -> Response {
    let mib = (max_page_bytes as f64 / (1024.0 * 1024.0)).max(0.1);
    let mib_label = if (mib.fract()).abs() < 0.05 {
        format!("{mib:.0} Mio")
    } else {
        format!("{mib:.1} Mio")
    };
    let html = render_shell(
        "Relais Noklyr",
        "en ligne",
        "accent-ok",
        &format!("Relais public Noklyr v{}", escape_html(version)),
        "Ce serveur relaie les salles de mini-jeux multijoueurs hébergées par l'application Noklyr.",
        "Pour rejoindre une partie, ouvrez le lien complet (/r/… ?t=…) ou scannez le QR code affiché sur le téléphone de l'hôte.",
        &[
            ("Version", &format!("v{}", escape_html(version))),
            ("Page max", &escape_html(&mib_label)),
            ("Statut", "Opérationnel"),
        ],
        None,
        false,
    );
    html_status_response(StatusCode::OK, html)
}

/// Page d'erreur ou d'attente adaptée à un navigateur.
pub fn status_page(
    status: StatusCode,
    badge: &str,
    title: &str,
    detail: &str,
    hint: &str,
    auto_reload_secs: Option<u32>,
) -> Response {
    let tone = match status {
        StatusCode::SERVICE_UNAVAILABLE => "accent-warn",
        _ => "accent-err",
    };
    let code_str = status.as_u16().to_string();
    let html = render_shell(
        title,
        badge,
        tone,
        title,
        detail,
        hint,
        &[("HTTP", &code_str), ("Service", "Noklyr Relay")],
        auto_reload_secs,
        true,
    );
    html_status_response(status, html)
}

fn html_status_response(status: StatusCode, html: String) -> Response {
    Response::builder()
        .status(status)
        .header(header::CONTENT_TYPE, "text/html; charset=utf-8")
        .header(header::CACHE_CONTROL, "no-store")
        .header(header::X_FRAME_OPTIONS, "DENY")
        .header(header::REFERRER_POLICY, "no-referrer")
        .header("content-security-policy", STATUS_CSP)
        .body(Body::from(html))
        .unwrap_or_else(|_| Response::new(Body::from("Erreur interne")))
}

#[allow(clippy::too_many_arguments)]
fn render_shell(
    doc_title: &str,
    badge: &str,
    tone: &str,
    heading: &str,
    detail: &str,
    hint: &str,
    pills: &[(&str, &str)],
    auto_reload_secs: Option<u32>,
    show_retry: bool,
) -> String {
    let refresh_meta = auto_reload_secs
        .map(|s| format!(r#"<meta http-equiv="refresh" content="{s}">"#))
        .unwrap_or_default();

    let pills_html: String = pills
        .iter()
        .map(|(k, v)| {
            format!(
                r#"<div class="pill"><span class="pk">{}</span><span class="pv">{}</span></div>"#,
                escape_html(k),
                escape_html(v),
            )
        })
        .collect();

    let retry_html = if show_retry {
        r#"<div class="actions"><a class="btn" href="">Actualiser</a></div>"#
    } else {
        ""
    };

    format!(
        r#"<!doctype html>
<html lang="fr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
{refresh_meta}
<title>{doc_title} · Noklyr</title>
<style>
  :root {{
    color-scheme: dark;
    --bg: #07090d;
    --card: #10141d;
    --border: rgba(255,255,255,0.09);
    --text: #f3f5fa;
    --muted: #9aa3b4;
    --accent: #34d399;
    --warn: #fbbf24;
    --err: #fb7185;
  }}
  * {{ box-sizing: border-box; }}
  html, body {{
    margin: 0; padding: 0; min-height: 100%;
    background: radial-gradient(circle at 50% 0%, #161d2e 0%, var(--bg) 62%);
    color: var(--text);
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Inter, sans-serif;
    -webkit-font-smoothing: antialiased;
  }}
  body {{
    min-height: 100vh;
    display: flex; align-items: center; justify-content: center;
    padding: 20px;
  }}
  .card {{
    width: 100%; max-width: 440px;
    background: var(--card);
    border: 1px solid var(--border);
    border-radius: 20px;
    padding: 24px 22px;
    box-shadow: 0 24px 64px rgba(0,0,0,0.55);
  }}
  .brand {{
    display: flex; align-items: center; justify-content: space-between; gap: 12px;
    margin-bottom: 18px;
  }}
  .brand-left {{
    display: flex; align-items: center; gap: 10px;
    font-size: 13px; font-weight: 700; letter-spacing: 0.08em; text-transform: uppercase;
    color: var(--muted);
  }}
  .mark {{
    width: 28px; height: 28px; border-radius: 8px;
    background: rgba(52,211,153,0.14);
    border: 1px solid rgba(52,211,153,0.3);
    display: grid; place-items: center;
    color: var(--accent); font-weight: 800; font-size: 14px;
  }}
  .badge {{
    font-size: 11px; font-weight: 700; letter-spacing: 0.06em; text-transform: uppercase;
    padding: 4px 10px; border-radius: 999px; border: 1px solid var(--border);
  }}
  .accent-ok {{ color: var(--accent); background: rgba(52,211,153,0.12); border-color: rgba(52,211,153,0.3); }}
  .accent-warn {{ color: var(--warn); background: rgba(251,191,36,0.12); border-color: rgba(251,191,36,0.32); }}
  .accent-err {{ color: var(--err); background: rgba(251,113,133,0.12); border-color: rgba(251,113,133,0.32); }}
  h1 {{
    margin: 0 0 10px;
    font-size: 21px; line-height: 1.25; font-weight: 700;
    letter-spacing: -0.015em;
  }}
  p {{
    margin: 0 0 10px;
    font-size: 14px; line-height: 1.5; color: var(--muted);
  }}
  .hint {{
    margin-top: 12px;
    padding: 12px 14px;
    border-radius: 12px;
    background: rgba(255,255,255,0.03);
    border: 1px solid rgba(255,255,255,0.06);
    font-size: 13px; line-height: 1.45; color: #c7cfdf;
  }}
  .pills {{
    display: flex; flex-wrap: wrap; gap: 8px;
    margin-top: 18px;
  }}
  .pill {{
    display: inline-flex; align-items: center; gap: 6px;
    padding: 6px 10px; border-radius: 10px;
    background: rgba(255,255,255,0.035);
    border: 1px solid rgba(255,255,255,0.07);
    font-size: 12px;
  }}
  .pk {{ color: var(--muted); }}
  .pv {{ color: var(--text); font-weight: 600; }}
  .actions {{ margin-top: 18px; }}
  .btn {{
    display: inline-flex; align-items: center; justify-content: center;
    padding: 10px 16px; border-radius: 11px;
    background: #f3f5fa; color: #07090d;
    font-size: 13px; font-weight: 700; text-decoration: none;
  }}
</style>
</head>
<body>
  <main class="card">
    <div class="brand">
      <div class="brand-left"><span class="mark">N</span><span>Noklyr</span></div>
      <span class="badge {tone}">{badge}</span>
    </div>
    <h1>{heading}</h1>
    <p>{detail}</p>
    <div class="hint">{hint}</div>
    <div class="pills">{pills_html}</div>
    {retry_html}
  </main>
</body>
</html>"#,
        doc_title = escape_html(doc_title),
        badge = escape_html(badge),
        heading = escape_html(heading),
        detail = escape_html(detail),
        hint = escape_html(hint),
    )
}

fn escape_html(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&#39;"),
            _ => out.push(ch),
        }
    }
    out
}
