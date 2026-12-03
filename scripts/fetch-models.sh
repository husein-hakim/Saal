#!/bin/bash
# Download the models listed in the model manifest and verify their SHA-256.
#
#   ./scripts/fetch-models.sh              default models (whisper base.en + Qwen2.5-1.5B cleanup)
#   ./scripts/fetch-models.sh --all        every model in the manifest
#   ./scripts/fetch-models.sh whisper-small.en ...   specific model ids
#
# Destination: ~/Library/Application Support/Saal/Models (the folder the app reads),
# or $SAAL_MODELS_DIR if set. Safe to re-run: verified files are skipped and
# interrupted downloads resume. Uses only tools that ship with macOS.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MANIFEST="$REPO_ROOT/Packages/SaalCore/Sources/SaalCore/Resources/models.json"
DEST="${SAAL_MODELS_DIR:-$HOME/Library/Application Support/Saal/Models}"

mode="default"
wanted=()
for arg in "$@"; do
  case "$arg" in
    --all) mode="all" ;;
    -h|--help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) mode="ids"; wanted+=("$arg") ;;
  esac
done

field() { plutil -extract "models.$1.$2" raw -o - "$MANIFEST"; }
count=$(plutil -extract models raw -o - "$MANIFEST")

mkdir -p "$DEST"
echo "Models folder: $DEST"

matched=0
for ((i = 0; i < count; i++)); do
  id=$(field "$i" id)
  case "$mode" in
    default) [[ "$(field "$i" default)" == "true" ]] || continue ;;
    ids) [[ " ${wanted[*]} " == *" $id "* ]] || continue ;;
  esac
  matched=$((matched + 1))

  file=$(field "$i" file)
  url=$(field "$i" url)
  sha=$(field "$i" sha256)
  bytes=$(field "$i" bytes)
  target="$DEST/$file"

  if [[ -f "$target" ]] && [[ "$(shasum -a 256 "$target" | cut -d' ' -f1)" == "$sha" ]]; then
    echo "✓ $id already present"
    continue
  fi

  echo "↓ $id ($((bytes / 1048576)) MB)"
  curl --fail --location --retry 3 --continue-at - --progress-bar \
       --output "$target.part" "$url"

  actual=$(shasum -a 256 "$target.part" | cut -d' ' -f1)
  if [[ "$actual" != "$sha" ]]; then
    rm -f "$target.part"
    echo "✗ $id: checksum mismatch (expected $sha, got $actual). Re-run to retry." >&2
    exit 1
  fi
  mv "$target.part" "$target"
  echo "✓ $id verified"
done

if [[ "$mode" == "ids" && "$matched" -ne "${#wanted[@]}" ]]; then
  echo "Unknown model id. Available: $(for ((i = 0; i < count; i++)); do printf '%s ' "$(field "$i" id)"; done)" >&2
  exit 1
fi

echo "Done."
