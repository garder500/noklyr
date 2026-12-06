use std::collections::BTreeMap;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use hmac::{Hmac, Mac};
use quick_xml::events::Event;
use quick_xml::Reader;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use ureq::Agent;

use crate::config::SyncedS3Profile;

type HmacSha256 = Hmac<Sha256>;

const SERVICE: &str = "s3";
const ALGORITHM: &str = "AWS4-HMAC-SHA256";
const MAX_GET_BYTES: usize = 131_072; // 128 KB cap before JS filtering

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BuiltS3Uri {
    pub full_url: String,
    pub host_header: String,
    pub canonical_uri: String,
    pub canonical_query: String,
}

fn s3_agent() -> Agent {
    Agent::config_builder()
        .http_status_as_error(false)
        .timeout_global(Some(Duration::from_secs(20)))
        .build()
        .into()
}

pub fn now_amz_date() -> String {
    let secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    format_amz_date_unix(secs)
}

/// Converts Unix epoch seconds to `YYYYMMDDTHHMMSSZ` (UTC) using Howard Hinnant's civil calendar math.
pub fn format_amz_date_unix(unix_secs: u64) -> String {
    let secs_of_day = unix_secs % 86_400;
    let hour = secs_of_day / 3600;
    let minute = (secs_of_day % 3600) / 60;
    let second = secs_of_day % 60;

    let z = (unix_secs / 86_400) as i64 + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let month = mp + if mp < 10 { 3 } else { -9 };
    let year = y + if month <= 2 { 1 } else { 0 };

    format!("{year:04}{month:02}{day:02}T{hour:02}{minute:02}{second:02}Z")
}

/// RFC 3986 URI encoding required by AWS SigV4 (unreserved: A-Z a-z 0-9 - _ . ~).
pub fn aws_uri_encode(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for b in input.as_bytes() {
        let unreserved = matches!(
            b,
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~'
        );
        if unreserved {
            out.push(*b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

pub fn build_canonical_query_string(params: &[(&str, &str)]) -> String {
    if params.is_empty() {
        return String::new();
    }
    let mut encoded: Vec<(String, String)> = params
        .iter()
        .map(|(k, v)| (aws_uri_encode(k), aws_uri_encode(v)))
        .collect();
    encoded.sort();
    encoded
        .into_iter()
        .map(|(k, v)| format!("{k}={v}"))
        .collect::<Vec<_>>()
        .join("&")
}

fn parse_endpoint(raw: &str) -> Result<(&'static str, String, Option<u16>), String> {
    let trimmed = raw.trim().trim_end_matches('/');
    if trimmed.is_empty() {
        return Err("S3 endpoint cannot be empty".to_string());
    }
    let (scheme, rest) = if let Some(r) = trimmed.strip_prefix("https://") {
        ("https", r)
    } else if let Some(r) = trimmed.strip_prefix("http://") {
        ("http", r)
    } else if trimmed.contains("://") {
        return Err(format!("Unsupported S3 endpoint scheme: {trimmed}"));
    } else {
        ("https", trimmed)
    };
    let authority = rest.split('/').next().unwrap_or(rest).trim();
    if authority.is_empty() {
        return Err(format!("Invalid S3 endpoint: {trimmed}"));
    }
    if let Some((host, port_str)) = authority.rsplit_once(':')
        && !host.contains(']')
    {
        if let Ok(port) = port_str.parse::<u16>() {
            return Ok((scheme, host.to_string(), Some(port)));
        }
    }
    Ok((scheme, authority.to_string(), None))
}

pub fn build_service_uri(
    profile: &SyncedS3Profile,
    query_params: &[(&str, &str)],
) -> Result<BuiltS3Uri, String> {
    let (scheme, base_host, port) = parse_endpoint(&profile.endpoint)?;
    let host_header = match port {
        Some(p) if !((scheme == "https" && p == 443) || (scheme == "http" && p == 80)) => {
            format!("{base_host}:{p}")
        }
        _ => base_host,
    };
    let canonical_query = build_canonical_query_string(query_params);
    let canonical_uri = "/".to_string();
    let full_url = if canonical_query.is_empty() {
        format!("{scheme}://{host_header}/")
    } else {
        format!("{scheme}://{host_header}/?{canonical_query}")
    };
    Ok(BuiltS3Uri {
        full_url,
        host_header,
        canonical_uri,
        canonical_query,
    })
}

pub fn build_object_uri_for(
    profile: &SyncedS3Profile,
    bucket_override: Option<&str>,
    object_key: Option<&str>,
    query_params: &[(&str, &str)],
) -> Result<BuiltS3Uri, String> {
    let effective_bucket = bucket_override
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| profile.bucket.trim());
    if effective_bucket.is_empty() {
        return Err(
            "S3 bucket name is required (profile is in discovery mode; specify 'bucket')."
                .to_string(),
        );
    }

    let (scheme, base_host, port) = parse_endpoint(&profile.endpoint)?;
    let encoded_key = match object_key {
        Some(k) if !k.is_empty() => k
            .split('/')
            .map(aws_uri_encode)
            .collect::<Vec<_>>()
            .join("/"),
        _ => String::new(),
    };

    let (req_host, path) = if profile.path_style {
        let bucket_seg = aws_uri_encode(effective_bucket);
        let p = if encoded_key.is_empty() {
            format!("/{bucket_seg}")
        } else {
            format!("/{bucket_seg}/{encoded_key}")
        };
        (base_host, p)
    } else {
        let h = format!("{effective_bucket}.{base_host}");
        let p = if encoded_key.is_empty() {
            "/".to_string()
        } else {
            format!("/{encoded_key}")
        };
        (h, p)
    };

    let host_header = match port {
        Some(p) if !((scheme == "https" && p == 443) || (scheme == "http" && p == 80)) => {
            format!("{req_host}:{p}")
        }
        _ => req_host,
    };

    let canonical_query = build_canonical_query_string(query_params);
    let canonical_uri = if path.is_empty() {
        "/".to_string()
    } else {
        path
    };
    let full_url = if canonical_query.is_empty() {
        format!("{scheme}://{host_header}{canonical_uri}")
    } else {
        format!("{scheme}://{host_header}{canonical_uri}?{canonical_query}")
    };

    Ok(BuiltS3Uri {
        full_url,
        host_header,
        canonical_uri,
        canonical_query,
    })
}

pub fn build_object_uri(
    profile: &SyncedS3Profile,
    object_key: Option<&str>,
    query_params: &[(&str, &str)],
) -> Result<BuiltS3Uri, String> {
    build_object_uri_for(profile, None, object_key, query_params)
}

fn hex_lower(bytes: &[u8]) -> String {
    let mut s = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        s.push_str(&format!("{b:02x}"));
    }
    s
}

fn sha256_hex(data: &[u8]) -> String {
    hex_lower(&Sha256::digest(data))
}

fn hmac_sha256(key: &[u8], data: &[u8]) -> Vec<u8> {
    let mut mac = HmacSha256::new_from_slice(key).expect("HMAC key accepts any size");
    mac.update(data);
    mac.finalize().into_bytes().to_vec()
}

pub fn sign_headers(
    profile: &SyncedS3Profile,
    method: &str,
    uri: &BuiltS3Uri,
    body: &[u8],
    content_type: Option<&str>,
    amz_date: &str,
) -> Vec<(String, String)> {
    let date_stamp = &amz_date[..8.min(amz_date.len())];
    let payload_hash = sha256_hex(body);

    let mut to_sign: BTreeMap<&str, &str> = BTreeMap::new();
    to_sign.insert("host", &uri.host_header);
    to_sign.insert("x-amz-content-sha256", &payload_hash);
    to_sign.insert("x-amz-date", amz_date);
    if let Some(ct) = content_type.filter(|s| !s.is_empty()) {
        to_sign.insert("content-type", ct);
    }

    let mut canonical_headers = String::new();
    let mut signed_keys = Vec::with_capacity(to_sign.len());
    for (k, v) in &to_sign {
        canonical_headers.push_str(k);
        canonical_headers.push(':');
        canonical_headers.push_str(v.trim());
        canonical_headers.push('\n');
        signed_keys.push(*k);
    }
    let signed_headers = signed_keys.join(";");

    let canonical_request = format!(
        "{}\n{}\n{}\n{}\n{}\n{}",
        method.to_ascii_uppercase(),
        uri.canonical_uri,
        uri.canonical_query,
        canonical_headers,
        signed_headers,
        payload_hash
    );

    let credential_scope = format!("{date_stamp}/{}/{SERVICE}/aws4_request", profile.region);
    let string_to_sign = format!(
        "{ALGORITHM}\n{amz_date}\n{credential_scope}\n{}",
        sha256_hex(canonical_request.as_bytes())
    );

    let k_date = hmac_sha256(
        format!("AWS4{}", profile.secret_access_key).as_bytes(),
        date_stamp.as_bytes(),
    );
    let k_region = hmac_sha256(&k_date, profile.region.as_bytes());
    let k_service = hmac_sha256(&k_region, SERVICE.as_bytes());
    let k_signing = hmac_sha256(&k_service, b"aws4_request");
    let signature = hex_lower(&hmac_sha256(&k_signing, string_to_sign.as_bytes()));

    let authorization = format!(
        "{ALGORITHM} Credential={}/{credential_scope}, SignedHeaders={signed_headers}, Signature={signature}",
        profile.access_key_id
    );

    let mut headers = vec![
        ("Host".to_string(), uri.host_header.clone()),
        ("x-amz-date".to_string(), amz_date.to_string()),
        ("x-amz-content-sha256".to_string(), payload_hash),
        ("Authorization".to_string(), authorization),
    ];
    if let Some(ct) = content_type.filter(|s| !s.is_empty()) {
        headers.push(("Content-Type".to_string(), ct.to_string()));
    }
    headers
}

pub fn s3_list_buckets(profile: &SyncedS3Profile) -> Result<Value, String> {
    let uri = build_service_uri(profile, &[])?;
    let amz_date = now_amz_date();
    let headers = sign_headers(profile, "GET", &uri, &[], None, &amz_date);

    let agent = s3_agent();
    let mut req = agent.get(&uri.full_url);
    for (k, v) in headers {
        req = req.header(&k, &v);
    }

    let mut resp = req
        .call()
        .map_err(|e| format!("S3 list_buckets failed: {e}"))?;
    let status = resp.status().as_u16();
    let body = resp
        .body_mut()
        .read_to_string()
        .map_err(|e| format!("Failed reading S3 list_buckets body: {e}"))?;

    if !(200..300).contains(&status) {
        return Err(format!("S3 HTTP {status}: {}", extract_xml_error(&body)));
    }

    let buckets = parse_list_buckets_xml(&body)?;
    Ok(json!({
        "profile": profile.label,
        "buckets": buckets,
    }))
}

pub fn s3_list_with(
    profile: &SyncedS3Profile,
    bucket_override: Option<&str>,
    prefix: &str,
    continuation_token: Option<&str>,
    max_keys: Option<u32>,
) -> Result<Value, String> {
    let resolved_bucket = bucket_override
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| profile.bucket.trim());
    let max_str = max_keys.map(|m| m.clamp(1, 1000).to_string());
    let mut params: Vec<(&str, &str)> = vec![("delimiter", "/"), ("list-type", "2")];
    if !prefix.is_empty() {
        params.push(("prefix", prefix));
    }
    if let Some(ref ms) = max_str {
        params.push(("max-keys", ms.as_str()));
    }
    if let Some(tok) = continuation_token.filter(|s| !s.trim().is_empty()) {
        params.push(("continuation-token", tok));
    }

    let uri = build_object_uri_for(profile, bucket_override, None, &params)?;
    let amz_date = now_amz_date();
    let headers = sign_headers(profile, "GET", &uri, &[], None, &amz_date);

    let agent = s3_agent();
    let mut req = agent.get(&uri.full_url);
    for (k, v) in headers {
        req = req.header(&k, &v);
    }

    let mut resp = req.call().map_err(|e| format!("S3 list failed: {e}"))?;
    let status = resp.status().as_u16();
    let body = resp
        .body_mut()
        .read_to_string()
        .map_err(|e| format!("Failed reading S3 list body: {e}"))?;

    if !(200..300).contains(&status) {
        return Err(format!("S3 HTTP {status}: {}", extract_xml_error(&body)));
    }

    let page = parse_list_objects_v2_page_xml(&body, prefix)?;
    Ok(json!({
        "bucket": resolved_bucket,
        "prefix": prefix,
        "prefixes": page.prefixes,
        "objects": page.objects,
        "is_truncated": page.is_truncated,
        "next_continuation_token": page.next_continuation_token,
    }))
}

pub fn s3_list(
    profile: &SyncedS3Profile,
    prefix: &str,
    max_keys: Option<u32>,
) -> Result<Value, String> {
    s3_list_with(profile, None, prefix, None, max_keys)
}

pub fn s3_get_with(
    profile: &SyncedS3Profile,
    bucket_override: Option<&str>,
    key: &str,
) -> Result<String, String> {
    if key.trim().is_empty() {
        return Err("key is required".to_string());
    }
    let uri = build_object_uri_for(profile, bucket_override, Some(key), &[])?;
    let amz_date = now_amz_date();
    let headers = sign_headers(profile, "GET", &uri, &[], None, &amz_date);

    let agent = s3_agent();
    let mut req = agent.get(&uri.full_url);
    for (k, v) in headers {
        req = req.header(&k, &v);
    }

    let mut resp = req.call().map_err(|e| format!("S3 get failed: {e}"))?;
    let status = resp.status().as_u16();
    let bytes = resp
        .body_mut()
        .with_config()
        .limit((MAX_GET_BYTES + 1) as u64)
        .read_to_vec()
        .map_err(|e| format!("Failed reading S3 object: {e}"))?;

    if !(200..300).contains(&status) {
        let body = String::from_utf8_lossy(&bytes);
        return Err(format!("S3 HTTP {status}: {}", extract_xml_error(&body)));
    }

    let truncated = bytes.len() > MAX_GET_BYTES;
    let slice = if truncated {
        &bytes[..MAX_GET_BYTES]
    } else {
        &bytes[..]
    };
    let text = String::from_utf8(slice.to_vec())
        .map_err(|_| format!("Object '{key}' is binary (not valid UTF-8 text)."))?;
    if truncated {
        Ok(format!(
            "{text}\n... [truncated at {MAX_GET_BYTES} bytes]"
        ))
    } else {
        Ok(text)
    }
}

pub fn s3_get(profile: &SyncedS3Profile, key: &str) -> Result<String, String> {
    s3_get_with(profile, None, key)
}

pub fn s3_put_with(
    profile: &SyncedS3Profile,
    bucket_override: Option<&str>,
    key: &str,
    content: &str,
    content_type: Option<&str>,
) -> Result<Value, String> {
    if key.trim().is_empty() {
        return Err("key is required".to_string());
    }
    let resolved_bucket = bucket_override
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| profile.bucket.trim());
    let ct = content_type
        .filter(|s| !s.trim().is_empty())
        .unwrap_or("text/plain; charset=utf-8");
    let bytes = content.as_bytes();
    let uri = build_object_uri_for(profile, bucket_override, Some(key), &[])?;
    let amz_date = now_amz_date();
    let headers = sign_headers(profile, "PUT", &uri, bytes, Some(ct), &amz_date);

    let agent = s3_agent();
    let mut req = agent.put(&uri.full_url);
    for (k, v) in headers {
        req = req.header(&k, &v);
    }

    let mut resp = req
        .send(bytes)
        .map_err(|e| format!("S3 put failed: {e}"))?;
    let status = resp.status().as_u16();
    if !(200..300).contains(&status) {
        let body = resp.body_mut().read_to_string().unwrap_or_default();
        return Err(format!("S3 HTTP {status}: {}", extract_xml_error(&body)));
    }

    Ok(json!({
        "ok": true,
        "bucket": resolved_bucket,
        "key": key,
        "bytes": bytes.len(),
    }))
}

pub fn s3_put(
    profile: &SyncedS3Profile,
    key: &str,
    content: &str,
    content_type: Option<&str>,
) -> Result<Value, String> {
    s3_put_with(profile, None, key, content, content_type)
}

pub fn s3_delete_with(
    profile: &SyncedS3Profile,
    bucket_override: Option<&str>,
    key: &str,
) -> Result<Value, String> {
    if key.trim().is_empty() {
        return Err("key is required".to_string());
    }
    let resolved_bucket = bucket_override
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| profile.bucket.trim());
    let uri = build_object_uri_for(profile, bucket_override, Some(key), &[])?;
    let amz_date = now_amz_date();
    let headers = sign_headers(profile, "DELETE", &uri, &[], None, &amz_date);

    let agent = s3_agent();
    let mut req = agent.delete(&uri.full_url);
    for (k, v) in headers {
        req = req.header(&k, &v);
    }

    let mut resp = req.call().map_err(|e| format!("S3 delete failed: {e}"))?;
    let status = resp.status().as_u16();
    if !(200..300).contains(&status) {
        let body = resp.body_mut().read_to_string().unwrap_or_default();
        return Err(format!("S3 HTTP {status}: {}", extract_xml_error(&body)));
    }

    Ok(json!({
        "ok": true,
        "bucket": resolved_bucket,
        "key": key,
    }))
}

pub fn s3_delete(profile: &SyncedS3Profile, key: &str) -> Result<Value, String> {
    s3_delete_with(profile, None, key)
}

pub struct ParsedS3ListPage {
    pub prefixes: Vec<String>,
    pub objects: Vec<Value>,
    pub is_truncated: bool,
    pub next_continuation_token: Option<String>,
}

pub fn parse_list_buckets_xml(xml: &str) -> Result<Vec<Value>, String> {
    let mut reader = Reader::from_str(xml);
    reader.config_mut().trim_text(true);
    let mut buckets = Vec::new();
    let mut in_bucket = false;
    let mut current_tag = String::new();
    let mut name = String::new();
    let mut creation_date = String::new();

    loop {
        match reader.read_event() {
            Ok(Event::Start(e)) => {
                let tag = String::from_utf8_lossy(e.local_name().as_ref()).to_string();
                if tag == "Bucket" {
                    in_bucket = true;
                    name.clear();
                    creation_date.clear();
                } else {
                    current_tag = tag;
                }
            }
            Ok(Event::Text(e)) => {
                if in_bucket {
                    let text = e
                        .unescape()
                        .map_err(|err| format!("XML text error: {err}"))?
                        .to_string();
                    match current_tag.as_str() {
                        "Name" => name = text,
                        "CreationDate" => creation_date = text,
                        _ => {}
                    }
                }
            }
            Ok(Event::End(e)) => {
                let tag = String::from_utf8_lossy(e.local_name().as_ref()).to_string();
                if tag == "Bucket" {
                    in_bucket = false;
                    if !name.is_empty() {
                        buckets.push(json!({
                            "name": name,
                            "creation_date": if creation_date.is_empty() { Value::Null } else { Value::String(creation_date.clone()) },
                        }));
                    }
                }
                current_tag.clear();
            }
            Ok(Event::Eof) => break,
            Err(e) => return Err(format!("Failed parsing ListAllMyBuckets XML: {e}")),
            _ => {}
        }
    }

    Ok(buckets)
}

pub fn parse_list_objects_v2_page_xml(
    xml: &str,
    current_prefix: &str,
) -> Result<ParsedS3ListPage, String> {
    let mut reader = Reader::from_str(xml);
    reader.config_mut().trim_text(true);

    let mut prefixes = Vec::new();
    let mut objects = Vec::new();
    let mut is_truncated = false;
    let mut next_token: Option<String> = None;

    let mut in_common_prefixes = false;
    let mut in_contents = false;
    let mut current_tag = String::new();

    let mut obj_key = String::new();
    let mut obj_size: u64 = 0;
    let mut obj_modified = String::new();
    let mut obj_etag = String::new();

    loop {
        match reader.read_event() {
            Ok(Event::Start(e)) => {
                let name = String::from_utf8_lossy(e.local_name().as_ref()).to_string();
                match name.as_str() {
                    "CommonPrefixes" => in_common_prefixes = true,
                    "Contents" => {
                        in_contents = true;
                        obj_key.clear();
                        obj_size = 0;
                        obj_modified.clear();
                        obj_etag.clear();
                    }
                    _ => current_tag = name,
                }
            }
            Ok(Event::Text(e)) => {
                let text = e
                    .unescape()
                    .map_err(|err| format!("XML text error: {err}"))?
                    .to_string();
                if in_common_prefixes && current_tag == "Prefix" {
                    if !text.is_empty() && text != current_prefix {
                        prefixes.push(text);
                    }
                } else if in_contents {
                    match current_tag.as_str() {
                        "Key" => obj_key = text,
                        "Size" => obj_size = text.parse::<u64>().unwrap_or(0),
                        "LastModified" => obj_modified = text,
                        "ETag" => obj_etag = text.trim_matches('"').to_string(),
                        _ => {}
                    }
                } else {
                    match current_tag.as_str() {
                        "IsTruncated" => {
                            is_truncated = text.trim().eq_ignore_ascii_case("true");
                        }
                        "NextContinuationToken" if !text.trim().is_empty() => {
                            next_token = Some(text);
                        }
                        _ => {}
                    }
                }
            }
            Ok(Event::End(e)) => {
                let name = String::from_utf8_lossy(e.local_name().as_ref()).to_string();
                match name.as_str() {
                    "CommonPrefixes" => in_common_prefixes = false,
                    "Contents" => {
                        in_contents = false;
                        if !obj_key.is_empty() && obj_key != current_prefix {
                            objects.push(json!({
                                "key": obj_key,
                                "size": obj_size,
                                "last_modified": obj_modified,
                                "etag": obj_etag,
                            }));
                        }
                    }
                    _ => {}
                }
                current_tag.clear();
            }
            Ok(Event::Eof) => break,
            Err(e) => return Err(format!("Failed parsing S3 XML: {e}")),
            _ => {}
        }
    }

    Ok(ParsedS3ListPage {
        prefixes,
        objects,
        is_truncated,
        next_continuation_token: if is_truncated { next_token } else { None },
    })
}

#[allow(dead_code)]
pub fn parse_list_objects_v2_xml(
    xml: &str,
    current_prefix: &str,
) -> Result<(Vec<String>, Vec<Value>), String> {
    let page = parse_list_objects_v2_page_xml(xml, current_prefix)?;
    Ok((page.prefixes, page.objects))
}

fn extract_xml_error(body: &str) -> String {
    let mut reader = Reader::from_str(body);
    reader.config_mut().trim_text(true);
    let mut current_tag = String::new();
    let mut code = String::new();
    let mut msg = String::new();
    loop {
        match reader.read_event() {
            Ok(Event::Start(e)) => {
                current_tag = String::from_utf8_lossy(e.local_name().as_ref()).to_string();
            }
            Ok(Event::Text(e)) => {
                if let Ok(t) = e.unescape() {
                    if current_tag == "Code" {
                        code = t.to_string();
                    } else if current_tag == "Message" {
                        msg = t.to_string();
                    }
                }
            }
            Ok(Event::End(_)) => current_tag.clear(),
            Ok(Event::Eof) | Err(_) => break,
            _ => {}
        }
    }
    match (code.is_empty(), msg.is_empty()) {
        (false, false) => format!("{code}: {msg}"),
        (true, false) => msg,
        (false, true) => code,
        (true, true) => body.chars().take(240).collect(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::ToolPolicy;
    use std::collections::HashMap;
    use std::thread;
    use tiny_http::{Response, Server, StatusCode};

    fn sample_profile(endpoint: &str, path_style: bool) -> SyncedS3Profile {
        SyncedS3Profile {
            id: "s3-1".to_string(),
            label: "backups".to_string(),
            endpoint: endpoint.to_string(),
            region: "eu-west-3".to_string(),
            bucket: "my-bucket".to_string(),
            access_key_id: "AKIAIOSFODNN7EXAMPLE".to_string(),
            secret_access_key: "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY".to_string(),
            path_style,
            policies: HashMap::from([
                ("s3.list".to_string(), ToolPolicy::Auto),
                ("s3.get".to_string(), ToolPolicy::Auto),
                ("s3.put".to_string(), ToolPolicy::Auto),
                ("s3.delete".to_string(), ToolPolicy::Auto),
            ]),
        }
    }

    #[test]
    fn builds_path_style_and_vhost_uris_and_deterministic_sigv4() {
        assert_eq!(format_amz_date_unix(1_796_390_400), "20261204T132000Z");

        let path_p = sample_profile("http://127.0.0.1:9000", true);
        let built = build_object_uri(&path_p, Some("logs/app 1.log"), &[("list-type", "2")]).unwrap();
        assert_eq!(
            built.full_url,
            "http://127.0.0.1:9000/my-bucket/logs/app%201.log?list-type=2"
        );
        assert_eq!(built.host_header, "127.0.0.1:9000");

        let headers1 = sign_headers(&path_p, "GET", &built, &[], None, "20261204T132000Z");
        let headers2 = sign_headers(&path_p, "GET", &built, &[], None, "20261204T132000Z");
        assert_eq!(headers1, headers2);
        let auth = headers1
            .iter()
            .find(|(k, _)| k == "Authorization")
            .map(|(_, v)| v.as_str())
            .unwrap();
        assert!(auth.starts_with("AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20261204/eu-west-3/s3/aws4_request"));

        let vhost_p = sample_profile("https://s3.eu-west-3.amazonaws.com", false);
        let v_uri = build_object_uri(&vhost_p, Some("cfg.yaml"), &[]).unwrap();
        assert_eq!(v_uri.full_url, "https://my-bucket.s3.eu-west-3.amazonaws.com/cfg.yaml");
    }

    #[test]
    fn executes_s3_list_put_get_delete_against_mock_http_server() {
        let server = Server::http("127.0.0.1:0").unwrap();
        let addr = server.server_addr().to_ip().unwrap();
        let endpoint = format!("http://{addr}");

        let handle = thread::spawn(move || {
            for _ in 0..4 {
                let mut req = server.recv().unwrap();
                let auth = req
                    .headers()
                    .iter()
                    .find(|h| h.field.equiv("Authorization"))
                    .map(|h| h.value.as_str().to_string())
                    .unwrap_or_default();
                assert!(auth.contains("AWS4-HMAC-SHA256"));

                let method = req.method().as_str().to_string();
                let url = req.url().to_string();
                match (method.as_str(), url.as_str()) {
                    ("PUT", "/my-bucket/hello.txt") => {
                        let mut body = String::new();
                        req.as_reader().read_to_string(&mut body).unwrap();
                        assert_eq!(body, "hello from rust s3");
                        let _ = req.respond(Response::from_string("").with_status_code(StatusCode(200)));
                    }
                    ("GET", u) if u.starts_with("/my-bucket?") && u.contains("list-type=2") => {
                        let xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<ListBucketResult>
  <CommonPrefixes><Prefix>logs/</Prefix></CommonPrefixes>
  <Contents>
    <Key>hello.txt</Key>
    <LastModified>2026-12-04T13:20:00Z</LastModified>
    <ETag>"abc123"</ETag>
    <Size>18</Size>
  </Contents>
</ListBucketResult>"#;
                        let _ = req.respond(Response::from_string(xml).with_status_code(StatusCode(200)));
                    }
                    ("GET", "/my-bucket/hello.txt") => {
                        let _ = req.respond(
                            Response::from_string("hello from rust s3").with_status_code(StatusCode(200)),
                        );
                    }
                    ("DELETE", "/my-bucket/hello.txt") => {
                        let _ = req.respond(Response::from_string("").with_status_code(StatusCode(204)));
                    }
                    other => panic!("Unexpected S3 request: {other:?}"),
                }
            }
        });

        let profile = sample_profile(&endpoint, true);
        let put_res = s3_put(&profile, "hello.txt", "hello from rust s3", None).unwrap();
        assert_eq!(put_res["ok"], true);
        assert_eq!(put_res["bytes"], 18);

        let list_res = s3_list(&profile, "", Some(50)).unwrap();
        assert_eq!(list_res["prefixes"][0], "logs/");
        assert_eq!(list_res["objects"][0]["key"], "hello.txt");
        assert_eq!(list_res["objects"][0]["size"], 18);

        let get_res = s3_get(&profile, "hello.txt").unwrap();
        assert_eq!(get_res, "hello from rust s3");

        let del_res = s3_delete(&profile, "hello.txt").unwrap();
        assert_eq!(del_res["ok"], true);

        handle.join().unwrap();
    }

    #[test]
    fn builds_service_uri_and_discovers_buckets() {
        let server = Server::http("127.0.0.1:0").unwrap();
        let addr = server.server_addr().to_ip().unwrap();
        let endpoint = format!("http://{addr}");

        let mut discovery_profile = sample_profile(&endpoint, true);
        discovery_profile.bucket = String::new();

        let service_uri = build_service_uri(&discovery_profile, &[]).unwrap();
        assert_eq!(service_uri.full_url, format!("{endpoint}/"));
        assert!(build_object_uri_for(&discovery_profile, None, None, &[]).is_err());

        let handle = thread::spawn(move || {
            let req = server.recv().unwrap();
            assert_eq!(req.method().as_str(), "GET");
            assert_eq!(req.url(), "/");
            let xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<ListAllMyBucketsResult>
  <Buckets>
    <Bucket><Name>alpha</Name><CreationDate>2026-12-01T00:00:00Z</CreationDate></Bucket>
    <Bucket><Name>beta</Name></Bucket>
  </Buckets>
</ListAllMyBucketsResult>"#;
            let _ = req.respond(Response::from_string(xml).with_status_code(StatusCode(200)));
        });

        let res = s3_list_buckets(&discovery_profile).unwrap();
        assert_eq!(res["buckets"][0]["name"], "alpha");
        assert_eq!(res["buckets"][1]["name"], "beta");
        handle.join().unwrap();
    }
}
