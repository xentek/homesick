#!/bin/sh
# Keep the invocation last so a piped script never prompts on its own input.
set -eu
umask 077
export LC_ALL=C

fail() { printf 'Homezick installer: %s\n' "$*" >&2; exit 1; }
ask() {
    [ "$terminal" = yes ] || return 1
    printf '%s [y/N] ' "$1" >/dev/tty
    IFS= read -r answer </dev/tty || return 1
    case $answer in y|Y|yes|YES|Yes) return 0 ;; *) return 1 ;; esac
}

exists() { [ -e "$1" ] || [ -L "$1" ]; }
on_path() { case ":$PATH:" in *":$1:"*) return 0 ;; *) return 1 ;; esac; }

safe_dir() {
    [ -d "$1" ] && [ ! -L "$1" ] && [ -w "$1" ] && [ -x "$1" ] || return 1
    case $os in
        linux) info=$(stat -c '%u %a' "$1") || return 1 ;;
        macos) info=$(stat -f '%u %Lp' "$1") || return 1 ;;
    esac
    # Allow no group or other write bits.
    case "$info" in "$uid "*[0145][0145]) return 0 ;; *) return 1 ;; esac
}

prepare_dir() {
    if ! exists "$1"; then mkdir -m 700 "$1" || fail "Cannot create $1"; fi
    safe_dir "$1" || fail "Unsafe directory $1. Use a private, writable directory owned by your user."
}

# Inspect existing files without executing an unknown command.
identify() {
    case "$1" in
        '') echo 'missing' ;;
        */.rbenv/shims/*) echo 'rbenv shim' ;;
        */shims/*) echo 'version manager shim (possibly rbenv)' ;;
        *)
            if [ -L "$1" ]; then
                printf 'symlink to %s\n' "$(readlink "$1")"
            elif [ ! -f "$1" ] || [ ! -x "$1" ]; then
                echo 'unrelated entry'
            elif grep -aq 'Usage: homezick version' "$1" && grep -aq 'homezick v[0-9]' "$1"; then
                echo 'Homezick binary'
            elif grep -aq 'Usage: homesick version' "$1" && grep -aq 'homesick v[0-9]' "$1"; then
                echo 'earlier Zig Homesick'
            elif grep -aq 'Gem.*homesick' "$1"; then
                echo 'RubyGems executable'
            else
                echo 'unrecognized executable'
            fi ;;
    esac
}

resolution() {
    hash -r 2>/dev/null || :
    winner=$(command -v "$1" || :)
    printf '%s resolves to %s (%s)\n' "$1" "${winner:-nothing}" "$(identify "$winner")"
}

digest() {
    if [ "$sha" = sha256sum ]; then
        line=$(sha256sum <"$1") || return 1
    else
        line=$(shasum -a 256 <"$1") || return 1
    fi
    printf '%s\n' "${line%% *}"
}

fetch() {
    curl -q -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 \
        -o "$2" "$1" </dev/null || fail "Download failed for $1. Check connectivity and GitHub rate limits, then retry."
}

download() {
    fetch https://api.github.com/repos/xentek/homezick/releases/latest "$work/release"
    tag=$(jq -ers '
        if length != 1 then error("expected one release") else .[0] end
        | select(.draft == false and .prerelease == false)
        | .tag_name | select(test("^v(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)\\z"))
    ' "$work/release") || fail 'Expected one stable vX.Y.Z release.'
    archive=homezick-$tag-$os-$arch.tar.gz
    base=https://github.com/xentek/homezick/releases/download/$tag
    jq -e --arg base "$base" --arg archive "$archive" '
        def exact($name):
            [.assets[] | select(.name == $name)] |
            length == 1 and .[0].browser_download_url == ($base + "/" + $name);
        (.assets | type == "array") and exact($archive) and exact("SHA256SUMS")
        and exact("SHA256SUMS.sigstore.json")
    ' "$work/release" >/dev/null || fail "Missing, duplicate or inconsistent release assets for $archive."
    fetch "$base/SHA256SUMS" "$work/sums"
    fetch "$base/SHA256SUMS.sigstore.json" "$work/bundle"
    cosign verify-blob "$work/sums" --bundle "$work/bundle" \
        --certificate-oidc-issuer https://token.actions.githubusercontent.com \
        --certificate-identity "https://github.com/xentek/homezick/.github/workflows/ci.yml@refs/tags/$tag" \
        </dev/null || fail "Signature verification failed for $tag."
    fetch "$base/$archive" "$work/archive"
    expected=$(awk -v name="$archive" '
        $2 == name || $2 == "*" name {
            if (NF != 2 || length($1) != 64 || $1 ~ /[^a-fA-F0-9]/) exit 1
            count++; sum=tolower($1)
        }
        END { if (count != 1) exit 1; print sum }
    ' "$work/sums") || fail "Expected exactly one SHA-256 checksum for $archive."
    [ "$(digest "$work/archive")" = "$expected" ] || fail "Checksum mismatch for $archive."
    members=$(tar -tzf "$work/archive") || fail 'Cannot list archive.'
    [ "$members" = homezick ] || fail 'Unexpected archive contents.'
    details=$(tar -tvzf "$work/archive") || fail 'Cannot inspect archive.'
    case "$details" in -*) ;; *) fail 'Expected a regular file.' ;; esac
    # Stream to a file we own. Do not restore archive paths, owners or modes.
    tar -xOzf "$work/archive" homezick >"$work/new" || fail 'Cannot extract homezick.'
    chmod 755 "$work/new"
    version=$("$work/new" version </dev/null) || fail 'Downloaded executable failed its version check.'
    [ "$version" = "homezick $tag" ] || fail 'Embedded version mismatch.'
}

cleanup() {
    if [ "$pending" = yes ]; then
        if [ -f "$work/old" ]; then
            [ "$work/old" -ef "$dest" ] || mv -f "$work/old" "$dest" || { printf 'Restore the previous binary from %s/old\n' "$work" >&2; return; }
        elif [ "$work/new" -ef "$dest" ]; then
            rm -f "$dest"
        fi
    fi
    rm -rf "$work"
}

install_binary() {
    work=$(mktemp -d "$dir/.homezick-install.XXXXXXXX") || fail 'Cannot create private staging directory.'
    pending=no
    trap cleanup 0
    trap 'exit 1' HUP INT TERM
    download
    safe_dir "$dir" || fail 'Install directory changed.'
    if [ "$dir" = "$local_bin" ]; then safe_dir "$HOME/.local" || fail 'Parent directory changed.'; fi
    if [ -n "$previous" ]; then
        [ ! -L "$dest" ] && [ -f "$dest" ] && [ "$(digest "$dest")" = "$previous" ] || fail 'Destination changed.'
        ln "$dest" "$work/old" || fail 'Cannot preserve the previous binary.'
        pending=yes
        mv -f "$work/new" "$dest" || fail 'Cannot replace homezick.'
    else
        pending=yes
        ln "$work/new" "$dest" || fail 'Cannot install at the vacant destination.'
    fi
    version=$("$dest" version </dev/null) || fail 'Installed executable failed its version check.'
    [ "$version" = "homezick $tag" ] || fail 'Installed version check failed.'
    pending=no
    printf 'Installed homezick %s at %s\n' "$tag" "$dest"
    cleanup
    trap - 0 HUP INT TERM
}

detect_gem() {
    gem_home=
    gem_cmd=$(command -v gem || :)
    case $gem_cmd in /*) ;; *) return ;; esac
    if [ "$("$gem_cmd" list --local --exact --installed homesick </dev/null 2>/dev/null || :)" = true ]; then
        gem_home=$("$gem_cmd" environment home </dev/null 2>/dev/null || :)
        case "$gem_home" in /*) printf 'Homesick gem visible via %s (GEM_HOME %s)\n' "$gem_cmd" "$gem_home" ;;
            *) gem_home=; echo 'Cannot identify the active gem home. Keeping Ruby Homesick.' ;; esac
    else
        echo 'No exact homesick gem detected in the active Ruby environment.'
    fi
}

offer_removal() {
    [ -n "$gem_home" ] || return 0
    if ask "Uninstall the homesick gem only from $gem_home using $gem_cmd?"; then
        if [ "$("$gem_cmd" environment home </dev/null)" = "$gem_home" ] &&
            "$gem_cmd" uninstall homesick --install-dir "$gem_home" --no-user-install </dev/tty; then
            echo 'Check the active Ruby environment with gem list --local --exact homesick.'
        else
            echo 'Could not complete gem removal. Check the active Ruby environment.' >&2
        fi
    else
        echo 'Keeping the gem. To remove it later in that Ruby environment, run gem uninstall homesick.'
    fi
    if command -v rbenv >/dev/null 2>&1; then
        echo 'After changing gems under rbenv, run rbenv rehash.'
    fi
}

main() {
    for tool in uname id stat mkdir mktemp curl jq awk grep gzip tar chmod ln mv rm readlink; do
        command -v "$tool" >/dev/null || fail "Install $tool and retry."
    done
    command -v cosign >/dev/null || fail 'Install Cosign 3 from a trusted package manager (https://docs.sigstore.dev/cosign/system_config/installation/) and retry.'
    if command -v sha256sum >/dev/null; then sha=sha256sum
    elif command -v shasum >/dev/null; then sha=shasum
    else fail 'Install sha256sum or shasum.'; fi
    case $(uname -s) in Linux) os=linux ;; Darwin) os=macos ;; *) fail 'Unsupported OS.' ;; esac
    case $(uname -m) in x86_64) arch=x86_64 ;; aarch64|arm64) arch=arm64 ;; *) fail 'Unsupported architecture.' ;; esac
    printf 'Installing for %s-%s\n' "$os" "$arch"
    uid=$(id -u)
    case ${HOME:-} in /|*:*|'') fail 'Set HOME to your absolute home directory.' ;; /*) ;; *) fail 'Expected an absolute HOME.' ;; esac
    safe_dir "$HOME" || fail 'HOME must be user-owned, writable and not shared writable.'
    terminal=no
    if ( : </dev/tty ) 2>/dev/null; then terminal=yes
    else echo 'No terminal. Only a fresh install is possible. Run sh installer.sh in a terminal for optional changes.'; fi

    resolution homezick
    resolution homesick
    detect_gem
    local_bin=$HOME/.local/bin
    dir=$local_bin
    shim=$local_bin/homesick
    target=homezick
    if ! on_path "$local_bin" && on_path "$HOME/bin" && safe_dir "$HOME/bin" &&
        ask "Use $HOME/bin instead of $local_bin? It is already on PATH."; then
        dir=$HOME/bin
        target=../../bin/homezick
    fi
    dest=$dir/homezick
    printf 'Binary %s\nOptional homesick shim %s (partial Ruby CLI compatibility only)\n' "$dest" "$shim"
    shim_ok=yes
    if { exists "$HOME/.local" && ! safe_dir "$HOME/.local"; } ||
        { exists "$local_bin" && ! safe_dir "$local_bin"; }; then
        shim_ok=no
        echo 'Unsafe .local or .local/bin. Skipping the shim.'
        [ "$dir" != "$local_bin" ] || fail 'Refusing unsafe install directory.'
    elif exists "$shim"; then
        shim_ok=no
        printf 'Keeping existing %s (%s).\n' "$shim" "$(identify "$shim")"
    fi
    previous=
    if exists "$dest"; then
        kind=$(identify "$dest")
        [ "$kind" = 'Homezick binary' ] || fail "Keeping $dest ($kind). Choose another directory or move it yourself."
        previous=$(digest "$dest") || fail 'Cannot check existing installation.'
        ask "Replace the existing Homezick binary at $dest?" || fail 'Replacement declined. Existing file unchanged.'
    fi
    if [ "$dir" = "$local_bin" ]; then
        prepare_dir "$HOME/.local"
        prepare_dir "$local_bin"
    fi
    install_binary
    if [ "$shim_ok" = yes ] && ask "Create $shim as a relative link to Homezick?"; then
        prepare_dir "$HOME/.local"
        prepare_dir "$local_bin"
        if ! exists "$shim" && ln -s "$target" "$shim"; then
            printf 'Created %s -> %s\n' "$shim" "$target"
        else echo 'Could not create shim. Check for a conflicting file.' >&2; fi
    fi
    offer_removal
    resolution homezick
    if [ "$winner" != "$dest" ]; then
        if [ "$dir" = "$local_bin" ]; then
            # shellcheck disable=SC2016
            echo 'Run export PATH="$HOME/.local/bin:$PATH" to select this install.'
        else
            # shellcheck disable=SC2016
            echo 'Run export PATH="$HOME/bin:$PATH" to select this install.'
        fi
    fi
    resolution homesick
    if safe_dir "$HOME/.local" && safe_dir "$local_bin" && [ -L "$shim" ] && [ "$(readlink "$shim")" = "$target" ] && [ "$winner" != "$shim" ]; then
        # shellcheck disable=SC2016
        echo 'To prefer the shim, run export PATH="$HOME/.local/bin:$PATH" before using homesick.'
    fi
    echo 'Make PATH changes persistent in your shell profile. Restart your shell or clear its command cache (hash -r or rehash).'
}

main
