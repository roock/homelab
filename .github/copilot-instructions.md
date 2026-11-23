# Copilot Instructions for Homelab Repository

## Project Overview

This is a multi-server homelab repository. Today it is primarily a NixOS flake (`nix/`) with per-host configs and a shared Home Manager user config. The Kubernetes side (k3s, ArgoCD, SOPS) is planned: `kubernetes/` and `docs/` currently contain only `.gitkeep` files, and no `.sops.yaml` exists yet. Don't assume those pieces are configured; check the files first.

**Key technologies:**
- **NixOS** (26.05) + **Home Manager** (release-26.05), defined in `nix/flake.nix`
- **Lefthook**: Git hooks for pre-commit validation (betterleaks, `nix flake check`)
- **k3s / ArgoCD / SOPS**: planned, not yet implemented

## Build, Test, and Lint Commands

**Git hooks (`.lefthook.yaml`) run on commit:**
- `betterleaks`: scans staged changes for secrets
- `nix-flake-check`: runs `nix flake check` in `nix/` when files under `nix/` change

There is no YAML linter or test suite configured.

**Validation commands** (run from the repo root unless noted):
```bash
lefthook run pre-commit                                   # All pre-commit checks
cd nix && nix --extra-experimental-features 'nix-command flakes' flake check
# Evaluate or build a single host without switching (replace <host>)
nix build ./nix#nixosConfigurations.<host>.config.system.build.toplevel --no-link
nix build ./nix#nixosConfigurations.<host>.config.system.build.nixos-rebuild --no-link
```

Lefthook runs `nix flake check` in `nix/`, so use it for validation. There is no per-test command because the repo has no unit tests. To check one host, build its `toplevel` attribute as above.

**Before committing:**
- Git flakes only see tracked files: `git add` new files under `nix/` (intent-to-add with `git add -N` is enough) before building, or the build fails with "does not provide attribute".
- Run `lefthook run pre-commit` before committing.

## Architecture Patterns

### Actual Directory Structure

- `nix/flake.nix`: inputs and `nixosConfigurations`. Hosts are discovered automatically from `nix/servers/<name>/` (any directory containing `configuration.nix`).
- `nix/modules/common.nix`: settings applied to every host (users, locale, packages, SSH, Home Manager wiring).
- `nix/home/roock.nix`: Home Manager config for user `roock` (shell, prezto, starship, vim, git).
- `nix/servers/<host>/`: `configuration.nix` and `hardware-configuration.nix` per host (`arwen`, `tintifax`).
- `kubernetes/`, `docs/`: placeholders for the planned k3s/ArgoCD/SOPS work.

### Planned Kubernetes Layout (not yet implemented)

```
kubernetes/clusters/[cluster]/argocd-apps/    # ArgoCD Application definitions (GitOps)
kubernetes/clusters/[cluster]/system/          # System namespace manifests
kubernetes/clusters/[cluster]/applications/    # Application manifests
kubernetes/secrets/                            # SOPS-encrypted secrets (.sops.yaml rules)
```

### Key Technologies

**NixOS Configuration:**
- Each server has a declarative configuration in `nix/servers/<host>/`; the hostname comes from the directory name
- `nix/modules/common.nix` applies to all hosts and is imported by `nix/flake.nix`
- Home Manager is a NixOS module: `home-manager.users.roock` is set in `common.nix`, so `nix/home/roock.nix` applies to every host
- Per-host user settings go in that host's `configuration.nix`, not in `common.nix`
- `nixpkgs.config.allowUnfree = true` must be set in each host's `configuration.nix` (`common.nix` does not set it), because `github-copilot-cli` is unfree and is installed for `roock`
- `system.stateVersion` is `26.05` on all hosts; don't change it when adding hosts

**k3s & Kubernetes (planned):**
- k3s is not yet configured on any host
- Manifests will be static YAML in `kubernetes/` organized by cluster (no templating; rely on ArgoCD)


**ArgoCD (GitOps):**
- Application definitions in `kubernetes/clusters/[cluster]/argocd-apps/`
- ArgoCD syncs applications from this repo to k3s clusters
- Changes to this repo automatically trigger deployments
- Pattern: One `Application` resource per app, pointing to app manifests

**SOPS Secret Encryption:**
- Secrets stored in `.sops.yaml` files (encrypted)
- `.sops.yaml` rules define which keys encrypt with which keys (age or GPG)
- Decrypted by k3s at runtime via sealed-secrets or external-secrets
- Never store unencrypted secrets in the repo

**Lefthook Git Hooks:**
- Prevents commits with secrets (betterleaks scan)
- Runs `nix flake check` when Nix files change
- Ensures code quality before it reaches the repository

## Key Conventions

### Secret Management (SOPS)

**CRITICAL: Secrets must ALWAYS be encrypted with SOPS before committing**

- All files containing secrets use `.sops.yaml` extension (e.g., `app-secrets.sops.yaml`)
- Encryption rules defined in `.sops.yaml` at repo root
  - Typically uses `age` for new keys or GPG for compatibility
  - Different keys can be used for different environments (dev, prod)
- To create encrypted secrets:
  ```bash
  sops -i kubernetes/secrets/myapp.sops.yaml    # Edit encrypted file
  # SOPS will decrypt → open editor → encrypt on save
  ```
- To view secrets without editing:
  ```bash
  sops -d kubernetes/secrets/myapp.sops.yaml | less
  ```
- **Never** store unencrypted secrets in this repo; betterleaks will catch them on commit
- Consider using sealed-secrets or external-secrets in k3s for runtime decryption

### NixOS Configuration

- **Naming**: `configuration.nix` for system config, `hardware-configuration.nix` for hardware-specific settings (generated on the machine with `nixos-generate-config`)
- **Modules**: Shared settings go in `nix/modules/common.nix`; add new shared modules there or as separate files in `nix/modules/`
- **Imports**: Hosts import `./hardware-configuration.nix` with relative paths
- **Comments**: Document non-obvious configurations
- **Git tracking**: Flakes only see git-tracked files, so `git add` new host or module files before building
- **k3s integration (planned)**: Would be configured via NixOS modules, e.g. `services.k3s.enable = true;` and `services.k3s.role = "server";` or `"agent"`


### Kubernetes Manifests

- **File naming**: Use descriptive lowercase names: `deployment.yaml`, `service.yaml`, `configmap.yaml`
- **Organization**: Group by cluster and namespace
  ```
  kubernetes/clusters/main/argocd-apps/        # ArgoCD Applications
  kubernetes/clusters/main/default/             # Manifests for default namespace
  kubernetes/clusters/main/monitoring/          # Monitoring namespace manifests
  ```
- **Labels and selectors**: Use consistent labels
  ```yaml
  labels:
    app: myapp
    cluster: main
    environment: production
  ```
- **No Helm/Kustomize**: Use static YAML manifests; let ArgoCD handle orchestration
- **Secrets in manifests**: Never hardcode; reference SOPS-encrypted files

### ArgoCD Applications

- One `Application` resource per deployed application
- Stored in `kubernetes/clusters/[cluster]/argocd-apps/`
- Example pattern:
  ```yaml
  apiVersion: argoproj.io/v1alpha1
  kind: Application
  metadata:
    name: myapp
    namespace: argocd
  spec:
    project: default
    source:
      repoURL: https://github.com/roock/homelab
      targetRevision: main
      path: kubernetes/clusters/main/applications/myapp
    destination:
      server: https://kubernetes.default.svc
      namespace: default
  ```
- ArgoCD automatically syncs when repo changes

### Lefthook Configuration

- `.lefthook.yaml` (repo root) defines pre-commit hooks
- **Pre-commit checks:**
  1. `betterleaks`: scans staged changes for secrets
  2. `nix-flake-check`: runs `nix flake check` in `nix/` when files there change
- If checks fail, the commit is blocked; fix the issue and try again
- To run hooks manually: `lefthook run pre-commit`

### Git Workflow

- Commit encrypted secret files (`.sops.yaml`) normally
- Never commit unencrypted secrets—betterleaks will block it
- Follow **Conventional Commits** format for all commit messages:
  - Format: `type(scope): description`
  - Types: `feat`, `fix`, `docs`, `style`, `refactor`, `test`, `chore`, `ci`
  - Example: `feat(k3s): add monitoring stack deployment`
  - Example: `fix(sops): update age key rotation policy`
  - Example: `docs(backup): add velero recovery procedures`
  - Multi-line: Use body for detailed explanation after blank line
  - Include `Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>` trailer
- `.gitignore` should include:
  - `*.env` files (if used for local development)
  - Nix build artifacts: `result/`, `.dirlocal`
  - Editor artifacts: `.DS_Store`, `*.swp`, `*~`
  - Kubernetes kubeconfigs: `kubeconfig`, `*.kubeconfig`

### YAML Style

- Use consistent indentation (2 spaces)
- Keep lines reasonably short for readability
- Sort keys alphabetically when it aids readability
- Kubernetes manifests: `apiVersion`, `kind`, `metadata`, `spec` order

## Backup & Disaster Recovery

**Strategy:** Data is backed up to Backblaze using restic and/or Velero

### Restic (File-level backups)
- Backs up persistent volumes and important data to Backblaze B2
- Configure in NixOS or via Kubernetes cronjobs
- Store Backblaze credentials in SOPS-encrypted secrets
- Typical pattern: Daily incremental backups with weekly full backups
- Recovery: `restic restore` to recover individual files or entire snapshots

### Velero (Kubernetes cluster backups)
- Full cluster backup and restore (resources, PVCs, namespaces)
- Backblaze B2 as storage backend via Velero plugin
- Store credentials in SOPS-encrypted secrets
- Automate via Velero schedules for regular backups
- Recovery: Point-in-time cluster restore or restore specific resources

### Backup Configuration Files
- Backup jobs and schedules stored in `kubernetes/clusters/[cluster]/backup/`
- Document backup retention policies and RTO/RPO targets
- Store cloud provider credentials in SOPS-encrypted secrets
- Test restore procedures regularly; document recovery steps

### Documentation
- Document backup strategy in `docs/backup-recovery.md`
- Include runbooks for both restic and Velero restore procedures
- List recovery time objectives (RTO) and recovery point objectives (RPO)
- Document how to access Backblaze B2 and recover if repo is lost

## Development Workflow

When adding new servers, applications, or infrastructure:

1. **For a new NixOS server:**
   - Copy `nix/servers/arwen/` to `nix/servers/<host>/` and remove the example comments
   - Generate `hardware-configuration.nix` on the machine, then `git add` the directory
   - Set `networking.hostName` (the flake also sets it from the directory name)
   - Add `nixpkgs.config.allowUnfree = true;` if the host installs unfree packages
   - Validate: `cd nix && nix flake check`


2. **For a new Kubernetes application:**
   - Create manifests in `kubernetes/clusters/[cluster]/applications/[appname]/`
   - Reference secrets via SOPS-encrypted files or sealed-secrets
   - Create ArgoCD `Application` in `kubernetes/clusters/[cluster]/argocd-apps/`

3. **For secrets:**
   - Create `.sops.yaml` file with sensitive data
   - Encrypt immediately: `sops -i kubernetes/secrets/[appname].sops.yaml`
   - Never commit unencrypted secrets
   - Verify with: `sops -d kubernetes/secrets/[appname].sops.yaml`

4. **Before committing:**
   - Run `lefthook run pre-commit` to validate
   - Ensure all secrets are encrypted
   - Check YAML syntax is valid
   - Never force-push if pre-commit fails

5. **Documentation:**
   - Add server docs to `docs/servers/[servername].md`
   - Document application setup in `docs/applications/[appname].md`
   - Update README with any new prerequisites

## Common Commands

```bash
# NixOS
nixos-rebuild switch --flake ./nix#[hostname]  # Apply config (run on the server, from a clone)
nix flake update                              # Update inputs (run from nix/)

# Kubernetes
kubectl get applications -n argocd            # List ArgoCD applications
kubectl get all -n [namespace]                # Check deployed resources
k3s kubectl logs deployment/[app] -n [ns]     # View application logs

# SOPS Secrets
sops -i kubernetes/secrets/myapp.sops.yaml   # Edit encrypted file
sops -d kubernetes/secrets/myapp.sops.yaml   # View decrypted content

# Backups
restic backup /path/to/data                   # Backup with restic
restic snapshots                              # List backups
velero backup create mybackup                 # Create cluster backup with Velero
velero restore create --from-backup mybackup  # Restore from cluster backup

# Git Hooks
lefthook run pre-commit                       # Run all pre-commit checks manually
lefthook install                              # Install git hooks (run once)
```

## Notes for Copilot Sessions

- **Secrets-first approach**: Always encrypt secrets with SOPS before committing. Never ask "should we encrypt this?"—always encrypt.
- **GitOps mindset**: All changes should be git-based. If it's not in this repo, it's not deployed.
- **Validate before suggesting**: Check Nix with `nix flake check` from `nix/`; Kubernetes manifests with `kubectl --dry-run=client` once they exist.
- **Cross-server consistency**: Use NixOS modules to keep configurations consistent across servers.
- **ArgoCD automation**: Remember that ArgoCD watches this repo—changes here trigger deployments.
- **Lefthook is your friend**: Respect pre-commit hooks; they prevent secrets from leaking.
- **Backup strategy**: Restic and Velero provide both file-level and cluster-level recovery; both should be configured and tested regularly.
- **Document as you go**: When adding a new service or server, update the relevant docs and backup strategy if needed.
- **k3s is lightweight**: Designs should account for k3s resource constraints compared to full Kubernetes.
- **Multiple clusters**: Be aware which cluster a configuration applies to (main, backup, etc.).
