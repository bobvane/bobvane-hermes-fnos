#!/bin/bash
# Shared helpers for hermes-fnos lifecycle scripts. Sourced, not executed.
set -u

TRIM_PKGVAR="${TRIM_PKGVAR:-/var/apps/hermes/var}"
TRIM_APPDEST="${TRIM_APPDEST:-/var/apps/hermes/target}"
LOG_FILE="${TRIM_PKGVAR}/app.log"
PID_FILE="${TRIM_PKGVAR}/app.pid"
STOP_FLAG="${TRIM_PKGVAR}/.stop"
SETTINGS_FILE="${TRIM_PKGVAR}/settings.env"
PENDING_PASSWORD_FILE="${TRIM_PKGVAR}/.pending_password"

# Defaults, overridden by settings.env / wizard values.
DATA_PATH="/vol1/hermes"
WORKSPACE_PATH="/vol1/hermes/workspace"
WEBAPP_PORT="9120"
CHANNEL="stable"
SKIP_BROWSER="false"
PROXY_URL=""
WEBAPP_USERNAME="admin"
LANGUAGE="zh"
GITHUB_ACCEL="none"
GITHUB_ACCEL_CUSTOM=""

mkdir -p "$TRIM_PKGVAR" 2>/dev/null || true

log_msg() {
    printf '%s - %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG_FILE" 2>/dev/null || true
}

fail() {
    log_msg "ERROR: $*"
    if [ -n "${TRIM_TEMP_LOGFILE:-}" ]; then
        printf '%s\n' "$*" > "$TRIM_TEMP_LOGFILE" 2>/dev/null || true
    fi
    printf '%s\n' "$*" >&2
    exit 1
}

# --- validation -------------------------------------------------------------
# Paths must be absolute, on a fnOS storage volume (/volN/...), no traversal.
validate_path() {
    local p="$1" name="$2"
    case "$p" in
        /vol[0-9]/*|/vol[0-9]) ;;
        *) fail "$name 必须在存储卷下（/vol1/... 形式），收到：$p" ;;
    esac
    case "$p" in
        *".."*|*" "*|*";"*|*"|"*|*'$'*|*'`'*|*'"'*|*"'"*)
            fail "$name 含有非法字符：$p" ;;
    esac
}

validate_port() {
    local p="$1"
    case "$p" in
        ''|*[!0-9]*) fail "端口必须是数字，收到：$p" ;;
    esac
    if [ "$p" -lt 1024 ] || [ "$p" -gt 65535 ]; then
        fail "端口必须在 1024-65535 之间，收到：$p"
    fi
}

validate_channel() {
    case "$1" in
        stable|main) ;;
        *) fail "更新通道只能是 stable 或 main，收到：$1" ;;
    esac
}

normalize_bool() {
    case "${1:-}" in
        true|True|TRUE|1|yes) printf 'true' ;;
        *) printf 'false' ;;
    esac
}

# --- settings persistence (no password is ever stored here) ------------------
save_settings() {
    local tmp="${SETTINGS_FILE}.tmp"
    {
        printf 'DATA_PATH=%s\n' "$DATA_PATH"
        printf 'WORKSPACE_PATH=%s\n' "$WORKSPACE_PATH"
        printf 'WEBAPP_PORT=%s\n' "$WEBAPP_PORT"
        printf 'CHANNEL=%s\n' "$CHANNEL"
        printf 'SKIP_BROWSER=%s\n' "$SKIP_BROWSER"
        printf 'PROXY_URL=%s\n' "$PROXY_URL"
        printf 'WEBAPP_USERNAME=%s\n' "$WEBAPP_USERNAME"
        printf 'LANGUAGE=%s\n' "$LANGUAGE"
        printf 'GITHUB_ACCEL=%s\n' "$GITHUB_ACCEL"
        printf 'GITHUB_ACCEL_CUSTOM=%s\n' "$GITHUB_ACCEL_CUSTOM"
    } > "$tmp" || fail "无法写入设置文件 $SETTINGS_FILE"
    chmod 600 "$tmp"
    mv "$tmp" "$SETTINGS_FILE"
}

load_settings() {
    [ -f "$SETTINGS_FILE" ] || return 0
    local key value
    while IFS='=' read -r key value; do
        case "$key" in
            DATA_PATH) DATA_PATH="$value" ;;
            WORKSPACE_PATH) WORKSPACE_PATH="$value" ;;
            WEBAPP_PORT) WEBAPP_PORT="$value" ;;
            CHANNEL) CHANNEL="$value" ;;
            SKIP_BROWSER) SKIP_BROWSER="$value" ;;
            PROXY_URL) PROXY_URL="$value" ;;
            WEBAPP_USERNAME) WEBAPP_USERNAME="$value" ;;
            LANGUAGE) LANGUAGE="$value" ;;
            GITHUB_ACCEL) GITHUB_ACCEL="$value" ;;
            GITHUB_ACCEL_CUSTOM) GITHUB_ACCEL_CUSTOM="$value" ;;
        esac
    done < "$SETTINGS_FILE"
}

# Apply wizard env vars (only non-empty ones) on top of current values.
apply_wizard_values() {
    [ -n "${wizard_data_path:-}" ] && DATA_PATH="$wizard_data_path"
    [ -n "${wizard_workspace_path:-}" ] && WORKSPACE_PATH="$wizard_workspace_path"
    [ -n "${wizard_port:-}" ] && WEBAPP_PORT="$wizard_port"
    [ -n "${wizard_channel:-}" ] && CHANNEL="$wizard_channel"
    [ -n "${wizard_webapp_username:-}" ] && WEBAPP_USERNAME="$wizard_webapp_username"
    [ -n "${wizard_language:-}" ] && LANGUAGE="$wizard_language"
    [ -n "${wizard_github_accel:-}" ] && GITHUB_ACCEL="$wizard_github_accel"
    [ -n "${wizard_github_accel_custom+x}" ] && GITHUB_ACCEL_CUSTOM="$wizard_github_accel_custom"
    # Proxy may be explicitly cleared in the config wizard.
    if [ -n "${wizard_proxy_url+x}" ]; then
        PROXY_URL="$wizard_proxy_url"
    fi
    # Split host/port fields (http:// fixed): compose PROXY_URL.
    if [ -n "${wizard_proxy_host+x}" ]; then
        if [ -n "$wizard_proxy_host" ]; then
            PROXY_URL="http://${wizard_proxy_host}:${wizard_proxy_port:-7890}"
        else
            PROXY_URL=""
        fi
    fi
    if [ -n "${wizard_install_browser:-}" ]; then
        if [ "$(normalize_bool "$wizard_install_browser")" = "true" ]; then
            SKIP_BROWSER="false"
        else
            SKIP_BROWSER="true"
        fi
    fi
}

validate_proxy() {
    case "$PROXY_URL" in
        '') ;;
        http://*|https://*|socks5://*|socks5h://*) ;;
        *) fail "代理地址必须以 http://、https:// 或 socks5:// 开头，收到：$PROXY_URL" ;;
    esac
    case "$PROXY_URL" in
        *" "*|*";"*|*"|"*|*'$'*|*'`'*|*'"'*|*"'"*)
            fail "代理地址含有非法字符：$PROXY_URL" ;;
    esac
    if printf '%s' "$PROXY_URL" | LC_ALL=C grep -q '[^ -~]'; then
        fail "代理地址含有中文或非 ASCII 字符（是不是把示例里的「用户名:密码」原样填进去了？）：$PROXY_URL"
    fi
}

# Export proxy env for installer / hermes / gateway children.
apply_proxy() {
    if [ -n "$PROXY_URL" ]; then
        # Log proxy endpoint with credentials masked, for diagnosis.
        log_msg "Using proxy: $(printf '%s' "$PROXY_URL" | sed -E 's#(://)[^/@]*@#\1***@#')"
        export http_proxy="$PROXY_URL" https_proxy="$PROXY_URL" all_proxy="$PROXY_URL"
        export HTTP_PROXY="$PROXY_URL" HTTPS_PROXY="$PROXY_URL" ALL_PROXY="$PROXY_URL"
        export no_proxy="localhost,127.0.0.1,192.168.0.0/16,10.0.0.0/8,172.16.0.0/12"
        export NO_PROXY="$no_proxy"
    else
        # User filled nothing: no proxy at all, clear any ambient env.
        unset http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY
        log_msg "No proxy configured, direct connection."
    fi
}

validate_all() {
    validate_path "$DATA_PATH" "数据目录"
    validate_path "$WORKSPACE_PATH" "工作目录"
    validate_port "$WEBAPP_PORT"
    validate_channel "$CHANNEL"
    SKIP_BROWSER="$(normalize_bool "$SKIP_BROWSER")"
    validate_proxy
    case "$WEBAPP_USERNAME" in
        ""|*" "*|*";"*|*"|"*|*'$'*|*'`'*|*'"'*|*"'"*)
            fail "Webapp 用户名不合法：$WEBAPP_USERNAME" ;;
    esac
}

# GitHub address proxy (same list as OpenClash). Prefix mirrors accelerate
# git clone via url.insteadOf; jsDelivr nodes accelerate raw files.
apply_accel() {
    local accel="$GITHUB_ACCEL"
    if [ "$accel" = "auto" ]; then
        # Wizard dropdown is static, so speed-test mirrors here and pick
        # the fastest reachable one; log each result with ms.
        local best="" best_ms=999999 m t0 t1 ms
        for m in gh-proxy.com githubproxy.gohj99.site gh.acmsz.top git.yylx.win ghproxy.felicity.land github.tbap.top cdn.akaere.online xsadwsd.kdns.fr gh.jjj.gv.uy; do
            t0=$(date +%s%3N)
            if curl -sI --max-time 6 "https://${m}/https://github.com/NousResearch/hermes-agent.git/info/refs?service=git-upload-pack" >/dev/null 2>&1; then
                t1=$(date +%s%3N); ms=$((t1-t0))
                log_msg "Mirror test ${m}: ${ms}ms"
                [ "$ms" -lt "$best_ms" ] && { best_ms=$ms; best=$m; }
            else
                log_msg "Mirror test ${m}: 不通"
            fi
        done
        if [ -n "$best" ]; then accel="$best"; log_msg "Auto mirror picked: $best (${best_ms}ms)"; else accel="none"; log_msg "Auto mirror: none reachable, direct"; fi
    fi
    [ "$accel" = "custom" ] && accel="$GITHUB_ACCEL_CUSTOM"
    case "$accel" in
        none|"") ;;
        *.jsdelivr.net)
            export HERMES_GITHUB_CDN="https://${accel}"
            log_msg "GitHub CDN: $HERMES_GITHUB_CDN (raw files)"
            ;;
        *)
            local mirror="${accel#https://}"; mirror="${mirror%/}"
            export GIT_CONFIG_COUNT=2
            export GIT_CONFIG_KEY_0="url.https://${mirror}/https://github.com/.insteadOf"
            export GIT_CONFIG_VALUE_0="https://github.com/"
            export GIT_CONFIG_KEY_1="url.https://${mirror}/https://raw.githubusercontent.com/.insteadOf"
            export GIT_CONFIG_VALUE_1="https://raw.githubusercontent.com/"
            log_msg "GitHub mirror: https://${mirror}/ (git clone + raw)"
            ;;
    esac
}

# --- hermes invocation -------------------------------------------------------
hermes_bin() {
    if [ -x "$DATA_PATH/hermes-agent/.hermes/bin/hermes" ]; then
        printf '%s' "$DATA_PATH/hermes-agent/.hermes/bin/hermes"
    elif [ -x "/root/.local/bin/hermes" ]; then
        printf '%s' "/root/.local/bin/hermes"
    else
        printf '%s' "$DATA_PATH/hermes-agent/.hermes/bin/hermes"
    fi
}

run_hermes() {
    apply_proxy
    HOME=/root HERMES_HOME="$DATA_PATH" PATH="/root/.local/bin:$PATH" \
        "$(hermes_bin)" "$@"
}

hermes_installed() {
    [ -x "$DATA_PATH/hermes-agent/.hermes/bin/hermes" ]
}

# Download and run the official installer (idempotent).
install_hermes() {
    apply_proxy
    apply_accel
    if hermes_installed; then
        log_msg "Hermes already installed in $DATA_PATH, skipping installer."
        return 0
    fi
    mkdir -p "$DATA_PATH" "$WORKSPACE_PATH" || fail "无法创建目录 $DATA_PATH / $WORKSPACE_PATH"
    local installer
    installer="$(mktemp /tmp/hermes-install.XXXXXX.sh)" || fail "无法创建临时文件"
    log_msg "Downloading official Hermes installer..."
    log_msg "Wizard proxy host=[${wizard_proxy_host:-}] port=[${wizard_proxy_port:-}] composed=[$PROXY_URL]"
    if ! curl -fsSL --connect-timeout 15 --retry 3 -o "$installer" "https://hermesagent.com/install.sh" 2>>"$LOG_FILE"; then
        rm -f "$installer"
        fail "下载 Hermes 官方安装脚本失败（检查 NAS 网络，或在向导里填代理地址）。手动重试：curl -fsSL https://hermesagent.com/install.sh"
    fi
    local args=(--non-interactive --no-gateway-service --channel "$CHANNEL" --hermes-home "$DATA_PATH")
    [ "$SKIP_BROWSER" = "true" ] && args+=(--skip-browser)
    log_msg "Running Hermes installer (channel=$CHANNEL skip_browser=$SKIP_BROWSER)..."
    # Run installer in its own process group and forward TERM/INT (fnOS
    # cancel button) to the whole group, so cancel stops git/curl children
    # immediately instead of waiting out network timeouts.
    export GIT_TERMINAL_PROMPT=0
    export GIT_HTTP_LOW_SPEED_LIMIT=100 GIT_HTTP_LOW_SPEED_TIME=180
    local fresh_install=1
    [ -e "$DATA_PATH/hermes-agent" ] && fresh_install=0
    setsid env HOME=/root HERMES_HOME="$DATA_PATH" bash "$installer" "${args[@]}" >> "$LOG_FILE" 2>&1 &
    local installer_pid=$!
    # fnOS cancel does not reliably signal install_callback, so watch for
    # cancellation ourselves: parent process death, payload dir removal,
    # or TERM/INT/HUP. On cancel: kill installer group and clean partials.
    local parent_pid=$PPID payload_dir=""
    case "$0" in */payload/cmd/*) payload_dir="${0%%/payload/cmd/*}" ;; esac
    log_msg "Installer pid=$installer_pid parent=$parent_pid payload=${payload_dir:-none} fresh=$fresh_install"
    # Independent watchdog (own session): fnOS cancel may kill
    # install_callback itself after a delay, so cleanup cannot rely on it.
    # Watchdog waits for payload removal or callback death while installer
    # still runs, then kills installer group and cleans partials.
    if [ -n "$payload_dir" ]; then
        setsid bash -c '
            installer_pid="$1"; payload_dir="$2"; data_path="$3"; fresh="$4"; log_file="$5"; callback_pid="$6"
            while kill -0 "$installer_pid" 2>/dev/null; do
                if [ ! -d "$payload_dir" ] || ! kill -0 "$callback_pid" 2>/dev/null; then
                    echo "$(date "+%F %T") - Watchdog: install cancelled, killing installer group $installer_pid" >> "$log_file"
                    kill -TERM -"$installer_pid" 2>/dev/null; sleep 2; kill -KILL -"$installer_pid" 2>/dev/null
                    rm -rf "$data_path"/.hermes-clone-* 2>/dev/null
                    if [ "$fresh" = "1" ]; then rm -rf "$data_path"; echo "$(date "+%F %T") - Watchdog: removed partial data $data_path" >> "$log_file"; fi
                    exit 0
                fi
                sleep 2
            done
        ' _ "$installer_pid" "$payload_dir" "$DATA_PATH" "$fresh_install" "$LOG_FILE" "$$" >/dev/null 2>&1 &
        log_msg "Cancel watchdog started (pid $!)."
    fi
    cancel_install() {
        log_msg "Install cancelled ($1), stopping installer and cleaning partial files."
        kill -TERM -"$installer_pid" 2>/dev/null
        sleep 2
        kill -KILL -"$installer_pid" 2>/dev/null
        rm -f "$installer"
        rm -rf "$DATA_PATH"/.hermes-clone-* 2>/dev/null
        if [ "$fresh_install" = "1" ]; then
            # Nothing existed before this install: remove everything it made.
            rm -rf "$DATA_PATH"
            log_msg "Removed partial install data: $DATA_PATH"
        fi
        exit 143
    }
    trap 'cancel_install signal' TERM INT HUP
    local rc=0
    while kill -0 "$installer_pid" 2>/dev/null; do
        # Only watch parent/payload during install_callback (payload set).
        # In background supervisor mode parent exits normally after start.
        if [ -n "$payload_dir" ]; then
            if ! kill -0 "$parent_pid" 2>/dev/null; then
                cancel_install "parent gone"
            fi
            if [ ! -d "$payload_dir" ]; then
                cancel_install "payload removed"
            fi
        fi
        sleep 2
    done
    wait "$installer_pid" || rc=$?
    trap - TERM INT HUP
    if [ "$rc" -ne 0 ]; then
        rm -f "$installer"
        rm -rf "$DATA_PATH"/.hermes-clone-* 2>/dev/null
        fail "Hermes 安装失败（退出码 $rc），详见日志 $LOG_FILE"
    fi
    rm -f "$installer"
    hermes_installed || fail "Hermes 安装后未找到可执行文件 $DATA_PATH/hermes-agent/.hermes/bin/hermes，详见 $LOG_FILE"
    log_msg "Hermes installed."
}

# Configure the gateway Webapp. $1 = password (may be empty = leave unchanged).
configure_webapp() {
    local password="${1:-}"
    run_hermes config set webapp.enabled true >> "$LOG_FILE" 2>&1 \
        || fail "设置 webapp.enabled 失败，详见 $LOG_FILE"
    run_hermes config set display.language "$LANGUAGE" >> "$LOG_FILE" 2>&1 \
        || log_msg "WARNING: 设置 display.language 失败，可在界面内手动切换语言。"
    run_hermes config set webapp.host 0.0.0.0 >> "$LOG_FILE" 2>&1 \
        || fail "设置 webapp.host 失败，详见 $LOG_FILE"
    run_hermes config set webapp.port "$WEBAPP_PORT" >> "$LOG_FILE" 2>&1 \
        || fail "设置 webapp.port 失败，详见 $LOG_FILE"
    if [ -n "$password" ]; then
        # Password goes via stdin only; never logged, never in argv.
        if ! printf '%s' "$password" | run_hermes webapp password --username "$WEBAPP_USERNAME" --password-stdin >> "$LOG_FILE" 2>&1; then
            fail "设置 Webapp 密码失败，详见 $LOG_FILE。手动设置：HERMES_HOME=$DATA_PATH hermes webapp password --username $WEBAPP_USERNAME"
        fi
        log_msg "Webapp password updated (username $WEBAPP_USERNAME)."
    fi
    # Build the Webapp frontend bundle; gateway serves "not built" page
    # until this has run once (and after updates that stale the bundle).
    log_msg "Building Webapp bundle (first build may take a few minutes)..."
    if ! run_hermes webapp --build-only >> "$LOG_FILE" 2>&1; then
        # Non-fatal: install succeeds, log stays for diagnosis, and the
        # gateway serves a "not built" page until a rebuild succeeds.
        log_msg "WARNING: Webapp 前端构建失败，应用已安装但 Webapp 暂不可用。详见日志 $LOG_FILE。手动构建：HERMES_HOME=$DATA_PATH hermes webapp --build-only"
    fi
    log_msg "Webapp configured: host=0.0.0.0 port=$WEBAPP_PORT"
}

backup_config() {
    local stamp dest
    stamp="$(date '+%Y%m%d-%H%M%S')"
    dest="$DATA_PATH/backups/$stamp"
    mkdir -p "$dest" || return 1
    [ -f "$DATA_PATH/config.yaml" ] && cp -a "$DATA_PATH/config.yaml" "$dest/" 2>/dev/null
    [ -f "$DATA_PATH/.env" ] && cp -a "$DATA_PATH/.env" "$dest/" 2>/dev/null
    chmod 700 "$DATA_PATH/backups" "$dest" 2>/dev/null || true
    # Keep last 5 backups.
    local old
    ls -1dt "$DATA_PATH"/backups/*/ 2>/dev/null | tail -n +6 | while read -r old; do
        rm -rf -- "$old"
    done
    log_msg "Config backed up to $dest"
}

main_script() {
    local candidate="$(dirname "$TRIM_APPDEST")/cmd/main"
    if [ -x "$candidate" ]; then
        printf '%s' "$candidate"
    else
        printf '%s' "/var/apps/hermes/cmd/main"
    fi
}

# First-start background install: install_callback returns in seconds
# (fnOS cancel only works before callback), supervisor does the long work.
ensure_installed() {
    if hermes_installed && [ ! -f "$PENDING_PASSWORD_FILE" ]; then
        return 0
    fi
    log_msg "Background install starting (clone/build may take minutes)..."
    install_hermes
    local pw=""
    [ -f "$PENDING_PASSWORD_FILE" ] && pw="$(cat "$PENDING_PASSWORD_FILE")"
    configure_webapp "$pw"
    rm -f "$PENDING_PASSWORD_FILE"
    log_msg "Background install finished. Open Hermes icon and sign in."
}
