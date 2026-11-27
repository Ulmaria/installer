#!/usr/bin/env bash
# One-time setup for signed ISO releases. Run on your own computer, in this repository:
#
#   tools/make-signing-key.sh
#
# Creates a signing key that never expires and has no passphrase (the build signs unattended),
# stores the private half as the repository secret ISO_SIGNING_KEY, and writes the public
# half to signing-key.asc for you to commit. People verify a download with:
#
#   gpg --import signing-key.asc
#   gpg --verify SHA256SUMS.asc SHA256SUMS && sha256sum -c SHA256SUMS
#
# The private key exists only in the GitHub secret afterwards. Anyone who can change this
# repository's workflows can sign with it, so keep write access to the repository tight.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -f signing-key.asc ]] && { echo "signing-key.asc already exists; delete it to make a new key."; exit 1; }
GNUPGHOME=$(mktemp -d)
export GNUPGHOME
trap 'rm -rf "$GNUPGHOME"' EXIT
gpg --batch --quiet --passphrase '' --quick-generate-key "Ulmaria ISO signing key" ed25519 sign never
gpg --armor --export > signing-key.asc
gpg --armor --export-secret-keys | gh secret set ISO_SIGNING_KEY
gpg --show-keys signing-key.asc
echo "Done. Commit signing-key.asc."
