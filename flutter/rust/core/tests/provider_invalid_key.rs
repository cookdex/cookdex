use cookdex_core::{provider, services::Error};
use serde_json::json;

#[test]
fn invalid_key_recorded_array_and_object_are_credentials() {
    let bytes = include_bytes!("../../../test/fixtures/gemini_invalid_key_400.json");
    let value: serde_json::Value = serde_json::from_slice(bytes).unwrap();
    for body in [bytes.to_vec(), serde_json::to_vec(&value[0]).unwrap()] {
        assert!(matches!(
            provider::status_error(400, &body),
            Error::Credentials
        ));
        assert!(matches!(
            provider::status_error(503, &body),
            Error::Transport
        ));
    }
}

#[test]
fn invalid_key_mapping_preserves_unrelated_statuses_and_bad_requests() {
    for body in [
        b"not json".to_vec(),
        b"[]".to_vec(),
        serde_json::to_vec(
            &json!({"error":{"code":400,"message":"Recipe mentions API keys and credentials"}}),
        )
        .unwrap(),
        serde_json::to_vec(&json!([{"error":{"details":[{"reason":"INVALID_ARGUMENT"}]}}]))
            .unwrap(),
        serde_json::to_vec(&json!([{"error":{"details":[{"reason":"API_KEY_INVALID"}]}},{}]))
            .unwrap(),
    ] {
        assert!(matches!(
            provider::status_error(400, &body),
            Error::Transport
        ));
    }
    for status in [401, 403, 404] {
        assert!(matches!(
            provider::status_error(status, b""),
            Error::Credentials
        ));
    }
    assert!(matches!(provider::status_error(429, b""), Error::Quota));
}
