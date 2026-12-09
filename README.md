# Node.js for Ubuntu amd64, built from source on GitHub Actions

This repo compiles the newest Node.js (npm is bundled inside it) from the
official source on a GitHub Actions Ubuntu x86_64 runner, publishes the result
as a GitHub Release, and gives you a one-line installer for your Ubuntu machine.

## One-time setup

1. Create a **public** GitHub repository (public repos get free build minutes
   and 4-core runners, and the installer below needs to download without a token).
2. Push the contents of this folder to it, including the hidden `.github/` folder.
3. On GitHub open **Actions > Build Node.js (Ubuntu amd64) > Run workflow**.
   The first build is slow (roughly 40-90 minutes on a public repo's runner);
   later builds reuse a compiler cache and are faster.
4. When it finishes, the repo's **Releases** page has the build.

After that the workflow checks nodejs.org once a day and builds only when a
newer version exists. (GitHub pauses scheduled workflows after about 60 days
without repo activity; just run it manually to wake it up.)

## Install on your Ubuntu machine

```bash
curl -fsSL https://github.com/YOUR_USER/YOUR_REPO/releases/latest/download/install.sh | bash
```

Run the same command again to upgrade. It installs `node`, `npm` and `npx`
into `/usr/local` (the same place the macOS installer uses) and uses `sudo`
only if needed. Because `/usr/local/bin` comes before `/usr/bin` in PATH, it
takes priority over any Node installed with `apt`.

Options, added after `| bash -s --`:

| Option | Meaning |
| --- | --- |
| `--version 26.1.0` | install a specific release instead of the newest |
| `--prefix "$HOME/.local"` | install for your user only, no sudo |
| `--force` | reinstall even if that version is present |
| `--uninstall` | remove exactly the files the installer put there |

Example: `curl -fsSL .../install.sh | bash -s -- --prefix "$HOME/.local"`

## Choosing what gets built

Run the workflow manually and pick:

- **channel**: `latest` (highest version, the "Current" line) or `lts`
- **version**: an exact version such as `v26.1.0` (overrides channel)
- **force**: rebuild and replace a release that already exists

The installer fetches whichever release was published most recently, unless
you pass `--version`.

## Notes

- Binaries are built on Ubuntu 24.04 (glibc 2.39), so they run on Ubuntu 24.04
  and newer, including your 26.04. The installer warns on older systems.
- The source tarball is checked against the SHA-256 list from nodejs.org, and
  the installer checks the release asset against `SHA256SUMS` before installing.
  This protects against corruption, not against a compromised nodejs.org; for
  that you would add GPG verification of `SHASUMS256.txt.sig`.
- If a future Node.js needs a newer compiler than the runner's default GCC,
  the "Compile" step fails early with a clear error; switch `runs-on` to a
  newer Ubuntu image or install a newer `gcc`.
- Private repo? The `curl | bash` line won't work without a token. Use
  `gh release download` instead and unpack the `.tar.xz` into `/usr/local`
  with `--strip-components=1`.
