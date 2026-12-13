#!/bin/sh
set -e

# Build arguments positionally so that values containing spaces
# (e.g. paths or comma-separated lists) stay single arguments.
set -- --config-dir /config --foreground "$@"

if [ -n "$TRANSMISSION_WATCH_DIR" ]; then
    set -- "$@" --watch-dir "$TRANSMISSION_WATCH_DIR"
fi

if [ -n "$TRANSMISSION_DOWNLOAD_DIR" ]; then
    set -- "$@" --download-dir "$TRANSMISSION_DOWNLOAD_DIR"
fi

if [ -n "$WHITELIST" ]; then
    set -- "$@" --allowed "$WHITELIST"
fi

if [ -n "$PEERPORT" ]; then
    case "$PEERPORT" in
        *[!0-9]*)
            echo "entrypoint: PEERPORT='$PEERPORT' is not a number; ignoring" >&2
            PEERPORT=
            ;;
        *)
            # awk avoids octal interpretation of values with leading zeros
            if awk -v p="$PEERPORT" 'BEGIN { exit !(p >= 1 && p <= 65535) }'; then
                set -- "$@" --peerport "$PEERPORT"
            else
                echo "entrypoint: PEERPORT='$PEERPORT' is out of range 1-65535; ignoring" >&2
                PEERPORT=
            fi
            ;;
    esac
fi

if [ -n "$USER" ] && [ -z "$PASS" ]; then
    echo "entrypoint: USER is set but PASS is empty; RPC authentication will not be enabled" >&2
fi

if [ -n "$PASS" ] && [ -z "$USER" ]; then
    echo "entrypoint: PASS is set but USER is empty; RPC authentication will not be enabled" >&2
fi

if [ -n "$HOST_WHITELIST" ] || [ -n "$UMASK" ] || [ -n "$PEERPORT" ] || ( [ -n "$USER" ] && [ -n "$PASS" ] ); then

    if [ ! -f /config/settings.json ]; then
        transmission-daemon --config-dir /config --dump-settings > /config/settings.json
    fi

    TMP_SETTINGS=$(mktemp)
    cp /config/settings.json "$TMP_SETTINGS"

    # --dump-settings uses underscore key names (rpc_username) while a
    # daemon-written settings.json uses hyphen names (rpc-username).
    # Remove the underscore twins of the keys set below, otherwise the
    # file ends up with both variants and the daemon loader can pick
    # the stale underscore value (e.g. authentication stays disabled
    # on a fresh config despite USER/PASS being set).
    if [ -n "$USER" ] && [ -n "$PASS" ]; then
        jq --arg user "$USER" --arg pass "$PASS" \
            'del(.rpc_authentication_required) | del(.rpc_username) | del(.rpc_password)
             | .["rpc-authentication-required"] = true
             | .["rpc-username"] = $user
             | .["rpc-password"] = $pass' \
            "$TMP_SETTINGS" > "${TMP_SETTINGS}.tmp" && mv "${TMP_SETTINGS}.tmp" "$TMP_SETTINGS"
    fi

    if [ -n "$HOST_WHITELIST" ]; then
        jq --arg hw "$HOST_WHITELIST" \
           'del(.rpc_host_whitelist_enabled) | del(.rpc_host_whitelist)
            | .["rpc-host-whitelist-enabled"] = true
            | .["rpc-host-whitelist"] = $hw' \
           "$TMP_SETTINGS" > "${TMP_SETTINGS}.tmp" && mv "${TMP_SETTINGS}.tmp" "$TMP_SETTINGS"
    fi

    if [ -n "$UMASK" ]; then
        case "$UMASK" in
            *[!0-7]*)
                echo "entrypoint: UMASK='$UMASK' is not an octal number (e.g. 022); ignoring" >&2
                ;;
            *)
                # Settings store umask as an octal string
                # ("022"). Writing it as a number via tonumber would
                # turn 022 into decimal 22, read back by the daemon
                # as octal 026 -- so pass the string through unchanged.
                jq --arg umask "$UMASK" \
                   '.["umask"] = $umask' \
                   "$TMP_SETTINGS" > "${TMP_SETTINGS}.tmp" && mv "${TMP_SETTINGS}.tmp" "$TMP_SETTINGS"
                ;;
        esac
    fi

    if [ -n "$PEERPORT" ]; then
        # A fixed peer port only takes effect if random port selection
        # on start is disabled: with peer-port-random-on-start=true the
        # daemon ignores peer-port (also when passed via --peerport CLI)
        # and picks a random port from the configured range instead.
        jq --arg peerport "$PEERPORT" \
           'del(.peer_port) | del(.peer_port_random_on_start)
            | .["peer-port"] = ($peerport | tonumber)
            | .["peer-port-random-on-start"] = false' \
           "$TMP_SETTINGS" > "${TMP_SETTINGS}.tmp" && mv "${TMP_SETTINGS}.tmp" "$TMP_SETTINGS"
    fi

    mv "$TMP_SETTINGS" /config/settings.json
fi

exec transmission-daemon "$@"
