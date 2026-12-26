#!/usr/bin/env bash
# ANDROID_NDK_HOME is exported inside a subshell on purpose: every build stage
# gets it for its own cargo invocation and the parent shell keeps none of it, so
# ShellCheck's subshell-scope notes (SC2030/SC2031) do not apply here.
# shellcheck disable=SC2030,SC2031
#
# DrRootSU build driver - a local mirror of the GitHub Actions pipeline.
#
#   .github/workflows/build-lkm.yml       build-lkm       -> ./build.sh lkm
#   .github/workflows/ksud.yml            build-ksud      -> ./build.sh ksud
#   .github/workflows/build-manager.yml   build-manager   -> ./build.sh apk
#   .github/workflows/build-manager.yml   repack-manager  -> ./build.sh repack
#
# Typical full run:
#   ./build.sh all
#
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$REPO_ROOT"

# --------------------------------------------------------------------------- #
# Defaults (every one of these can be overridden from the environment)
# --------------------------------------------------------------------------- #
KMIS="${KMIS:-android15-6.6}"
ABIS="${ABIS:-arm64-v8a}"
DDK_RELEASE="${DDK_RELEASE:-20261202}"       # .github/workflows/ddk-lkm.yml default
ANDROID_API_LEVEL="${ANDROID_API_LEVEL:-26}" # same as .github/scripts/setup-rust-build.sh
KSUD_BUILD_TYPE="${KSUD_BUILD_TYPE:-release}"
APP_BUILD_TYPE="${APP_BUILD_TYPE:-release}"
SUI_BUILD_TYPE="${SUI_BUILD_TYPE:-release}"
OUT_DIR="${OUT_DIR:-dist}"
KEYSTORE_PROPS="${KEYSTORE_PROPS:-$REPO_ROOT/manager/keystore.properties}"

export ANDROID_HOME="${ANDROID_HOME:-$HOME/Android/Sdk}"
# CI builds against NDK r29. Newer NDKs break the static ksuinit link
# (duplicate symbol rust_eh_personality: their libc.a already provides it).
NDK_VERSION="${NDK_VERSION:-29.0.14206865}"
if [[ -z "${ANDROID_NDK_HOME:-}" ]]; then
    if [[ -d "$ANDROID_HOME/ndk/$NDK_VERSION" ]]; then
        ANDROID_NDK_HOME="$ANDROID_HOME/ndk/$NDK_VERSION"
    else
        printf '\033[1;33m[!]\033[0m NDK %s not found under %s/ndk, falling back to the newest one\n' \
            "$NDK_VERSION" "$ANDROID_HOME" >&2
        ANDROID_NDK_HOME="$(find "$ANDROID_HOME/ndk" -maxdepth 1 -mindepth 1 -type d 2>/dev/null | sort -V | tail -1 || true)"
    fi
    export ANDROID_NDK_HOME
fi

# --------------------------------------------------------------------------- #
# Helpers
# --------------------------------------------------------------------------- #
log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

read_keystore_cfg() {
    [[ -f "$KEYSTORE_PROPS" ]] || die "missing $KEYSTORE_PROPS (copy sign.example.properties and fill it in)"
    set -a
    # shellcheck disable=SC1090
    source "$KEYSTORE_PROPS"
    set +a
    : "${KEYSTORE_FILE:?KEYSTORE_FILE not set in $KEYSTORE_PROPS}"
    : "${KEYSTORE_PASSWORD:?KEYSTORE_PASSWORD not set in $KEYSTORE_PROPS}"
    : "${KEYALIAS:-${KEY_ALIAS:-}}"
    KEY_ALIAS="${KEY_ALIAS:-$KEYALIAS}"
    : "${KEY_ALIAS:?KEY_ALIAS not set in $KEYSTORE_PROPS}"
    : "${KEY_PASSWORD:=$KEYSTORE_PASSWORD}"
    case "$KEYSTORE_FILE" in
        /*) KEYSTORE_PATH="$KEYSTORE_FILE" ;;
        *) KEYSTORE_PATH="$(dirname "$(realpath "$KEYSTORE_PROPS")")/$KEYSTORE_FILE" ;;
    esac
    [[ -f "$KEYSTORE_PATH" ]] || die "keystore not found: $KEYSTORE_PATH"
}

export_signing_env() {
    read_keystore_cfg
    export ORG_GRADLE_PROJECT_KEYSTORE_FILE="$KEYSTORE_PATH"
    export ORG_GRADLE_PROJECT_KEYSTORE_PASSWORD="$KEYSTORE_PASSWORD"
    export ORG_GRADLE_PROJECT_KEY_ALIAS="$KEY_ALIAS"
    export ORG_GRADLE_PROJECT_KEY_PASSWORD="$KEY_PASSWORD"
}

cert_size_and_hash() {
    read_keystore_cfg
    local der; der="$(mktemp)"
    # shellcheck disable=SC2064
    trap "rm -f '$der'" RETURN
    keytool -exportcert -alias "$KEY_ALIAS" -keystore "$KEYSTORE_PATH" \
        -storepass "$KEYSTORE_PASSWORD" -file "$der" >/dev/null
    CERT_SIZE_HEX="$(printf '0x%04x' "$(stat -c%s "$der")")"
    CERT_HASH="$(sha256sum "$der" | awk '{print $1}')"
    log "manager cert: size=$CERT_SIZE_HEX sha256=$CERT_HASH"
}

ddk_run() {
    local image="$1"; shift
    local git_common_dir
    local git_mounts=()
    git_common_dir="$(git rev-parse --path-format=absolute --git-common-dir)"
    case "$git_common_dir" in
        "$REPO_ROOT"/*) ;;
        *) git_mounts=(-v "$git_common_dir:$git_common_dir:ro") ;;
    esac
    docker run --rm --privileged \
        -v "$REPO_ROOT":/build -w /build/kernel \
        "${git_mounts[@]}" \
        -e CONFIG_KSU=m -e CC=clang \
        -e GIT_CONFIG_COUNT=1 \
        -e GIT_CONFIG_KEY_0=safe.directory \
        -e GIT_CONFIG_VALUE_0=/build \
        "$image" "$@"
    docker run --rm \
        -v "$REPO_ROOT/kernel":/k \
        --entrypoint /bin/sh "$image" \
        -c "chown -R $(id -u):$(id -g) /k" >/dev/null 2>&1 || \
        warn "could not restore ownership of kernel/ (artifacts may be root-owned)"
}

# --------------------------------------------------------------------------- #
# Steps
# --------------------------------------------------------------------------- #
build_lkm() {
    have docker || die "docker is required to build the LKM"
    cert_size_and_hash
    mkdir -p userspace/ksud/bin/aarch64

    local kmi image
    for kmi in $KMIS; do
        image="ghcr.io/ylarod/ddk-min:${kmi}-${DDK_RELEASE}"
        log "building LKM for $kmi ($image)"
        docker image inspect "$image" >/dev/null 2>&1 || docker pull "$image"

        rm -f kernel/kernelsu.ko
        ddk_run "$image" make \
            "KSU_REQUIRE_PREINIT=1" \
            "KSU_EXPECTED_SIZE2=$CERT_SIZE_HEX" \
            "KSU_EXPECTED_HASH2=$CERT_HASH" \
            "KSU_SECOND_SIGNATURE_RELEASE=1"

        [[ -f kernel/kernelsu.ko ]] || die "kernel/kernelsu.ko was not produced"

        local dest="kernel/${kmi}_kernelsu.ko"
        mv kernel/kernelsu.ko "$dest"
        if have llvm-strip; then
            llvm-strip -d "$dest"
        else
            warn "llvm-strip not found, skipping symbol strip"
        fi
        cp "$dest" userspace/ksud/bin/aarch64/
        log "staged userspace/ksud/bin/aarch64/${kmi}_kernelsu.ko"
    done
}

build_nomount() {
    have docker || die "docker is required to build the NoMount LKM"
    mkdir -p userspace/ksud/bin/aarch64 userspace/nomount/build

    local kmi image rel dest
    for kmi in $KMIS; do
        image="ghcr.io/ylarod/ddk-min:${kmi}-${DDK_RELEASE}"
        log "building NoMount LKM for $kmi ($image)"
        docker image inspect "$image" >/dev/null 2>&1 || docker pull "$image"

        rel="userspace/nomount/build/${kmi}_nomount.ko"
        dest="$REPO_ROOT/$rel"
        rm -f "$dest"
        docker run --rm --privileged \
            -v "$REPO_ROOT":/build \
            -e CONFIG_NOMOUNT=m -e CC=clang -e NOMOUNT_OUT="/build/$rel" \
            "$image" sh /build/userspace/nomount/build-lkm.sh

        [[ -f "$dest" ]] || die "NoMount LKM for $kmi was not produced"
        cp "$dest" userspace/ksud/bin/aarch64/
        log "staged userspace/ksud/bin/aarch64/${kmi}_nomount.ko"

        docker run --rm -v "$REPO_ROOT/userspace/nomount":/n \
            --entrypoint /bin/sh "$image" \
            -c "chown -R $(id -u):$(id -g) /n" >/dev/null 2>&1 || \
            warn "could not restore ownership of userspace/nomount/ (artifacts may be root-owned)"
    done
}

abi_to_triple() {
    case "$1" in
        arm64-v8a)   echo aarch64-linux-android ;;
        armeabi-v7a) echo armv7-linux-androideabi ;;
        x86)         echo i686-linux-android ;;
        x86_64)      echo x86_64-linux-android ;;
        riscv64)     echo riscv64-linux-android ;;
        *) die "unknown abi: $1" ;;
    esac
}

abi_to_bindir() {
    case "$1" in
        arm64-v8a)   echo aarch64 ;;
        armeabi-v7a) echo armv7 ;;
        x86)         echo i686 ;;
        x86_64)      echo x86_64 ;;
        riscv64)     echo riscv64 ;;
        *) die "unknown abi: $1" ;;
    esac
}

build_sui() {
    have java || die "a JDK is required to build the DrRootSU-sui payload"

    case "$SUI_BUILD_TYPE" in
        release|debug) ;;
        *) die "SUI_BUILD_TYPE must be release or debug" ;;
    esac
    log "building the DrRootSU-sui payload (gradle zip${SUI_BUILD_TYPE^})"
    ( cd userspace/sui && "./gradlew" "zip${SUI_BUILD_TYPE^}" --console=plain )

    local abi bindir candidate zip="" version version_code
    for candidate in userspace/sui/out/*-"$SUI_BUILD_TYPE".zip; do
        [[ -f "$candidate" ]] || continue
        if [[ -z "$zip" || "$candidate" -nt "$zip" ]]; then
            zip="$candidate"
        fi
    done
    [[ -f "$zip" ]] || die "the DrRootSU-sui payload zip was not produced"
    version="$(sed -n 's/^version=//p' userspace/sui/payload-version.txt)"
    version_code="$(sed -n 's/^version_code=//p' userspace/sui/payload-version.txt)"
    [[ -n "$version" ]] || die "userspace/sui/payload-version.txt has no version"
    [[ -n "$version_code" ]] || die "userspace/sui/payload-version.txt has no version_code"

    for abi in $ABIS; do
        case "$abi" in
            riscv64) warn "DrRootSU-sui has no riscv64 payload; skipping $abi"; continue ;;
        esac
        bindir="$(abi_to_bindir "$abi")"
        log "packaging the DrRootSU-sui payload for $abi"
        python3 userspace/sui/package.py --zip "$zip" --target "$bindir" \
            --assets "userspace/ksud/bin/$bindir" --version "$version" \
            --version-code "$version_code" --force
    done
}

build_drroot_zygisk() {
    have make || die "make is required"
    have python3 || die "python3 is required"
    local ndk="${ANDROID_NDK_HOME:-}"
    [[ -n "$ndk" ]] || die "ANDROID_NDK_HOME is not set"

    local zygisk_dir="userspace/drroot_zygisk"
    [[ -f "$zygisk_dir/Makefile" ]] || die "Zygisk Makefile not found at $zygisk_dir/Makefile"

    local abi assets archs=() built=" " destination
    for abi in $ABIS; do
        case "$abi" in
            arm64-v8a)
                assets=aarch64
                archs=(arm64-v8a armeabi-v7a)
                ;;
            x86_64)
                assets=x86_64
                archs=(x86_64 x86)
                ;;
            *)
                warn "drroot_zygisk has no package target for $abi; skipping"
                continue
                ;;
        esac
        if [[ "$built" == *" $assets "* ]]; then
            continue
        fi
        built+="$assets "

        log "building drroot_zygisk for ${archs[*]}"
        make -C "$zygisk_dir" BUILD_TYPE=release ARCHS="${archs[*]}" \
            NDK_PATH="$ndk"

        destination="userspace/ksud/bin/$assets/drroot_zygisk"
        [[ "$destination" == userspace/ksud/bin/*/drroot_zygisk ]] ||
            die "unsafe drroot_zygisk asset path: $destination"
        rm -rf -- "$destination"
        python3 "$zygisk_dir/package.py" \
            --stage "$zygisk_dir/build/stage/release" \
            --assets "userspace/ksud/bin/$assets" --target "$assets"
    done
}

build_treat_wheel() {
    have make || die "make is required"
    have zip || die "zip is required"
    local tw_dir="modules/treat-wheel"
    if [[ ! -d "$tw_dir" ]]; then
        warn "Treat Wheel submodule not found at $tw_dir; skipping"
        return 0
    fi
    [[ -f "$tw_dir/Makefile" ]] || die "Treat Wheel Makefile not found at $tw_dir/Makefile"
    local ndk="${ANDROID_NDK_HOME:-}"
    [[ -n "$ndk" ]] || die "ANDROID_NDK_HOME is not set"

    # Treat Wheel's Makefile names the 64-bit x86 arch "x64" (TARGET_x64) and
    # only ships arm64-v8a / armeabi-v7a / x86 / x64 binaries (no riscv64).
    local archs=() abi
    for abi in $ABIS; do
        case "$abi" in
            arm64-v8a)   archs+=(arm64-v8a) ;;
            armeabi-v7a) archs+=(armeabi-v7a) ;;
            x86)         archs+=(x86) ;;
            x86_64)      archs+=(x64) ;;
            *)           warn "Treat Wheel has no binary for $abi; skipping" ;;
        esac
    done
    if [[ ${#archs[@]} -eq 0 ]]; then
        warn "no Treat Wheel architectures to build; skipping"
        return 0
    fi

    log "building Treat Wheel for ${archs[*]}"
    # CC/STRIP are passed explicitly: outside CI the Makefile hardcodes an
    # $ANDROID_HOME/ndk/<r29> path that does not exist on every host.
    # clean first: the Makefile never prunes arch dirs between runs, so a
    # previous build with different ARCHS would leak stale binaries into the zip.
    # The stale zip is removed by hand because the Makefile's clean target
    # deletes ../build/TreatWheel.zip (a path that never existed) while `zip -r`
    # would otherwise update the real archive in place.
    make -C "$tw_dir" clean
    rm -f "$tw_dir/build/TreatWheel.zip"
    make -C "$tw_dir" release "ARCHS=${archs[*]}" \
        CC="$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/clang" \
        STRIP="$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip"

    local zip="$tw_dir/build/TreatWheel.zip"
    [[ -f "$zip" ]] || die "Treat Wheel zip was not produced"
    mkdir -p "$OUT_DIR"
    cp -f "$zip" "$OUT_DIR/TreatWheel.zip"
    log "Treat Wheel module staged at $OUT_DIR/TreatWheel.zip"
}

build_ksuinit() {
    have cargo || die "cargo is required"
    local ndk="${ANDROID_NDK_HOME:-}"
    [[ -n "$ndk" ]] || die "ANDROID_NDK_HOME is not set"

    local abi triple arch clang builtins bindir src
    for abi in $ABIS; do
        triple="$(abi_to_triple "$abi")"
        arch="${triple%%-*}"
        case "$arch" in armv7*) arch=arm ;; esac
        clang="$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/${triple}${ANDROID_API_LEVEL}-clang"
        [[ -x "$clang" ]] || die "NDK clang not found: $clang"
        builtins="$("$clang" --print-resource-dir)/lib/linux/libclang_rt.builtins-${arch}-android.a"
        [[ -f "$builtins" ]] || die "libclang_rt.builtins not found: $builtins"

        log "building ksuinit for $abi (static, api $ANDROID_API_LEVEL)"
        (
            export ANDROID_NDK_HOME="$ndk"
            # shellcheck disable=SC1091
            source .github/scripts/setup-rust-build.sh "$triple" "$ANDROID_API_LEVEL"
            export RUSTFLAGS="-C target-feature=+crt-static -C link-arg=-Wl,-z,max-page-size=16384 -C link-arg=-Wno-unused-command-line-argument -C link-arg=$builtins"
            cargo build --package ksuinit --target="$triple" --profile "$([[ $KSUD_BUILD_TYPE == debug ]] && echo dev || echo "$KSUD_BUILD_TYPE")"
        )

        src="target/$triple/$KSUD_BUILD_TYPE/ksuinit"
        [[ -f "$src" ]] || die "ksuinit not found at $src"
        kind="$(file -b "$src")"
        [[ $kind == *"statically linked"* ]] || die "ksuinit is not statically linked: $kind"
        bindir="$(abi_to_bindir "$abi")"
        mkdir -p "userspace/ksud/bin/$bindir"
        cp "$src" "userspace/ksud/bin/$bindir/ksuinit"
        log "staged userspace/ksud/bin/$bindir/ksuinit"
    done
}

build_ksud() {
    have cargo || die "cargo is required"
    local ndk="${ANDROID_NDK_HOME:-}"
    [[ -n "$ndk" ]] || die "ANDROID_NDK_HOME is not set"
    build_drroot_zygisk
    cargo clean --package ksud

    local abi triple
    for abi in $ABIS; do
        triple="$(abi_to_triple "$abi")"
        log "building ksud for $abi (api $ANDROID_API_LEVEL, $KSUD_BUILD_TYPE)"
        (
            export ANDROID_NDK_HOME="$ndk"
            # shellcheck disable=SC1091
            source .github/scripts/setup-rust-build.sh "$triple" "$ANDROID_API_LEVEL"
            cargo build --target="$triple" --profile "$([[ $KSUD_BUILD_TYPE == debug ]] && echo dev || echo "$KSUD_BUILD_TYPE")" --manifest-path ./userspace/ksud/Cargo.toml
        )
        log "ksud[$abi] -> target/$triple/$KSUD_BUILD_TYPE/ksud"
    done
}

build_apk() {
    export_signing_env
    log "gradle :app:assemble$([[ $APP_BUILD_TYPE == release ]] && echo Release || echo Debug)"
    ( cd manager && "./gradlew" ":app:assemble${APP_BUILD_TYPE^}" )
    log "APK: $(find "manager/app/build/outputs/apk/$APP_BUILD_TYPE" -name '*.apk' -printf '%p\n' 2>/dev/null | tail -1)"
}

build_repack() {
    export_signing_env
    have python3 || die "python3 is required"

    local args=() abi
    for abi in $ABIS; do args+=(-a "$abi"); done

    log "repacking + resigning DrRootSU APK with ksud"
    python3 repack_apk.py repack \
        -b "$APP_BUILD_TYPE" -t "$KSUD_BUILD_TYPE" \
        "${args[@]}" \
        -K "$KEYSTORE_PATH" -A "$KEY_ALIAS" \
        -P "$KEYSTORE_PASSWORD" -S "$KEY_PASSWORD" \
        --strip -o "$OUT_DIR"
    log "done - see $OUT_DIR/"
}

usage() {
    cat <<'EOF'
DrRootSU build driver

usage: ./build.sh <step> [step...]

steps:
  lkm            build the kernel module(s) via the DDK docker image, stage them
                 into userspace/ksud/bin/aarch64/ so ksud embeds them
  nomount        build the vendored NoMount module(s) the same way, stage them as
                 userspace/ksud/bin/aarch64/<kmi>_nomount.ko for ksud to embed
  sui            build the vendored DrRootSU-sui payload and stage it as
                 userspace/ksud/bin/<bindir>/sui/ for ksud to embed
  drroot_zygisk  build and stage the DrRootZygisk binaries embedded by ksud
  treat_wheel    build the Treat Wheel module zip (modules/treat-wheel) into dist/
  ksuinit        cross-compile the ksuinit helper ksud embeds (needed by boot-patch)
  ksud           build packaged DrRootZygisk binaries, then cross-compile ksud
  apk            gradle assembleRelease (signed with manager/keystore.properties)
  repack         inject the freshly built ksud into the APK and re-sign it
  all            lkm -> nomount -> sui -> drroot_zygisk -> treat_wheel -> ksuinit -> ksud -> apk -> repack

environment overrides:
  KMIS=android15-6.6        kernel modules to build (android17-6.18 ships as
                            android17-6.18-kg5 / -kg6)
  ABIS=arm64-v8a            ABIs for ksud + repack
  DDK_RELEASE=20261202      DDK image release tag
  ANDROID_API_LEVEL=26      cargo-ndk api level
  KSUD_BUILD_TYPE=release   cargo profile (release/debug)
  APP_BUILD_TYPE=release    gradle build type (release/debug)
  SUI_BUILD_TYPE=release    DrRootSU-sui payload build type (release/debug)
  OUT_DIR=dist              repack output directory
  KEYSTORE_PROPS=...        path to the signing properties file
EOF
}

main() {
    [[ $# -gt 0 ]] || { usage; exit 1; }
    local step
    for step in "$@"; do
        case "$step" in
            lkm)           build_lkm ;;
            nomount)       build_nomount ;;
            sui)           build_sui ;;
            drroot_zygisk) build_drroot_zygisk ;;
            treat_wheel)   build_treat_wheel ;;
            ksuinit)       build_ksuinit ;;
            ksud)          build_ksud ;;
            apk)           build_apk ;;
            repack)        build_repack ;;
            all)
                build_lkm
                build_nomount
                build_sui
                build_drroot_zygisk
                build_treat_wheel
                build_ksuinit
                build_ksud
                build_apk
                build_repack
                ;;
            -h|--help|help) usage ;;
            *) die "unknown step: $step (try --help)" ;;
        esac
    done
}

main "$@"