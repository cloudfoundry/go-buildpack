#!/usr/bin/env bash
# Builds Go from source and writes go_<version>_linux_x64_<stack>_<sha8>.tgz to --output-dir.
# Runs inside the cloudfoundry/<stack> image, mirroring binary-builder's go recipe.
set -euo pipefail

version="" stack="" source_url="" source_sha256="" bootstrap_url="" bootstrap_sha256="" output_dir=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --version) version="$2" ;;
    --stack) stack="$2" ;;
    --source-url) source_url="$2" ;;
    --source-sha256) source_sha256="$2" ;;
    --bootstrap-url) bootstrap_url="$2" ;;
    --bootstrap-sha256) bootstrap_sha256="$2" ;;
    --output-dir) output_dir="$2" ;;
    *) echo "unknown argument $1" >&2; exit 1 ;;
  esac
  shift 2
done

work="$(mktemp -d)"
mkdir -p "${work}/src" "${work}/bootstrap" "${output_dir}"

curl -fsSL "${source_url}" -o "${work}/src.tar.gz"
echo "${source_sha256}  ${work}/src.tar.gz" | sha256sum -c -
curl -fsSL "${bootstrap_url}" -o "${work}/bootstrap.tar.gz"
echo "${bootstrap_sha256}  ${work}/bootstrap.tar.gz" | sha256sum -c -

tar xzf "${work}/src.tar.gz" -C "${work}/src"
tar xzf "${work}/bootstrap.tar.gz" -C "${work}/bootstrap" --strip-components=1

(
  cd "${work}/src/go/src"
  GOROOT_BOOTSTRAP="${work}/bootstrap" GOROOT_FINAL=/usr/local/go GOTOOLCHAIN=local bash ./make.bash
)

# Packing "." yields ./-prefixed paths, as the buildpack expects.
tar czf "${work}/go.tgz" -C "${work}/src/go" .

sha256="$(sha256sum "${work}/go.tgz" | cut -d' ' -f1)"
artifact="go_${version}_linux_x64_${stack}_${sha256:0:8}.tgz"
mv "${work}/go.tgz" "${output_dir}/${artifact}"

# Smoke test: the artifact must report the requested version.
mkdir "${work}/test"
tar xzf "${output_dir}/${artifact}" -C "${work}/test"
"${work}/test/bin/go" version | grep -F "go${version} "
echo "built ${artifact}"
