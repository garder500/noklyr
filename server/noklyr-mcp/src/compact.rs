use serde_json::Value;
use std::collections::HashSet;

fn strip_ansi(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = String::with_capacity(input.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == 0x1B && i + 1 < bytes.len() {
            match bytes[i + 1] {
                b'[' => {
                    // CSI sequence: ESC [ params intermediates final(0x40..=0x7E)
                    i += 2;
                    while i < bytes.len() {
                        let b = bytes[i];
                        i += 1;
                        if (0x40..=0x7E).contains(&b) {
                            break;
                        }
                    }
                    continue;
                }
                b']' => {
                    // OSC sequence: ESC ] ... BEL(\x07) or ST(ESC \)
                    i += 2;
                    while i < bytes.len() {
                        if bytes[i] == 0x07 {
                            i += 1;
                            break;
                        }
                        if bytes[i] == 0x1B && i + 1 < bytes.len() && bytes[i + 1] == b'\\' {
                            i += 2;
                            break;
                        }
                        i += 1;
                    }
                    continue;
                }
                _ => {}
            }
        }
        let ch = input[i..].chars().next().unwrap();
        out.push(ch);
        i += ch.len_utf8();
    }
    out
}

/// Strips ANSI escapes, resolves `\r` progress bar overwrites, trims
/// trailing spaces, collapses excessive blank lines, and deduplicates `>= 3`
/// consecutive identical non-empty lines into `<line> (×N)`.
pub fn clean_plain_text(raw: &str) -> String {
    if raw.is_empty() {
        return String::new();
    }
    let stripped = strip_ansi(raw).replace("\r\n", "\n");
    let mut out: Vec<String> = Vec::new();
    let mut prev_line: Option<String> = None;
    let mut repeat_count: usize = 0;
    let mut blank_run: usize = 0;

    let flush_repeat = |out: &mut Vec<String>, prev: &mut Option<String>, count: &mut usize| {
        if let Some(line) = prev.take() {
            if *count >= 3 {
                out.push(format!("{line} (×{})", *count));
            } else {
                for _ in 0..*count {
                    out.push(line.clone());
                }
            }
        }
        *count = 0;
    };

    for raw_line in stripped.split('\n') {
        let resolved = raw_line.rsplit('\r').next().unwrap_or(raw_line);
        let trimmed = resolved.trim_end_matches([' ', '\t']);

        if trimmed.is_empty() {
            flush_repeat(&mut out, &mut prev_line, &mut repeat_count);
            if blank_run < 1 {
                out.push(String::new());
            }
            blank_run += 1;
            continue;
        }

        blank_run = 0;
        if prev_line.as_deref() == Some(trimmed) {
            repeat_count += 1;
        } else {
            flush_repeat(&mut out, &mut prev_line, &mut repeat_count);
            prev_line = Some(trimmed.to_string());
            repeat_count = 1;
        }
    }
    flush_repeat(&mut out, &mut prev_line, &mut repeat_count);
    out.join("\n")
}

/// Preserves 60% head + 40% tail when `text` exceeds `max_chars` (UTF-8 char safe).
pub fn head_tail_truncate(text: &str, max_chars: usize) -> String {
    if max_chars == 0 {
        return text.to_string();
    }
    let total_chars = text.chars().count();
    if total_chars <= max_chars {
        return text.to_string();
    }
    if max_chars < 120 {
        return text.chars().take(max_chars).collect();
    }

    let usable = max_chars.saturating_sub(96).clamp(40, max_chars);
    let head_target = (usable * 6) / 10;
    let tail_target = usable - head_target;

    let mut head_byte = text
        .char_indices()
        .nth(head_target)
        .map(|(i, _)| i)
        .unwrap_or(text.len());
    let tail_start_char = total_chars.saturating_sub(tail_target);
    let mut tail_byte = text
        .char_indices()
        .nth(tail_start_char)
        .map(|(i, _)| i)
        .unwrap_or(text.len());

    if let Some(nl) = text[..head_byte].rfind('\n')
        && head_byte.saturating_sub(nl) <= 160
        && nl >= head_byte / 2
    {
        head_byte = nl;
    }

    if let Some(rel_nl) = text[tail_byte..].find('\n')
        && rel_nl <= 160
    {
        let candidate = tail_byte + rel_nl + 1;
        if text.len().saturating_sub(candidate) >= (text.len().saturating_sub(tail_byte)) / 2 {
            tail_byte = candidate;
        }
    }

    if tail_byte <= head_byte {
        return text.to_string();
    }

    let omitted = text[head_byte..tail_byte].chars().count();
    let approx_tokens = ((omitted as f64) / 3.5).round() as usize;
    format!(
        "{}\n... [truncated {omitted} chars (~{approx_tokens} tok); head+tail preserved] ...\n{}",
        &text[..head_byte],
        &text[tail_byte..]
    )
}

fn is_scalar(v: &Value) -> bool {
    match v {
        Value::Array(a) => a.is_empty(),
        Value::Object(m) => m.is_empty(),
        _ => true,
    }
}

fn format_scalar(v: &Value) -> String {
    match v {
        Value::Array(a) if a.is_empty() => "[] (empty, 0 items)".to_string(),
        Value::Object(m) if m.is_empty() => "{} (empty)".to_string(),
        Value::String(s) if s.trim().is_empty() => "(empty string)".to_string(),
        Value::String(s) => clean_plain_text(s.trim()),
        Value::Bool(b) => b.to_string(),
        Value::Number(n) => n.to_string(),
        Value::Null => "null".to_string(),
        other => other.to_string(),
    }
}

fn is_flat_map(m: &serde_json::Map<String, Value>) -> bool {
    let mut non_null = 0usize;
    for v in m.values() {
        if v.is_null() {
            continue;
        }
        non_null += 1;
        if non_null > 6 || !is_scalar(v) {
            return false;
        }
        if format_scalar(v).chars().count() > 60 {
            return false;
        }
    }
    true
}

fn format_inline_map(m: &serde_json::Map<String, Value>) -> String {
    m.iter()
        .filter(|(_, v)| !v.is_null())
        .map(|(k, v)| format!("{k}={}", format_scalar(v)))
        .collect::<Vec<_>>()
        .join(", ")
}

fn tabular_columns(items: &[&Value]) -> Option<Vec<String>> {
    if items.len() < 4 {
        return None;
    }
    let mut cols: Vec<String> = Vec::new();
    let mut seen: HashSet<String> = HashSet::new();
    for item in items {
        let obj = item.as_object()?;
        for (k, v) in obj {
            if v.is_null() {
                continue;
            }
            if !is_scalar(v) {
                return None;
            }
            if let Value::String(s) = v
                && s.contains('\n')
            {
                return None;
            }
            if format_scalar(v).chars().count() > 120 {
                return None;
            }
            if seen.insert(k.clone()) {
                cols.push(k.clone());
                if cols.len() > 10 {
                    return None;
                }
            }
        }
    }
    if cols.len() >= 2 {
        Some(cols)
    } else {
        None
    }
}

fn write_value(v: &Value, out: &mut String, depth: usize, key: Option<&str>) {
    let pad = "  ".repeat(depth);
    let label = key.map(|k| format!("{k}: ")).unwrap_or_default();

    if let Value::String(s) = v {
        let t = s.trim();
        if (t.starts_with('{') || t.starts_with('['))
            && let Ok(nested) = serde_json::from_str::<Value>(t)
        {
            write_value(&nested, out, depth, key);
            return;
        }
    }

    if is_scalar(v) {
        out.push_str(&format!("{pad}{label}{}\n", format_scalar(v)));
        return;
    }

    match v {
        Value::Array(arr) => {
            let items: Vec<&Value> = arr.iter().filter(|x| !x.is_null()).collect();
            if items.iter().all(|x| is_scalar(x)) && items.len() <= 500 {
                let joined = items
                    .iter()
                    .map(|x| format_scalar(x))
                    .collect::<Vec<_>>()
                    .join(", ");
                out.push_str(&format!("{pad}{label}{joined}\n"));
                return;
            }
            if let Some(cols) = tabular_columns(&items) {
                let header_name = key.unwrap_or("items");
                out.push_str(&format!(
                    "{pad}{header_name} ({}) [{}]:\n",
                    items.len(),
                    cols.join(" | ")
                ));
                let row_pad = format!("{pad}  ");
                for item in &items {
                    if let Some(obj) = item.as_object() {
                        let cells = cols
                            .iter()
                            .map(|c| match obj.get(c) {
                                None | Some(Value::Null) => "-".to_string(),
                                Some(val) => format_scalar(val).replace('|', "¦"),
                            })
                            .collect::<Vec<_>>()
                            .join(" | ");
                        out.push_str(&format!("{row_pad}{cells}\n"));
                    }
                }
                return;
            }
            if let Some(k) = key {
                out.push_str(&format!("{pad}{k} ({}):\n", items.len()));
            }
            let d = if key.is_some() { depth + 1 } else { depth };
            let item_pad = "  ".repeat(d);
            for e in items {
                if let Some(obj) = e.as_object()
                    && is_flat_map(obj)
                {
                    out.push_str(&format!("{item_pad}- {}\n", format_inline_map(obj)));
                } else if is_scalar(e) {
                    out.push_str(&format!("{item_pad}- {}\n", format_scalar(e)));
                } else {
                    out.push_str(&format!("{item_pad}-\n"));
                    write_value(e, out, d + 1, None);
                }
            }
        }
        Value::Object(map) => {
            if let Some(k) = key {
                if is_flat_map(map) {
                    out.push_str(&format!("{pad}{k}: {}\n", format_inline_map(map)));
                    return;
                }
                out.push_str(&format!("{pad}{k}:\n"));
            }
            let d = if key.is_some() { depth + 1 } else { depth };
            for (k, val) in map {
                if !val.is_null() {
                    write_value(val, out, d, Some(k));
                }
            }
        }
        _ => {}
    }
}

pub fn compact_json_value(v: &Value) -> String {
    let mut out = String::new();
    write_value(v, &mut out, 0, None);
    out.trim_end().to_string()
}

pub fn compact_tool_output(raw: &str, max_chars: usize) -> String {
    let trimmed = raw.trim();
    let base = if (trimmed.starts_with('{') || trimmed.starts_with('['))
        && let Ok(parsed) = serde_json::from_str::<Value>(trimmed)
    {
        let rendered = compact_json_value(&parsed);
        if rendered.is_empty() {
            raw.to_string()
        } else {
            rendered
        }
    } else {
        clean_plain_text(raw)
    };
    head_tail_truncate(&base, max_chars)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn cleans_ansi_cr_and_duplicates() {
        let raw = "\x1B[32mStarting\x1B[0m\r\n10%\r50%\r100%\n\n\n\nok   \nok\nok\nok\n";
        let cleaned = clean_plain_text(raw);
        assert_eq!(cleaned, "Starting\n100%\n\nok (×4)\n");
    }

    #[test]
    fn encodes_tabular_json_when_four_or_more_rows() {
        let data = json!({
            "nodes": [
                {"id": "n1", "status": "up", "cpu": 10},
                {"id": "n2", "status": "up", "cpu": 15},
                {"id": "n3", "status": "down", "cpu": 0},
                {"id": "n4", "status": "up", "cpu": null}
            ]
        });
        let out = compact_tool_output(&data.to_string(), 16_384);
        assert!(out.contains("nodes (4) [cpu | id | status]:"));
        assert!(out.contains("  10 | n1 | up"));
        assert!(out.contains("  - | n4 | up"));
    }

    #[test]
    fn keeps_small_lists_inline_and_preserves_utf8_head_tail() {
        let small = json!({"nodes": [{"id": "n1", "status": "up"}]});
        assert_eq!(compact_tool_output(&small.to_string(), 16_384), "nodes (1):\n  - id=n1, status=up");

        let big = format!("HEAD éà {}\nTAIL FATAL ERROR 🚀", "a\n".repeat(400));
        let cut = head_tail_truncate(&big, 300);
        assert!(cut.starts_with("HEAD éà"));
        assert!(cut.contains("head+tail preserved"));
        assert!(cut.ends_with("TAIL FATAL ERROR 🚀"));
    }
}
