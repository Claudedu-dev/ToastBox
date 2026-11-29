#!/usr/bin/env bats

load helper

setup() {
  load_toastbox
  sample_node
  OUT_VLESS=1
  OUT_SS=1
}

q() { jq -r "$1" <<<"$output"; }

@test "vless_link carries every REALITY parameter" {
  run vless_link
  [ "$output" = "vless://5783a3e7-e373-51cd-8642-c83782b807c5@203.0.113.10:443?encryption=none&flow=xtls-rprx-vision&security=reality&sni=www.example.com&fp=chrome&pbk=jNXHt1yRo0vDuchQlIP6Z0ZvjT3KtzVI-T4E7RoLJS0&sid=0123456789abcdef&type=tcp&headerType=none#ToastBox-vless" ]
}

@test "ss_link is SIP002 with a percent-encoded plain user info" {
  run ss_link
  [ "$output" = "ss://2022-blake3-aes-128-gcm:8JCsPssfgS8tiRwiMlhARg%3D%3D@203.0.113.10:28443#ToastBox-ss" ]
}

@test "ss_link escapes + and / in the key" {
  CFG_SS_PASSWORD="ab+/cd+/ef+/gh+/ij+/kg=="
  run ss_link
  [[ "$output" == "ss://2022-blake3-aes-128-gcm:ab%2B%2Fcd%2B%2Fef%2B%2Fgh%2B%2Fij%2B%2Fkg%3D%3D@"* ]]
}

@test "links bracket IPv6 addresses and encode the node name" {
  CFG_SERVER_ADDR="2001:db8::1"
  CFG_NODE_NAME="东京 #1"
  run vless_link
  [[ "$output" == *"@[2001:db8::1]:443?"* ]]
  [[ "$output" == *"#%E4%B8%9C%E4%BA%AC%20%231-vless" ]]
  run ss_link
  [[ "$output" == *"@[2001:db8::1]:28443#"* ]]
}

@test "xray client config mirrors the server parameters" {
  run client_xray_json
  [ "$status" -eq 0 ]
  [ "$(q '.inbounds[0].protocol')" = "socks" ]
  [ "$(q '.inbounds[0].listen')" = "127.0.0.1" ]
  [ "$(q '.outbounds[0].protocol')" = "vless" ]
  [ "$(q '.outbounds[0].settings.address')" = "203.0.113.10" ]
  [ "$(q '.outbounds[0].settings.port')" = "443" ]
  [ "$(q '.outbounds[0].settings.id')" = "$CFG_VLESS_UUID" ]
  [ "$(q '.outbounds[0].settings.encryption')" = "none" ]
  [ "$(q '.outbounds[0].settings.flow')" = "xtls-rprx-vision" ]
  [ "$(q '.outbounds[0].streamSettings.method')" = "raw" ]
  [ "$(q '.outbounds[0].streamSettings.security')" = "reality" ]
  [ "$(q '.outbounds[0].streamSettings.realitySettings.serverName')" = "www.example.com" ]
  [ "$(q '.outbounds[0].streamSettings.realitySettings.password')" = "$CFG_REALITY_PUBLIC_KEY" ]
  [ "$(q '.outbounds[0].streamSettings.realitySettings.shortId')" = "0123456789abcdef" ]
  [ "$(q '.outbounds[0].streamSettings.realitySettings.fingerprint')" = "chrome" ]
  [ "$(q '.outbounds[1].protocol')" = "shadowsocks" ]
  [ "$(q '.outbounds[1].settings.port')" = "28443" ]
  [ "$(q '.outbounds[1].settings.password')" = "8JCsPssfgS8tiRwiMlhARg==" ]
}

@test "sing-box client config mirrors the server parameters" {
  run client_singbox_json
  [ "$status" -eq 0 ]
  [ "$(q '.inbounds[0].type')" = "mixed" ]
  [ "$(q '.outbounds[0].type')" = "vless" ]
  [ "$(q '.outbounds[0].server')" = "203.0.113.10" ]
  [ "$(q '.outbounds[0].server_port')" = "443" ]
  [ "$(q '.outbounds[0].uuid')" = "$CFG_VLESS_UUID" ]
  [ "$(q '.outbounds[0].flow')" = "xtls-rprx-vision" ]
  [ "$(q '.outbounds[0].tls.server_name')" = "www.example.com" ]
  [ "$(q '.outbounds[0].tls.utls.enabled')" = "true" ]
  [ "$(q '.outbounds[0].tls.reality.public_key')" = "$CFG_REALITY_PUBLIC_KEY" ]
  [ "$(q '.outbounds[0].tls.reality.short_id')" = "0123456789abcdef" ]
  [ "$(q '.outbounds[1].type')" = "shadowsocks" ]
  [ "$(q '.outbounds[1].method')" = "2022-blake3-aes-128-gcm" ]
  [ "$(q '.route.final')" = "vless-reality" ]
}

@test "client configs never contain the REALITY private key" {
  run client_xray_json
  [[ "$output" != *"$CFG_REALITY_PRIVATE_KEY"* ]]
  run client_singbox_json
  [[ "$output" != *"$CFG_REALITY_PRIVATE_KEY"* ]]
}

@test "a Shadowsocks-only client config routes through Shadowsocks" {
  OUT_VLESS=0
  run client_singbox_json
  [ "$(q '[.outbounds[].type] | join(",")')" = "shadowsocks" ]
  [ "$(q '.route.final')" = "ss-2022" ]
  run client_xray_json
  [ "$(q '[.outbounds[].protocol] | join(",")')" = "shadowsocks" ]
}

@test "show_json exposes the node and its links" {
  run show_json
  [ "$status" -eq 0 ]
  [ "$(q '.core')" = "xray" ]
  [ "$(q '.vless.port')" = "443" ]
  [ "$(q '.links.vless')" = "$(vless_link)" ]
  [ "$(q '.links.ss')" = "$(ss_link)" ]
  [ "$(q '.toastbox_version')" = "$TB_VERSION" ]
  # The public key is what clients need; the private key never leaves.
  [ "$(q '.vless.public_key')" = "$CFG_REALITY_PUBLIC_KEY" ]
  [ "$(q '.vless | has("private_key")')" = "false" ]
  [[ "$output" != *"$CFG_REALITY_PRIVATE_KEY"* ]]
}

@test "select_output_protocols honours --protocols" {
  select_output_protocols
  [ "$OUT_VLESS$OUT_SS" = "11" ]
  OPT_PROTOCOLS="ss"
  select_output_protocols
  [ "$OUT_VLESS$OUT_SS" = "01" ]
}

@test "select_output_protocols rejects a protocol the node does not run" {
  CFG_SS=0
  OPT_PROTOCOLS="ss"
  run select_output_protocols
  [ "$status" -ne 0 ]
  [[ "$output" == *"not enabled"* ]]
}

@test "hy2_link formats self-signed, files, salamander and IPv6 correctly" {
  sample_hy2
  run hy2_link
  [ "$status" -eq 0 ]
  [ "$output" = "hysteria2://hy2-secret-password@203.0.113.10:443/?obfs=salamander&obfs-password=obfs-secret-password&insecure=1&pinSHA256=${CFG_HY2_CERT_SHA256}&sni=hy2.example.com#ToastBox-hy2" ]

  CFG_SERVER_ADDR="2001:db8::1"
  CFG_HY2_TLS="files"
  CFG_HY2_OBFS="none"
  run hy2_link
  [ "$output" = "hysteria2://hy2-secret-password@[2001:db8::1]:443/?sni=hy2.example.com#ToastBox-hy2" ]
}

@test "client configs handle Hysteria 2 trust modes and default outbound priority" {
  sample_hy2
  OUT_VLESS=1
  OUT_SS=1
  OUT_HY2=1

  run client_xray_json
  [ "$status" -eq 0 ]
  [ "$(q '.outbounds[0].tag')" = "vless-reality" ]
  [ "$(q '.outbounds[2].protocol')" = "hysteria" ]
  [ "$(q '.outbounds[2].streamSettings.method')" = "hysteria" ]
  [ "$(q '.outbounds[2].streamSettings.tlsSettings.pinnedPeerCertSha256')" = "$CFG_HY2_CERT_SHA256" ]
  [ "$(q '.outbounds[2].streamSettings.tlsSettings | has("useSystemCA")')" = "false" ]
  [ "$(q '.outbounds[2].streamSettings.hysteriaSettings.auth')" = "hy2-secret-password" ]
  [ "$(q '.outbounds[2].streamSettings.finalmask.udp[0].type')" = "salamander" ]
  [[ "$output" != *"$CFG_HY2_KEY"* ]]

  run client_singbox_json
  [ "$status" -eq 0 ]
  [ "$(q '.outbounds[2].type')" = "hysteria2" ]
  [ "$(q '.outbounds[2].tls.certificate[0]')" = "-----BEGIN CERTIFICATE-----" ]
  [ "$(q '.outbounds[2].obfs.password')" = "obfs-secret-password" ]
  [ "$(q '.route.final')" = "vless-reality" ]
  [[ "$output" != *"$CFG_HY2_KEY"* ]]

  # Hy2-only export updates sing-box route.final and matches official hysteria2 format.
  OUT_VLESS=0
  OUT_SS=0
  run client_singbox_json
  [ "$(q '.route.final')" = "hysteria2" ]

  run client_hysteria2_json
  [ "$status" -eq 0 ]
  [ "$(q '.server')" = "203.0.113.10:443" ]
  [ "$(q '.auth')" = "hy2-secret-password" ]
  [ "$(q '.socks5.listen')" = "127.0.0.1:1080" ]
  [ "$(q '.tls.insecure')" = "true" ]
  [ "$(q '.tls.pinSHA256')" = "$CFG_HY2_CERT_SHA256" ]
  [ "$(q '.tls.sni')" = "hy2.example.com" ]
  [ "$(q '.obfs.type')" = "salamander" ]
  [ "$(q '.obfs.salamander.password')" = "obfs-secret-password" ]

  # files mode uses system CA verification (no insecure / pinSHA256 / inline cert).
  CFG_HY2_TLS="files"
  CFG_HY2_OBFS="none"
  run client_hysteria2_json
  [ "$(q '.tls | has("insecure")')" = "false" ]
  [ "$(q '.tls | has("pinSHA256")')" = "false" ]
  [ "$(q '. | has("obfs")')" = "false" ]
  run client_xray_json
  [ "$(q '.outbounds[0].streamSettings.tlsSettings | has("pinnedPeerCertSha256")')" = "false" ]
  [ "$(q '.outbounds[0].streamSettings.tlsSettings.useSystemCA')" = "true" ]
  run client_singbox_json
  [ "$(q '.outbounds[0].tls | has("certificate")')" = "false" ]

  OUT_HY2=0
  run client_hysteria2_json
  [ "$status" -ne 0 ]
}

@test "show_json includes hy2 link and excludes hy2 private key" {
  sample_hy2
  OUT_HY2=1
  run show_json
  [ "$status" -eq 0 ]
  [ "$(q '.links.hy2')" = "$(hy2_link)" ]
  [ "$(q '.hy2 | has("key")')" = "false" ]
  [[ "$output" != *"$CFG_HY2_KEY"* ]]
}

@test "show_json honours --protocols and strips unselected and disabled credentials" {
  sample_hy2
  sample_xhttp
  CFG_XHTTP_WS=1
  CFG_HY2_KEY_FILE="/etc/letsencrypt/live/ex/privkey.pem"
  CFG_XHTTP_KEY_FILE="/etc/letsencrypt/live/ex/privkey.pem"

  OPT_PROTOCOLS="xhttp"
  select_output_protocols
  run show_json
  [ "$status" -eq 0 ]
  [ "$(q '.links | keys | join(",")')" = "xhttp,xhttp_ws" ]
  [ "$(q '.xhttp.uuid')" = "$CFG_XHTTP_UUID" ]
  [ "$(q 'has("vless")')" = "false" ]
  [ "$(q 'has("ss")')" = "false" ]
  [ "$(q 'has("hy2")')" = "false" ]
  [[ "$output" != *"$CFG_SS_PASSWORD"* ]]
  [[ "$output" != *"$CFG_VLESS_UUID"* ]]
  [[ "$output" != *"$CFG_HY2_PASSWORD"* ]]
  [[ "$output" != *"$CFG_HY2_OBFS_PASSWORD"* ]]
  [[ "$output" != *"privkey.pem"* ]]

  OPT_PROTOCOLS=""
  CFG_VLESS=0
  CFG_SS=0
  select_output_protocols
  run show_json
  [ "$status" -eq 0 ]
  [ "$(q '.vless.enabled')" = "false" ]
  [ "$(q '.ss.enabled')" = "false" ]
  [ "$(q '.vless | keys | join(",")')" = "enabled" ]
  [ "$(q '.ss | keys | join(",")')" = "enabled" ]
  [[ "$output" != *"$CFG_SS_PASSWORD"* ]]
  [[ "$output" != *"$CFG_VLESS_UUID"* ]]
}

@test "port hopping renders across URI and Xray / sing-box / Hysteria 2 client JSON" {
  sample_hy2
  OUT_VLESS=0
  OUT_SS=0
  OUT_HY2=1
  CFG_HY2_TLS="files"
  CFG_HY2_OBFS="salamander"
  CFG_HY2_HOP_PORTS="20000-20100,30000"
  CFG_HY2_HOP_INTERVAL_MIN=30
  CFG_HY2_HOP_INTERVAL_MAX=30

  # URI preserves multi-port syntax verbatim and brackets IPv6.
  CFG_HY2_PASSWORD="p@ss word/+"
  CFG_NODE_NAME="Node #1"
  run hy2_link
  [ "$status" -eq 0 ]
  [ "$output" = "hysteria2://p%40ss%20word%2F%2B@203.0.113.10:20000-20100,30000/?obfs=salamander&obfs-password=obfs-secret-password&sni=hy2.example.com#Node%20%231-hy2" ]

  CFG_SERVER_ADDR="2001:db8::1"
  run hy2_link
  [[ "$output" == "hysteria2://p%40ss%20word%2F%2B@[2001:db8::1]:20000-20100,30000/"* ]]

  CFG_SERVER_ADDR="203.0.113.10"
  CFG_HY2_PASSWORD="hy2-secret-password"

  # Xray fixed interval + salamander ordering ([salamander, udphop]).
  run client_xray_json
  [ "$status" -eq 0 ]
  [ "$(q '.outbounds[0].streamSettings.finalmask.udp | length')" = "2" ]
  [ "$(q '.outbounds[0].streamSettings.finalmask.udp[0].type')" = "salamander" ]
  [ "$(q '.outbounds[0].streamSettings.finalmask.udp[1].type')" = "udphop" ]
  [ "$(q '.outbounds[0].streamSettings.finalmask.udp[1].settings.mode')" = "intervallocal,intervalremote" ]
  [ "$(q '.outbounds[0].streamSettings.finalmask.udp[1].settings.interval')" = "30" ]
  [ "$(q '.outbounds[0].streamSettings.finalmask.udp[1].settings.remotePorts')" = "20000-20100,30000" ]

  # sing-box fixed interval: colon ranges including single port, omits server_port.
  run client_singbox_json
  [ "$status" -eq 0 ]
  [ "$(q '.outbounds[0] | has("server_port")')" = "false" ]
  [ "$(q '.outbounds[0].server_ports | join(",")')" = "20000:20100,30000:30000" ]
  [ "$(q '.outbounds[0].hop_interval')" = "30s" ]
  [ "$(q '.outbounds[0] | has("hop_interval_max")')" = "false" ]

  # Official Hysteria fixed interval uses hopInterval only.
  run client_hysteria2_json
  [ "$status" -eq 0 ]
  [ "$(q '.server')" = "203.0.113.10:20000-20100,30000" ]
  [ "$(q '.transport.udp.hopInterval')" = "30s" ]
  [ "$(q '.transport.udp | has("minHopInterval")')" = "false" ]
  [ "$(q '.transport.udp | has("maxHopInterval")')" = "false" ]

  # Random interval without salamander across all three clients.
  CFG_HY2_OBFS="none"
  CFG_HY2_HOP_INTERVAL_MIN=15
  CFG_HY2_HOP_INTERVAL_MAX=45

  run client_xray_json
  [ "$status" -eq 0 ]
  [ "$(q '.outbounds[0].streamSettings.finalmask.udp | length')" = "1" ]
  [ "$(q '.outbounds[0].streamSettings.finalmask.udp[0].type')" = "udphop" ]
  [ "$(q '.outbounds[0].streamSettings.finalmask.udp[0].settings.interval')" = "15-45" ]

  run client_singbox_json
  [ "$status" -eq 0 ]
  [ "$(q '.outbounds[0].hop_interval')" = "15s" ]
  [ "$(q '.outbounds[0].hop_interval_max')" = "45s" ]

  run client_hysteria2_json
  [ "$status" -eq 0 ]
  [ "$(q '.transport.udp | has("hopInterval")')" = "false" ]
  [ "$(q '.transport.udp.minHopInterval')" = "15s" ]
  [ "$(q '.transport.udp.maxHopInterval')" = "45s" ]
}
