default:
    @just --list

# Rebuild host, switch to it
switch:
    nh os switch path:.

# Rebuild host, switch on next boot
boot:
    nh os boot path:.

# Build, don't switch
build:
    nh os build path:.

# Fetch, hard reset to upstream (discards local changes), then switch
sync:
    git fetch
    git reset --hard @{u}
    just switch

# Update flake inputs, all or only the ones named
update *inputs:
    nix flake update --flake path:. {{ inputs }}

# Remove old generations and unused store paths, and unused cargo builds
clean:
    nh clean all --keep 5 --keep-since 14d
    rm -f result
    find ~/.cache/cargo/target -type f -atime +14 -delete
    find ~/.cache/cargo/target -mindepth 1 -type d -empty -delete

# Remove all except current generation, and unused store paths
cleanall:
    nh clean all --keep 1
    rm -f result

# Evaluate, don't build
check:
    nix flake check --no-build path:.

# Format nix, markdown, shell, toml, json, just files
fmt:
    git ls-files -z '*.nix' | xargs -0 -r nixfmt
    git ls-files -z '*.md' | xargs -0 -r rumdl fmt --disable MD013,MD028
    git ls-files -z '*.sh' '.githooks/*' | xargs -0 -r shfmt -w
    git ls-files -z '*.toml' | xargs -0 -r taplo fmt
    git ls-files -z '*.json' '*.jsonc' | xargs -0 -r prettier --write
    just --fmt

# Lint nix, markdown, shell, toml, json files
lint:
    statix check .
    deadnix --fail .
    git ls-files -z '*.md' | xargs -0 -r rumdl check --disable MD013,MD028
    git ls-files -z '*.sh' '.githooks/*' | xargs -0 -r shellcheck
    git ls-files -z '*.toml' | xargs -0 -r taplo check
    git ls-files -z '*.json' '*.jsonc' | xargs -0 -r prettier --check

# Preview changelog since last version
changelog:
    git cliff --unreleased -o -

# Make a release `just release v1.2.3 ["Title"]`; preview with `just release --dry ...`
[arg("dry", long="dry", value="true")]
release version title="" dry="false":
    #!/usr/bin/env bash
    set -euo pipefail
    dry={{ dry }}
    version={{ quote(version) }}
    title={{ quote(title) }}
    label="$version${title:+: $title}"

    [[ $version =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] || { echo "version must look like v1.2.3"; exit 1; }
    [ "$(git branch --show-current)" = main ] || { echo "not on main"; exit 1; }
    [ -z "$(git status --porcelain)" ] || { echo "working tree is not clean"; exit 1; }
    ! git rev-parse -q --verify "refs/tags/$version" >/dev/null || { echo "tag $version already exists"; exit 1; }

    remote=$(git remote get-url origin 2>/dev/null) || { echo "no origin remote"; exit 1; }
    host=$(printf '%s' "$remote" | sed -E 's#^[a-z+]+://##; s#^[^@/]*@##; s#[:/].*##')
    if [ "$host" = github.com ]; then forge=gh; else forge=fgj; fi
    command -v "$forge" >/dev/null || { echo "$forge is not installed (needed for $host)"; exit 1; }
    auth=$("$forge" auth status 2>&1) && [[ $auth != *"Not authenticated"* ]] || { echo "$forge is not authenticated, run: $forge auth login"; exit 1; }

    if [ "$dry" = true ]; then
        echo "dry run, nothing will be changed, changelog preview:"
        git cliff --unreleased --tag "$version" -o -
        echo "dry run, would run (release via $forge for $host):"
        echo "git add CHANGELOG.md"
        echo "git commit -m \"chore(release): prepare for $version\""
        echo "git tag -s $version -m \"$label\""
        echo "git push origin main"
        echo "git push origin $version"
        echo "$forge release create $version -t \"$label\" -F ./CHANGELOG.md"
    else
        git cliff --unreleased --tag "$version" -o CHANGELOG.md
        git add CHANGELOG.md
        git commit -m "chore(release): prepare for $version"
        git tag -s "$version" -m "$label"
        git push origin main
        git push origin "$version"
        "$forge" release create "$version" -t "$label" -F ./CHANGELOG.md
    fi

# Open the repo in your browser, using either gh or fgj
browse:
    #!/usr/bin/env bash
    set -euo pipefail
    remote=$(git remote get-url origin 2>/dev/null) || { echo "no origin remote"; exit 1; }
    host=$(printf '%s' "$remote" | sed -E 's#^[a-z+]+://##; s#^[^@/]*@##; s#[:/].*##')
    if [ "$host" = github.com ]; then
        gh browse
    else
        url=$(fgj repo view --json | sed -n 's/^  "html_url": "\(.*\)",\{0,1\}$/\1/p')
        [ -n "$url" ] || { echo "could not read the repo url from fgj"; exit 1; }
        opener=$(command -v xdg-open || command -v open) || { echo "no browser opener found, url: $url"; exit 1; }
        "$opener" "$url"
    fi
