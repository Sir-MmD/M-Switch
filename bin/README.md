# Bundled curl

M-Switch needs curl. On a system without it, the script uses one of these
static builds instead, and only after its SHA-256 matches the hash written in
`m-switch.sh`. It takes the file from this folder when the repository is
cloned, otherwise it downloads it from this repository with wget or with apt's
own downloader (`/usr/lib/apt/apt-helper`).

| File | Taken from | SHA-256 |
|---|---|---|
| `curl-amd64` | `curl-linux-x86_64-musl-8.23.0-1.tar.xz` | `715f85aae6d9caeca203f7c1f8697b02193c53f8dd6112d54647f0777290f23e` |
| `curl-arm64` | `curl-linux-aarch64-musl-8.23.0-1.tar.xz` | `3a7c6818343f1b5184047bb484cb3cff7d5ede35a2713a6ef61030b422d8d6fc` |

## Where they come from

Release **8.23.0-1** of [stunnel/static-curl](https://github.com/stunnel/static-curl),
published on 2026-10-22 and built by GitHub Actions (run 39755264956):
https://github.com/stunnel/static-curl/releases/tag/8.23.0-1

curl 8.23.0 with OpenSSL 4.0.3, zlib-ng, brotli, zstd, c-ares, libidn2,
libpsl, libssh2, nghttp2, ngtcp2 and nghttp3, statically linked against musl,
so it runs on old and new systems alike. It carries its own CA bundle (from
curl.se), so https works even where `ca-certificates` is not installed.

## How the hashes were checked (2026-12-06)

1. Each release tarball matches the SHA-256 digest GitHub lists for it:
   - `curl-linux-x86_64-musl-8.23.0-1.tar.xz`:
     `2e0c54ba696afd0df1e899e4344fa63d53d73107f9ac08173314d9be85bc76fd`
   - `curl-linux-aarch64-musl-8.23.0-1.tar.xz`:
     `e20f26e5b87c1883608f286f86bdabf39d3b8556e8a8e75dfe205e14bd206199`
2. The `curl` inside each tarball matches both the `SHA256SUMS` file shipped in
   that tarball and the "Checksums of binaries" table in the release notes.
3. The files here are those two binaries, unchanged, only renamed.

To check the copies in this folder:

```
sha256sum -c SHA256SUMS
```

## Licenses

curl and every library built into it come with their own license, all in
[`licenses/`](licenses). They were copied from the release's dev package
`curl-linux-x86_64-dev-8.23.0-1.tar.xz` (SHA-256
`0c56942d16ead76eb8c5838443dd7d1fbdfb2549b2cff8cdd88a336de70e6dce`).
libidn2 and libunistring are GPL/LGPL software: the complete source and the
build scripts for these binaries are at https://github.com/stunnel/static-curl
(tag `8.23.0-1`) and at each library's own project.

## Updating

1. Download the `musl` tarballs of a newer release and check them against the
   digests on the release page.
2. Extract `curl`, check it against the release's `SHA256SUMS`, and replace
   `curl-amd64` and `curl-arm64`.
3. Run `sha256sum curl-amd64 curl-arm64 > SHA256SUMS`, copy the licenses from
   the new dev package, and put the new hashes and version in `m-switch.sh`
   (`CURL_SHA256_AMD64`, `CURL_SHA256_ARM64`, `CURL_BUNDLE_VERSION`).
