# The homebrew recipe

`just homebrew` prints, on STDOUT, the part of a Homebrew formula that changes with each release: `url`, `version`, `sha256`, `license`, the dependencies and the install method. The user pastes it into a formula in their tap. Formulas only: casks are out of scope.

It describes the GitHub tarball of tag `v<version>`, with the version read from the manifest and the repository from `git remote get-url origin`. When the repository has no `origin`, or the tag is not on it, the recipe prints why on STDERR and exits 1, because a checksum of a tarball GitHub cannot serve would be a lie.

## The recipe

Fill the two commands from the ecosystem's reference ("Manifest fields") and the stanza from the table below:

```just
# Print the Homebrew formula stanza for the tagged release of this version
homebrew:
    #!/usr/bin/env bash
    set -euo pipefail
    version=$(<version command>)
    license=$(<license command>)
    tag="v${version}"
    if ! remote=$(git remote get-url origin 2>/dev/null); then
      echo "homebrew: this repository has no origin remote" >&2
      exit 1
    fi
    if [[ "$remote" =~ ^(git@|ssh://git@|https://)github\.com[:/]([^/]+/[^/]+)$ ]]; then
      repo=${BASH_REMATCH[2]%.git}
    else
      echo "homebrew: origin is not a GitHub repository: ${remote}" >&2
      exit 1
    fi
    if ! refs=$(git ls-remote --tags origin "refs/tags/${tag}"); then
      echo "homebrew: git ls-remote origin failed; git's error is above" >&2
      exit 1
    fi
    if [[ -z "$refs" ]]; then
      echo "homebrew: tag ${tag} is not on origin. Push it first: git tag ${tag} && git push origin ${tag}" >&2
      exit 1
    fi
    url="https://github.com/${repo}/archive/refs/tags/${tag}.tar.gz"
    sha256=$(curl -fsSL "$url" | shasum -a 256 | cut -d' ' -f1)
    cat <<EOF
      url "${url}"
      version "${version}"
      sha256 "${sha256}"
      license "${license}"

    <install stanza>
    EOF
```

The four lines follow the order of Homebrew's `FORMULA_COMPONENT_PRECEDENCE_LIST`: `url`, `version`, `sha256`, `license`. The origin must match the GitHub pattern exactly: a `sed` that strips a prefix cannot tell a GitHub remote from `git@gitlab.com:o/r.git`, since stripping `.git` alone already changes the string. `git ls-remote` without `--exit-code` exits 0 with no output for an absent tag and non-zero only when it cannot reach the remote, so the two failures get different messages, and git's own error (authentication, network) stays on STDERR.

The heredoc is unquoted so `${url}` and friends expand: keep `$` and backticks out of the stanza. just strips the recipe's indentation, so `EOF` ends up in the first column. `brew audit --strict` calls `version` redundant when the URL already carries it; it is printed because the owner asked for it, and the user may drop it.

## Install stanzas

Indent each by two spaces, as it sits inside `class <Name> < Formula`.

**Ruby** (a gem). `gem build` runs inside the tarball, which has no `.git`, so a gemspec that lists its files with `git ls-files` must fall back to `Dir` globs:

```ruby
  depends_on "ruby"

  def install
    ENV["GEM_HOME"] = libexec
    system "gem", "build", "<gem>.gemspec"
    system "gem", "install", "<gem>-#{version}.gem"
    bin.install libexec/"bin/<cli>"
    bin.env_script_all_files(libexec/"bin", GEM_HOME: ENV.fetch("GEM_HOME"))
  end
```

**Node**:

```ruby
  depends_on "node"

  def install
    system "npm", "install", *std_npm_args
    bin.install_symlink libexec.glob("bin/*")
  end
```

**Rust** (`std_cargo_args(path: "<member dir>")` in a workspace):

```ruby
  depends_on "rust" => :build

  def install
    system "cargo", "install", *std_cargo_args
  end
```

**Go** (drop `"./cmd/<cli>"` when the `main` package is at the root):

```ruby
  depends_on "go" => :build

  def install
    system "go", "build", *std_go_args(ldflags: "-s -w"), "./cmd/<cli>"
  end
```

**Python**. The formula also needs `include Language::Python::Virtualenv` at the top of the class, and one `resource` block per dependency, which `brew update-python-resources <formula>` writes. Print that reminder on STDERR after the stanza:

```ruby
  depends_on "python@3.13"

  def install
    virtualenv_install_with_resources
  end
```

A library, or an application that ships no package, gets a `homebrew` recipe that prints why on STDERR and exits 1.
